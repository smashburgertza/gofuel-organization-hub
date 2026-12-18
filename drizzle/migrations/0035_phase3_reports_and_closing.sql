-- Phase 3 stage 2 (3 of 3): lists of the new documents, pending approvals, cash overview, cash flow statement,
-- tax report, closing checklist, period locking, the year-end closing entry and combined statements.
--   * Every figure is read from posted journal lines or from the documents themselves, inside the caller's scope.
--   * The year-end closing entry moves the result of the year to retained earnings. Performance reports leave it out,
--     so the profit and loss of a closed year still shows that year's result.

-- ============ 1. PERFORMANCE LINES (the ledger without year-end closing entries) ============
create function public.finance_perf_lines(_org uuid, _org_wide boolean, _entity_ids uuid[], _station_ids uuid[])
returns table (journal_entry_id uuid, posted_at timestamptz, entry_date date, station_id uuid, product_id uuid, account_code text, account_name text, account_type text,
               subtype text, pl_section text, debit numeric, credit numeric, quantity numeric)
language sql stable set search_path = public as $$
  select l.journal_entry_id, je.posted_at, l.entry_date, l.station_id, l.product_id, a.code, a.name, a.account_type, a.subtype, a.pl_section, l.debit, l.credit, l.quantity
  from public.journal_lines l
  join public.chart_of_accounts a on a.id = l.account_id
  join public.journal_entries je on je.id = l.journal_entry_id
  where l.organization_id = _org and je.source_type <> 'year_end_close'
    and not (je.source_type = 'reversal' and exists (select 1 from public.journal_entries o where o.id = je.reverses_entry_id and o.source_type = 'year_end_close'))
    and (_org_wide or l.legal_entity_id = any(_entity_ids) or l.station_id = any(_station_ids))
$$;
revoke execute on function public.finance_perf_lines(uuid, boolean, uuid[], uuid[]) from public, anon, authenticated;
do $$
declare d text;
begin
  d := pg_get_functiondef('public.profit_and_loss(uuid,date,date,uuid,uuid)'::regprocedure);
  if position('public.finance_lines(' in d) = 0 then raise exception 'profit_and_loss no longer reads finance_lines'; end if;
  execute replace(d, 'public.finance_lines(', 'public.finance_perf_lines(');
  select pg_get_functiondef(p.oid) into strict d from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'dashboard_overview';
  if position('public.finance_lines(' in d) > 0 then execute replace(d, 'public.finance_lines(', 'public.finance_perf_lines('); end if;
end $$;

-- Ledger accounts that hold money: cash and bank accounts, without the clearing accounts of electronic sales.
create function public.fin_money_accounts(_entities uuid[]) returns setof uuid
language sql stable security definer set search_path = public as $$
  select a.id from public.chart_of_accounts a
   where a.legal_entity_id = any(_entities) and a.subtype in ('cash', 'bank')
     and not exists (select 1 from public.account_mappings m where m.account_id = a.id and m.role in ('mobile_money_clearing', 'card_clearing', 'bank_transfer_clearing', 'electronic_clearing'))
$$;

-- An entity the caller may view with a permission; refuses otherwise.
create function public.fin_view_entity(_org uuid, _entity uuid, _perm text) returns void
language plpgsql stable security definer set search_path = public as $$
declare sc record;
begin
  select * into sc from public.finance_scope(_org, _perm, _entity, null);
  if _entity is null or not (_entity = any(sc.entity_ids)) then raise exception 'Select a legal entity you can view'; end if;
end $$;

-- ============ 2. LISTS ============
create function public.cash_overview(_org uuid, _entity uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.fin_view_entity(_org, _entity, 'cash.view');
  return jsonb_build_object(
    'currency', (select e.currency_code from public.legal_entities e where e.id = _entity),
    'total_money', public.dec2(coalesce((select sum(l.debit - l.credit) from public.journal_lines l where l.account_id in (select public.fin_money_accounts(array[_entity]))), 0)),
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'name', f.name, 'bank_name', f.bank_name, 'account_number', f.account_number, 'station_name', s.name, 'is_active', f.is_active,
                   'balance', public.dec2(public.fin_balance(f.account_id)),
                   'unmatched_statement_lines', (select count(*) from public.bank_statement_lines b where b.financial_account_id = f.id and b.status = 'unmatched'),
                   'last_statement_date', (select max(b.line_date) from public.bank_statement_lines b where b.financial_account_id = f.id)) order by f.kind, f.name), '[]'::jsonb)
                 from public.financial_accounts f left join public.stations s on s.id = f.station_id where f.legal_entity_id = _entity),
    'stations', (select coalesce(jsonb_agg(jsonb_build_object('station_id', s.id, 'station_name', s.name,
                   'cash', public.dec2(coalesce(q.cash, 0)), 'in_transit', public.dec2(coalesce(q.transit, 0)), 'under_review', public.dec2(coalesce(q.review, 0)),
                   'awaiting_classification', public.dec2(coalesce(q.pending_exp, 0))) order by s.name), '[]'::jsonb)
                 from public.stations s
                 left join (select l.station_id, sum(l.debit - l.credit) filter (where m.role = 'station_cash') cash, sum(l.debit - l.credit) filter (where m.role = 'cash_in_transit') transit,
                                   sum(l.debit - l.credit) filter (where m.role = 'differences_under_review') review, sum(l.debit - l.credit) filter (where m.role = 'station_expenses') pending_exp
                              from public.journal_lines l join public.account_mappings m on m.account_id = l.account_id and m.legal_entity_id = l.legal_entity_id
                             where l.legal_entity_id = _entity and m.role in ('station_cash', 'cash_in_transit', 'differences_under_review', 'station_expenses') group by l.station_id) q on q.station_id = s.id
                where s.legal_entity_id = _entity),
    'clearing', (select coalesce(jsonb_agg(jsonb_build_object('role', r.role, 'label', r.label, 'balance', public.dec2(coalesce((select sum(l.debit - l.credit) from public.journal_lines l where l.account_id = m.account_id), 0))) order by r.sort), '[]'::jsonb)
                 from public.posting_roles() r join public.account_mappings m on m.legal_entity_id = _entity and m.role = r.role
                where r.role in ('cash_in_transit', 'mobile_money_clearing', 'card_clearing', 'bank_transfer_clearing', 'electronic_clearing')),
    'pending_transfers', (select count(*) from public.cash_transfers t where t.legal_entity_id = _entity and t.status in ('pending', 'approved')));
end $$;

create function public.cash_transfer_list(_org uuid, _entity uuid, _status text default null, _limit int default 100) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.fin_view_entity(_org, _entity, 'cash.view');
  return (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'transfer_date', t.transfer_date, 'from_label', public.cash_side_label(t.legal_entity_id, t.from_account_id, t.from_role, t.station_id),
      'to_label', public.cash_side_label(t.legal_entity_id, t.to_account_id, t.to_role, t.station_id), 'from_role', t.from_role, 'to_account_id', t.to_account_id,
      'amount', public.dec2(t.amount), 'charges', public.dec2(t.charges), 'reference', t.reference, 'note', t.note, 'status', t.status,
      'created_by', pr.full_name, 'is_mine', t.created_by = auth.uid(), 'entry_number', je.entry_number, 'journal_entry_id', t.journal_entry_id,
      'approvals', (select count(*) from public.finance_approvals a where a.subject = 'cash_transfer' and a.subject_id = t.id and a.action = 'approved'),
      'approvals_needed', public.fin_required_approvals(t.legal_entity_id, 'cash_transfer', t.amount),
      'i_approved', exists (select 1 from public.finance_approvals a where a.subject = 'cash_transfer' and a.subject_id = t.id and a.action = 'approved' and a.actor_id = auth.uid()),
      'reason', coalesce(t.reversal_reason, t.decided_reason)) order by t.transfer_date desc, t.created_at desc), '[]'::jsonb)
    from (select * from public.cash_transfers x where x.legal_entity_id = _entity and (_status is null or x.status = _status) order by x.transfer_date desc, x.created_at desc limit least(greatest(coalesce(_limit, 100), 1), 300)) t
    left join public.profiles pr on pr.id = t.created_by left join public.journal_entries je on je.id = t.journal_entry_id);
end $$;

-- Expenses the caller may see: the whole legal entity, or only the stations granted to them.
create function public.expense_list(_org uuid, _entity uuid default null, _station uuid default null, _status text default null, _from date default null, _to date default null, _limit int default 100, _offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record;
begin
  select * into sc from public.finance_scope(_org, 'expenses.view', _entity, _station);
  return (
    with ex as (
      select x.* from public.expenses x
       where x.organization_id = _org and (sc.org_wide or x.legal_entity_id = any(sc.entity_ids) or x.station_id = any(sc.station_ids))
         and (_status is null or x.status = _status) and (_from is null or x.expense_date >= _from) and (_to is null or x.expense_date <= _to))
    select jsonb_build_object('count', (select count(*) from ex),
      'total_posted', public.dec2(coalesce((select sum(amount) from ex where status = 'posted'), 0)),
      'counts', (select coalesce(jsonb_object_agg(q.status, q.n), '{}'::jsonb) from (select status, count(*) n from ex group by status) q),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'expense_number', x.expense_number, 'expense_date', x.expense_date, 'legal_entity_id', x.legal_entity_id,
          'station_id', x.station_id, 'station_name', s.name, 'category_id', x.category_id, 'category_name', c.name, 'amount', public.dec2(x.amount), 'tax_amount', public.dec2(x.tax_amount), 'tax_code_id', x.tax_code_id,
          'payee', x.payee, 'reference', x.reference, 'description', x.description, 'paid_from', x.paid_from, 'financial_account_id', x.financial_account_id, 'party_id', x.party_id,
          'paid_from_label', case x.paid_from when 'account' then f.name when 'on_credit' then 'On credit, ' || p.name else 'Station cash' end,
          'status', x.status, 'duplicate_note', x.duplicate_note, 'created_by', pr.full_name, 'is_mine', x.created_by = auth.uid(),
          'entry_number', je.entry_number, 'journal_entry_id', x.journal_entry_id, 'reason', coalesce(x.reversal_reason, x.decided_reason),
          'approvals', (select count(*) from public.finance_approvals a where a.subject = 'expense' and a.subject_id = x.id and a.action = 'approved'),
          'approvals_needed', public.fin_required_approvals(x.legal_entity_id, 'expense', x.amount),
          'i_approved', exists (select 1 from public.finance_approvals a where a.subject = 'expense' and a.subject_id = x.id and a.action = 'approved' and a.actor_id = auth.uid()),
          'can_approve', public.has_permission(_org, 'expenses.approve', x.legal_entity_id, x.station_id), 'can_post', public.has_permission(_org, 'expenses.post', x.legal_entity_id),
          'can_reverse', public.has_permission(_org, 'expenses.reverse', x.legal_entity_id)) order by x.expense_date desc, x.expense_number desc)
        from (select * from ex order by expense_date desc, expense_number desc limit least(greatest(coalesce(_limit, 100), 1), 200) offset greatest(coalesce(_offset, 0), 0)) x
        join public.expense_categories c on c.id = x.category_id
        left join public.stations s on s.id = x.station_id left join public.financial_accounts f on f.id = x.financial_account_id left join public.parties p on p.id = x.party_id
        left join public.profiles pr on pr.id = x.created_by left join public.journal_entries je on je.id = x.journal_entry_id), '[]'::jsonb)));
end $$;

-- Posted expenses of a period by category, station and month, with what still waits.
create function public.expense_summary(_org uuid, _from date, _to date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  select * into sc from public.finance_scope(_org, 'expenses.view', _entity, _station);
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  return (
    with ex as (
      select x.*, c.name as category_name, s.name as station_name from public.expenses x join public.expense_categories c on c.id = x.category_id left join public.stations s on s.id = x.station_id
       where x.organization_id = _org and (sc.org_wide or x.legal_entity_id = any(sc.entity_ids) or x.station_id = any(sc.station_ids)) and x.expense_date between _from and _to),
    p as (select * from ex where status = 'posted')
    select jsonb_build_object('currency', _cur, 'from', _from, 'to', _to,
      'posted_total', public.dec2(coalesce((select sum(amount - tax_amount) from p), 0)), 'posted_count', (select count(*) from p),
      'waiting_approval', (select count(*) from ex where status = 'submitted'), 'waiting_approval_total', public.dec2(coalesce((select sum(amount) from ex where status = 'submitted'), 0)),
      'waiting_posting', (select count(*) from ex where status = 'approved'), 'drafts', (select count(*) from ex where status = 'draft'),
      'by_category', coalesce((select jsonb_agg(jsonb_build_object('name', q.category_name, 'count', q.n, 'amount', public.dec2(q.amt), 'share_pct', public.ratio_text(q.amt, (select sum(amount - tax_amount) from p), 100, 1)) order by q.amt desc)
                       from (select category_name, count(*) n, sum(amount - tax_amount) amt from p group by category_name) q), '[]'::jsonb),
      'by_station', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(q.station_name, 'Head office'), 'count', q.n, 'amount', public.dec2(q.amt)) order by q.amt desc)
                       from (select station_name, count(*) n, sum(amount - tax_amount) amt from p group by station_name) q), '[]'::jsonb),
      'by_month', coalesce((select jsonb_agg(jsonb_build_object('month', q.m, 'count', q.n, 'amount', public.dec2(q.amt)) order by q.m)
                       from (select to_char(expense_date, 'YYYY-MM') m, count(*) n, sum(amount - tax_amount) amt from p group by 1) q), '[]'::jsonb)));
end $$;

create function public.expense_setup(_org uuid, _entity uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _ok boolean := false;
begin
  -- a person with a station grant may record expenses of that station, so the entity is reachable through its stations too
  select * into sc from public.finance_scope(_org, 'expenses.view', null, null);
  _ok := sc.org_wide or _entity = any(sc.entity_ids) or exists (select 1 from public.stations s where s.id = any(sc.station_ids) and s.legal_entity_id = _entity);
  if _entity is null or not _ok then raise exception 'Select a legal entity you can view'; end if;
  return jsonb_build_object('currency', (select e.currency_code from public.legal_entities e where e.id = _entity), 'today', public.fin_today(_org),
    'can_configure', public.has_permission(_org, 'expenses.configure', _entity),
    'categories', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'account_id', c.account_id, 'account_code', a.code, 'account_name', a.name, 'is_active', c.is_active,
                     'used', (select count(*) from public.expenses x where x.category_id = c.id)) order by lower(c.name)), '[]'::jsonb)
                   from public.expense_categories c join public.chart_of_accounts a on a.id = c.account_id where c.legal_entity_id = _entity),
    'expense_accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name) order by a.code), '[]'::jsonb)
                   from public.chart_of_accounts a where a.legal_entity_id = _entity and a.account_type = 'expense' and a.is_active and a.is_postable),
    'stations', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'can_create', public.has_permission(_org, 'expenses.create', _entity, s.id)) order by s.name), '[]'::jsonb)
                   from public.stations s where s.legal_entity_id = _entity and (sc.org_wide or _entity = any(sc.entity_ids) or s.id = any(sc.station_ids))),
    'can_create_entity', public.has_permission(_org, 'expenses.create', _entity),
    'financial_accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'kind', f.kind) order by f.kind, f.name), '[]'::jsonb) from public.financial_accounts f where f.legal_entity_id = _entity and f.is_active),
    'suppliers', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by lower(p.name)), '[]'::jsonb) from public.parties p where p.legal_entity_id = _entity and p.kind = 'supplier' and p.is_active),
    'tax_codes', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'code', t.code, 'name', t.name, 'rate_pct', t.rate_pct::text) order by t.code), '[]'::jsonb)
                   from public.tax_codes t where t.legal_entity_id = _entity and t.is_active and t.applies_to in ('purchases', 'both')),
    'templates', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'category_id', t.category_id, 'category_name', c.name, 'station_id', t.station_id, 'station_name', s.name,
                     'payee', t.payee, 'amount', public.dec2(t.amount), 'day_of_month', t.day_of_month, 'is_active', t.is_active,
                     'recorded_this_month', exists (select 1 from public.expenses x where x.template_id = t.id and x.template_month = date_trunc('month', public.fin_today(_org))::date),
                     'last_month', (select max(x.template_month) from public.expenses x where x.template_id = t.id)) order by lower(t.name)), '[]'::jsonb)
                   from public.expense_templates t join public.expense_categories c on c.id = t.category_id left join public.stations s on s.id = t.station_id
                  where t.legal_entity_id = _entity and (sc.org_wide or _entity = any(sc.entity_ids) or t.station_id = any(sc.station_ids))));
end $$;

create function public.writeoff_list(_org uuid, _entity uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.fin_view_entity(_org, _entity, 'finance.view');
  return jsonb_build_object('currency', (select e.currency_code from public.legal_entities e where e.id = _entity),
    'can_request', public.has_permission(_org, 'finance.create', _entity), 'can_approve', public.has_permission(_org, 'finance.approve', _entity),
    'can_reverse', public.has_permission(_org, 'ledger.reverse', _entity),
    'stations', (select coalesce(jsonb_agg(jsonb_build_object('station_id', s.id, 'station_name', s.name, 'balance', public.dec2(public.fin_difference_balance(_entity, s.id)),
                   'open_cases', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title, 'case_type', c.case_type, 'amount', public.dec2(c.amount)) order by c.opened_at desc), '[]'::jsonb)
                                  from public.discrepancy_cases c where c.station_id = s.id and c.status <> 'closed')) order by s.name), '[]'::jsonb)
                 from public.stations s where s.legal_entity_id = _entity),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', w.id, 'station_name', s.name, 'kind', w.kind, 'writeoff_date', w.writeoff_date, 'amount', public.dec2(w.amount), 'reason', w.reason,
                   'case_id', w.case_id, 'case_title', c.title, 'status', w.status, 'created_by', pr.full_name, 'is_mine', w.created_by = auth.uid(),
                   'entry_number', je.entry_number, 'journal_entry_id', w.journal_entry_id, 'decided_reason', coalesce(w.reversal_reason, w.decided_reason),
                   'approvals', (select count(*) from public.finance_approvals a where a.subject = 'difference_writeoff' and a.subject_id = w.id and a.action = 'approved'),
                   'approvals_needed', public.fin_required_approvals(w.legal_entity_id, 'difference_writeoff', w.amount),
                   'i_approved', exists (select 1 from public.finance_approvals a where a.subject = 'difference_writeoff' and a.subject_id = w.id and a.action = 'approved' and a.actor_id = auth.uid())) order by w.created_at desc), '[]'::jsonb)
             from public.difference_writeoffs w join public.stations s on s.id = w.station_id left join public.discrepancy_cases c on c.id = w.case_id
             left join public.profiles pr on pr.id = w.created_by left join public.journal_entries je on je.id = w.journal_entry_id where w.legal_entity_id = _entity));
end $$;

-- Everything in accounting that waits for a decision the caller could see, with whether the caller may give it.
create function public.pending_approvals(_org uuid, _entity uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare _rows jsonb := '[]'::jsonb; e public.legal_entities;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into e from public.legal_entities where id = _entity and organization_id = _org;
  if not found or _org not in (select public.user_org_ids()) then raise exception 'Select a legal entity you can view'; end if;
  select coalesce(jsonb_agg(q.j order by q.d), '[]'::jsonb) into _rows from (
    select x.created_at d, jsonb_build_object('subject', 'expense', 'id', x.id, 'date', x.expense_date, 'title', 'Expense #' || x.expense_number || ': ' || x.payee, 'detail', x.description, 'station_name', s.name,
             'amount', public.dec2(x.amount), 'created_by', pr.full_name, 'is_mine', x.created_by = auth.uid(), 'state', x.status,
             'approvals', (select count(*) from public.finance_approvals a where a.subject = 'expense' and a.subject_id = x.id and a.action = 'approved'),
             'approvals_needed', public.fin_required_approvals(x.legal_entity_id, 'expense', x.amount),
             'can_decide', x.status = 'submitted' and x.created_by <> auth.uid() and public.has_permission(_org, 'expenses.approve', x.legal_entity_id, x.station_id)
                           and not exists (select 1 from public.finance_approvals a where a.subject = 'expense' and a.subject_id = x.id and a.action = 'approved' and a.actor_id = auth.uid()),
             'can_post', x.status = 'approved' and public.has_permission(_org, 'expenses.post', x.legal_entity_id)) j
      from public.expenses x left join public.stations s on s.id = x.station_id left join public.profiles pr on pr.id = x.created_by
     where x.legal_entity_id = _entity and x.status in ('submitted', 'approved') and public.has_permission(_org, 'expenses.view', x.legal_entity_id, x.station_id)
    union all
    select t.created_at, jsonb_build_object('subject', 'cash_transfer', 'id', t.id, 'date', t.transfer_date, 'title', 'Money moved', 'station_name', null,
             'detail', public.cash_side_label(t.legal_entity_id, t.from_account_id, t.from_role, t.station_id) || ' to ' || public.cash_side_label(t.legal_entity_id, t.to_account_id, t.to_role, t.station_id),
             'amount', public.dec2(t.amount), 'created_by', pr.full_name, 'is_mine', t.created_by = auth.uid(), 'state', t.status,
             'approvals', (select count(*) from public.finance_approvals a where a.subject = 'cash_transfer' and a.subject_id = t.id and a.action = 'approved'),
             'approvals_needed', public.fin_required_approvals(t.legal_entity_id, 'cash_transfer', t.amount),
             'can_decide', t.status = 'pending' and t.created_by <> auth.uid() and public.has_permission(_org, 'cash.approve', t.legal_entity_id)
                           and not exists (select 1 from public.finance_approvals a where a.subject = 'cash_transfer' and a.subject_id = t.id and a.action = 'approved' and a.actor_id = auth.uid()),
             'can_post', t.status = 'approved' and public.has_permission(_org, 'cash.post', t.legal_entity_id))
      from public.cash_transfers t left join public.profiles pr on pr.id = t.created_by
     where t.legal_entity_id = _entity and t.status in ('pending', 'approved') and public.has_permission(_org, 'cash.view', t.legal_entity_id)
    union all
    select d.created_at, jsonb_build_object('subject', 'supplier_payment', 'id', d.id, 'date', d.doc_date, 'title', 'Payment to ' || p.name, 'detail', d.description || coalesce(', ' || d.number, ''), 'station_name', null,
             'amount', public.dec2(d.amount), 'created_by', pr.full_name, 'is_mine', d.created_by = auth.uid(), 'state', d.status,
             'approvals', (select count(*) from public.finance_approvals a where a.subject = 'supplier_payment' and a.subject_id = d.id and a.action = 'approved'),
             'approvals_needed', public.fin_required_approvals(d.legal_entity_id, 'supplier_payment', d.amount),
             'can_decide', d.created_by <> auth.uid() and public.has_permission(_org, 'suppliers.approve', d.legal_entity_id)
                           and not exists (select 1 from public.finance_approvals a where a.subject = 'supplier_payment' and a.subject_id = d.id and a.action = 'approved' and a.actor_id = auth.uid()),
             'can_post', false)
      from public.party_documents d join public.parties p on p.id = d.party_id left join public.profiles pr on pr.id = d.created_by
     where d.legal_entity_id = _entity and d.side = 'payable' and d.doc_type = 'payment' and d.status = 'pending' and public.has_permission(_org, 'suppliers.view', d.legal_entity_id)
    union all
    select w.created_at, jsonb_build_object('subject', 'difference_writeoff', 'id', w.id, 'date', w.writeoff_date, 'title', case w.kind when 'over' then 'Over written back' else 'Shortage written off' end,
             'detail', w.reason, 'station_name', s.name, 'amount', public.dec2(w.amount), 'created_by', pr.full_name, 'is_mine', w.created_by = auth.uid(), 'state', w.status,
             'approvals', (select count(*) from public.finance_approvals a where a.subject = 'difference_writeoff' and a.subject_id = w.id and a.action = 'approved'),
             'approvals_needed', public.fin_required_approvals(w.legal_entity_id, 'difference_writeoff', w.amount),
             'can_decide', w.created_by <> auth.uid() and public.has_permission(_org, 'finance.approve', w.legal_entity_id)
                           and not exists (select 1 from public.finance_approvals a where a.subject = 'difference_writeoff' and a.subject_id = w.id and a.action = 'approved' and a.actor_id = auth.uid()),
             'can_post', false)
      from public.difference_writeoffs w join public.stations s on s.id = w.station_id left join public.profiles pr on pr.id = w.created_by
     where w.legal_entity_id = _entity and w.status = 'pending' and public.has_permission(_org, 'finance.view', w.legal_entity_id)) q;
  return jsonb_build_object('currency', e.currency_code, 'rows', _rows,
    'operations_waiting', (select count(*) from public.pending_posting_events p where p.legal_entity_id = _entity and p.status = 'awaiting_accounting' and public.has_permission(_org, 'ledger.view', _entity)));
end $$;

-- ============ 3. CASH FLOW STATEMENT (direct method, from the journals that moved money) ============
create function public.cash_flow_statement(_org uuid, _from date, _to date, _entity uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text; _ents uuid[];
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  select * into sc from public.finance_scope(_org, 'finance.view', _entity, null);
  if not sc.includes_unallocated then raise exception 'A cash flow statement is prepared for a legal entity, not for a single station'; end if;
  _ents := sc.all_entity_ids;
  _cur := public.scope_currency(_org, _ents);
  return (
    with money as (select public.fin_money_accounts(_ents) as id),
    moved as (select distinct l.journal_entry_id from public.journal_lines l where l.legal_entity_id = any(_ents) and l.entry_date between _from and _to and l.account_id in (select id from money)),
    other as (
      select a.code, a.name, l.credit - l.debit as flow,
             case when a.subtype in ('fixed_asset', 'accumulated_depreciation') then 'investing'
                  when a.account_type = 'equity' or a.subtype = 'financing' or a.pl_section = 'financing_expense' then 'financing' else 'operating' end as activity,
             case when a.subtype in ('fixed_asset', 'accumulated_depreciation') then 'Property and equipment'
                  when a.account_type = 'equity' then 'Owners'
                  when a.subtype = 'financing' or a.pl_section = 'financing_expense' then 'Borrowing and its cost'
                  when a.account_type = 'revenue' or a.subtype in ('receivable', 'prepayment', 'bank') then 'Sales and customers'
                  when a.account_type = 'cost_of_sales' or a.subtype in ('inventory', 'payable') then 'Stock and suppliers'
                  when a.subtype = 'tax' or a.pl_section = 'income_tax' then 'Taxes'
                  when a.subtype = 'payroll' then 'Staff'
                  when a.account_type = 'expense' then 'Operating expenses'
                  else 'Differences under review and other' end as grp
        from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id
       where l.journal_entry_id in (select journal_entry_id from moved) and l.account_id not in (select id from money)),
    g as (select activity, grp, sum(flow) amt from other group by activity, grp having sum(flow) <> 0),
    t as (select coalesce((select sum(l.debit - l.credit) from public.journal_lines l where l.legal_entity_id = any(_ents) and l.entry_date < _from and l.account_id in (select id from money)), 0) opening,
                 coalesce((select sum(l.debit - l.credit) from public.journal_lines l where l.legal_entity_id = any(_ents) and l.entry_date <= _to and l.account_id in (select id from money)), 0) closing,
                 coalesce((select sum(amt) from g), 0) net)
    select jsonb_build_object('currency', _cur, 'from', _from, 'to', _to,
      'activities', (select jsonb_agg(jsonb_build_object('activity', v.a, 'label', v.label, 'total', public.dec2(coalesce((select sum(g.amt) from g where g.activity = v.a), 0)),
                        'lines', coalesce((select jsonb_agg(jsonb_build_object('label', g.grp, 'amount', public.dec2(g.amt)) order by g.grp) from g where g.activity = v.a), '[]'::jsonb)) order by v.ord)
                     from (values ('operating', 'Operating activities', 1), ('investing', 'Investing activities', 2), ('financing', 'Financing activities', 3)) v(a, label, ord)),
      'opening', public.dec2(t.opening), 'net_change', public.dec2(t.net), 'closing', public.dec2(t.closing), 'reconciles', t.opening + t.net = t.closing,
      'difference', public.dec2(t.closing - t.opening - t.net),
      'money_accounts', (select coalesce(jsonb_agg(jsonb_build_object('code', a.code, 'name', a.name,
                           'opening', public.dec2(coalesce((select sum(l.debit - l.credit) from public.journal_lines l where l.account_id = a.id and l.entry_date < _from), 0)),
                           'closing', public.dec2(coalesce((select sum(l.debit - l.credit) from public.journal_lines l where l.account_id = a.id and l.entry_date <= _to), 0))) order by a.code), '[]'::jsonb)
                         from public.chart_of_accounts a where a.id in (select id from money) and exists (select 1 from public.journal_lines l where l.account_id = a.id and l.entry_date <= _to)))
    from t);
end $$;

-- ============ 4. TAX REPORT ============
create function public.tax_report(_org uuid, _entity uuid, _from date, _to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare _out uuid; _in uuid; st public.accounting_settings;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  perform public.fin_view_entity(_org, _entity, 'finance.view');
  select m.account_id into _out from public.account_mappings m where m.legal_entity_id = _entity and m.role = 'sales_tax_payable';
  select m.account_id into _in from public.account_mappings m where m.legal_entity_id = _entity and m.role = 'purchase_tax_recoverable';
  select * into st from public.accounting_settings where legal_entity_id = _entity;
  return (
    with o as (select coalesce(sum(l.credit - l.debit) filter (where l.entry_date < _from), 0) opening, coalesce(sum(l.credit - l.debit) filter (where l.entry_date between _from and _to), 0) period,
                      coalesce(sum(l.credit - l.debit) filter (where l.entry_date between _from and _to and je.source_type = 'operational_event'), 0) stations,
                      coalesce(sum(l.credit - l.debit) filter (where l.entry_date <= _to), 0) closing
                 from public.journal_lines l join public.journal_entries je on je.id = l.journal_entry_id where l.account_id = _out),
         i as (select coalesce(sum(l.debit - l.credit) filter (where l.entry_date < _from), 0) opening, coalesce(sum(l.debit - l.credit) filter (where l.entry_date between _from and _to), 0) period,
                      coalesce(sum(l.debit - l.credit) filter (where l.entry_date <= _to), 0) closing
                 from public.journal_lines l where l.account_id = _in),
         docs as (
           select d.tax_code_id, case d.side when 'receivable' then 'sales' else 'purchases' end side, case when d.doc_type = 'invoice' then 1 else -1 end * (d.amount - d.tax_amount) base, case when d.doc_type = 'invoice' then 1 else -1 end * d.tax_amount tax
             from public.party_documents d where d.legal_entity_id = _entity and d.status = 'posted' and d.tax_code_id is not null and d.source_expense_id is null and d.doc_date between _from and _to
           union all
           select x.tax_code_id, 'purchases', x.amount - x.tax_amount, x.tax_amount from public.expenses x where x.legal_entity_id = _entity and x.status = 'posted' and x.tax_code_id is not null and x.expense_date between _from and _to)
    select jsonb_build_object('currency', (select e.currency_code from public.legal_entities e where e.id = _entity), 'from', _from, 'to', _to,
      'sales_tax_policy', st.sales_tax_policy, 'sales_tax_rate_pct', st.sales_tax_rate_pct::text,
      'tax_on_sales', public.dec2(o.period), 'from_station_reports', public.dec2(o.stations), 'tax_on_purchases', public.dec2(i.period), 'net_for_period', public.dec2(o.period - i.period),
      'sales_opening', public.dec2(o.opening), 'sales_closing', public.dec2(o.closing), 'purchases_opening', public.dec2(i.opening), 'purchases_closing', public.dec2(i.closing),
      'net_position', public.dec2(o.closing - i.closing),
      'by_code', coalesce((select jsonb_agg(jsonb_build_object('code', t.code, 'name', t.name, 'rate_pct', t.rate_pct::text, 'side', q.side, 'base', public.dec2(q.base), 'tax', public.dec2(q.tax)) order by q.side desc, t.code)
                   from (select tax_code_id, side, sum(base) base, sum(tax) tax from docs group by 1, 2) q join public.tax_codes t on t.id = q.tax_code_id), '[]'::jsonb))
    from o, i);
end $$;

-- ============ 5. CLOSING: CHECKLIST, LOCKING, YEAR END ============
create function public.closing_checklist(_org uuid, _period uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.accounting_periods; st public.accounting_settings; _tb numeric; _val numeric; _led numeric; _review numeric; _await numeric; _items jsonb; _n int; _m int;
begin
  select * into p from public.accounting_periods where id = _period and organization_id = _org;
  if not found then raise exception 'Period not found'; end if;
  perform public.fin_view_entity(_org, p.legal_entity_id, 'ledger.view');
  select * into st from public.accounting_settings where legal_entity_id = p.legal_entity_id;
  select count(*) into _n from public.pending_posting_events e where e.legal_entity_id = p.legal_entity_id and e.status in ('awaiting_accounting', 'reversed')
     and e.business_date between p.start_date and p.end_date and e.business_date >= coalesce(st.operational_posting_from, 'infinity'::date);
  _items := jsonb_build_array(jsonb_build_object('key', 'operational', 'label', 'Operational records of the period are posted', 'ok', _n = 0, 'blocking', true, 'detail', _n || ' not posted', 'to', '/finance/postings'));
  select count(*) into _n from public.expenses x where x.legal_entity_id = p.legal_entity_id and x.status in ('draft', 'submitted', 'approved') and x.expense_date between p.start_date and p.end_date;
  _items := _items || jsonb_build_object('key', 'expenses', 'label', 'Expenses of the period are decided and posted', 'ok', _n = 0, 'blocking', true, 'detail', _n || ' still open', 'to', '/expenses/requests');
  select count(*) into _n from public.cash_transfers t where t.legal_entity_id = p.legal_entity_id and t.status in ('pending', 'approved') and t.transfer_date between p.start_date and p.end_date;
  _items := _items || jsonb_build_object('key', 'transfers', 'label', 'Movements of money of the period are decided and posted', 'ok', _n = 0, 'blocking', true, 'detail', _n || ' still open', 'to', '/cash/transfers');
  select count(*) into _n from public.party_documents d where d.legal_entity_id = p.legal_entity_id and d.status = 'pending' and d.doc_date between p.start_date and p.end_date;
  select count(*) into _m from public.difference_writeoffs w where w.legal_entity_id = p.legal_entity_id and w.status = 'pending' and w.writeoff_date between p.start_date and p.end_date;
  _items := _items || jsonb_build_object('key', 'approvals', 'label', 'Supplier payments and write-offs of the period are decided', 'ok', _n + _m = 0, 'blocking', true, 'detail', (_n + _m) || ' waiting', 'to', '/overview/pending-approvals');
  select count(*) into _n from public.bank_statement_lines b where b.legal_entity_id = p.legal_entity_id and b.status = 'unmatched' and b.line_date between p.start_date and p.end_date;
  select count(*) into _m from public.journal_lines l join public.financial_accounts f on f.account_id = l.account_id and f.kind = 'bank'
   where l.legal_entity_id = p.legal_entity_id and l.entry_date between p.start_date and p.end_date and not exists (select 1 from public.bank_line_matches x where x.journal_line_id = l.id);
  _items := _items || jsonb_build_object('key', 'bank', 'label', 'Bank accounts are reconciled', 'ok', _n = 0 and _m = 0, 'blocking', false,
    'detail', _n || ' statement lines and ' || _m || ' ledger lines not matched', 'to', '/cash/bank-reconciliation');
  select coalesce(sum(l.debit - l.credit), 0) into _tb from public.journal_lines l where l.legal_entity_id = p.legal_entity_id and l.entry_date <= p.end_date;
  _items := _items || jsonb_build_object('key', 'trial_balance', 'label', 'The trial balance balances', 'ok', _tb = 0, 'blocking', true, 'detail', 'Difference ' || public.dec2(_tb), 'to', '/finance/trial-balance');
  select coalesce(sum(b.value), 0) into _val from public.inventory_cost_balances b where b.legal_entity_id = p.legal_entity_id;
  select coalesce(sum(l.debit - l.credit), 0) into _led from public.journal_lines l join public.account_mappings m on m.account_id = l.account_id and m.legal_entity_id = l.legal_entity_id and m.role = 'inventory'
   where l.legal_entity_id = p.legal_entity_id and exists (select 1 from public.inventory_cost_movements c where c.journal_entry_id = l.journal_entry_id);
  _items := _items || jsonb_build_object('key', 'stock', 'label', 'Stock value equals the stock postings of the ledger', 'ok', _val = _led, 'blocking', true,
    'detail', 'Valuation ' || public.dec2(_val) || ', ledger ' || public.dec2(_led), 'to', '/inventory/valuation');
  select coalesce(sum(l.debit - l.credit) filter (where m.role = 'differences_under_review'), 0), coalesce(sum(l.debit - l.credit) filter (where m.role = 'station_expenses'), 0) into _review, _await
    from public.journal_lines l join public.account_mappings m on m.account_id = l.account_id and m.legal_entity_id = l.legal_entity_id and m.role in ('differences_under_review', 'station_expenses')
   where l.legal_entity_id = p.legal_entity_id and l.entry_date <= p.end_date;
  _items := _items || jsonb_build_object('key', 'review', 'label', 'Shortages and overs under review are explained', 'ok', _review = 0, 'blocking', false, 'detail', 'Balance ' || public.dec2(_review), 'to', '/finance/financial-closing')
                   || jsonb_build_object('key', 'classification', 'label', 'Station cash expenses are classified', 'ok', _await = 0, 'blocking', false, 'detail', 'Balance ' || public.dec2(_await), 'to', '/expenses/record-expense');
  return jsonb_build_object('period', jsonb_build_object('id', p.id, 'name', p.name, 'start_date', p.start_date, 'end_date', p.end_date, 'status', p.status),
    'items', _items, 'ready', not exists (select 1 from jsonb_array_elements(_items) i where (i->>'blocking')::boolean and not (i->>'ok')::boolean),
    'can_close', public.has_permission(_org, 'ledger.configure', p.legal_entity_id), 'can_lock', public.has_permission(_org, 'ledger.manage', p.legal_entity_id),
    'earlier_open', (select count(*) from public.accounting_periods x where x.legal_entity_id = p.legal_entity_id and x.start_date < p.start_date and x.status = 'open'
                       and exists (select 1 from public.journal_entries je where je.period_id = x.id)));
end $$;

-- A period is closed only when nothing dated in it is still open.
create or replace function public.set_period_status(_period uuid, _status text) returns void
language plpgsql security definer set search_path = public as $$
declare _p public.accounting_periods; _n int; _chk jsonb; _first text;
begin
  if _status not in ('open','closed') then raise exception 'Invalid status'; end if;
  select * into _p from public.accounting_periods where id = _period;
  if not found or not public.has_permission(_p.organization_id, 'ledger.configure', _p.legal_entity_id) then raise exception 'Not allowed'; end if;
  if _p.status = 'locked' then raise exception 'A locked period cannot be changed'; end if;
  if _status = 'closed' then
    perform pg_advisory_xact_lock(hashtextextended(_p.legal_entity_id::text, 0));
    select count(*) into _n from public.pending_posting_events e join public.accounting_settings st on st.legal_entity_id = e.legal_entity_id
     where e.legal_entity_id = _p.legal_entity_id and e.status in ('awaiting_accounting', 'reversed')
       and e.business_date between _p.start_date and _p.end_date and e.business_date >= st.operational_posting_from;
    if _n > 0 then raise exception '% operational records dated in % are not posted yet. Post them before closing the period', _n, _p.name; end if;
    _chk := public.closing_checklist(_p.organization_id, _p.id);
    select i->>'label' into _first from jsonb_array_elements(_chk->'items') i where (i->>'blocking')::boolean and not (i->>'ok')::boolean limit 1;
    if _first is not null then raise exception '% cannot be closed yet. Not done: %', _p.name, _first; end if;
  end if;
  update public.accounting_periods
     set status = _status, closed_at = case when _status = 'closed' then now() end, closed_by = case when _status = 'closed' then auth.uid() end
   where id = _period;
end $$;

-- Locking is final: a locked period can never be reopened.
create function public.lock_period(_period uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p public.accounting_periods;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into p from public.accounting_periods where id = _period for update;
  if not found or not public.has_permission(p.organization_id, 'ledger.manage', p.legal_entity_id) then raise exception 'You are not allowed to lock periods'; end if;
  if p.status = 'locked' then raise exception 'This period is already locked'; end if;
  if p.status <> 'closed' then raise exception 'Close the period before locking it'; end if;
  if exists (select 1 from public.accounting_periods x where x.legal_entity_id = p.legal_entity_id and x.start_date < p.start_date and x.status = 'open'
               and exists (select 1 from public.journal_entries je where je.period_id = x.id)) then
    raise exception 'An earlier period with journals is still open. Close it first';
  end if;
  update public.accounting_periods set status = 'locked' where id = p.id;
end $$;

-- Moves the result up to the last day of a calendar year into retained earnings. Posted once per year, into the open December.
create function public.post_year_end_close(_entity uuid, _year int) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; _end date; _lines jsonb; _res numeric; _re uuid; _j uuid;
begin
  e := public.accounting_entity(_entity, 'ledger.manage');
  if _year is null or _year < 2000 or _year > 2200 then raise exception 'Choose the year to close'; end if;
  _end := make_date(_year, 12, 31);
  if _end > public.fin_today(e.organization_id) then raise exception 'The year % has not ended yet', _year; end if;
  perform public.fin_ready(_entity);
  if exists (select 1 from public.journal_entries je where je.legal_entity_id = _entity and je.source_type = 'year_end_close' and je.source_id = _year::text and je.reversed_by_entry_id is null) then
    raise exception 'The year % has already been closed', _year;
  end if;
  if exists (select 1 from public.accounting_periods p where p.legal_entity_id = _entity and p.end_date < date_trunc('month', _end)::date and p.start_date >= make_date(_year, 1, 1) and p.status = 'open'
               and exists (select 1 from public.journal_entries je where je.period_id = p.id)) then
    raise exception 'Close the earlier periods of % before the year-end entry', _year;
  end if;
  if exists (select 1 from public.pending_posting_events ev join public.accounting_settings st on st.legal_entity_id = ev.legal_entity_id
              where ev.legal_entity_id = _entity and ev.status in ('awaiting_accounting', 'reversed') and ev.business_date <= _end and ev.business_date >= st.operational_posting_from) then
    raise exception 'Operational records of % are not posted yet. Post them before the year-end entry', _year;
  end if;
  _re := public.posting_account(_entity, 'retained_earnings');
  select coalesce(jsonb_agg(jsonb_build_object('account_id', q.account_id, 'debit', nullif(greatest(-q.bal, 0), 0), 'credit', nullif(greatest(q.bal, 0), 0), 'memo', 'Result of ' || _year || ' closed') order by q.code), '[]'::jsonb),
         coalesce(sum(q.bal), 0)
    into _lines, _res
    from (select l.account_id, a.code, sum(l.debit - l.credit) bal from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id
           where l.legal_entity_id = _entity and l.entry_date <= _end and a.account_type in ('revenue', 'cost_of_sales', 'expense') group by l.account_id, a.code having sum(l.debit - l.credit) <> 0) q;
  if jsonb_array_length(_lines) = 0 then raise exception 'There is no result to close for %', _year; end if;
  -- _res is the net debit balance of the result accounts: positive is a loss, negative a profit
  _lines := jsonb_strip_nulls(_lines) || public.fin_line(_re, greatest(_res, 0), greatest(-_res, 0), null, 'Result of ' || _year);
  _j := public.post_journal(_entity, _end, 'Year-end closing entry ' || _year, 'year_end_close',
          _year::text,
          _lines, auth.uid(), 'Result of the year moved to retained earnings');
  return _j;
end $$;

create function public.year_end_status(_org uuid, _entity uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.fin_view_entity(_org, _entity, 'ledger.view');
  return jsonb_build_object('can_manage', public.has_permission(_org, 'ledger.manage', _entity), 'today', public.fin_today(_org),
    'years', (select coalesce(jsonb_agg(jsonb_build_object('year', y.yr, 'ended', make_date(y.yr, 12, 31) <= public.fin_today(_org),
        'result', public.dec2(-coalesce((select sum(l.debit - l.credit) from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id join public.journal_entries je on je.id = l.journal_entry_id
                    where l.legal_entity_id = _entity and a.account_type in ('revenue', 'cost_of_sales', 'expense') and extract(year from l.entry_date) = y.yr
                      and je.source_type <> 'year_end_close' and not (je.source_type = 'reversal' and exists (select 1 from public.journal_entries o where o.id = je.reverses_entry_id and o.source_type = 'year_end_close'))), 0)),
        'closing_entry', (select je.entry_number from public.journal_entries je where je.legal_entity_id = _entity and je.source_type = 'year_end_close' and je.source_id = y.yr::text limit 1),
        'open_periods', (select count(*) from public.accounting_periods p where p.legal_entity_id = _entity and extract(year from p.start_date) = y.yr and p.status = 'open')) order by y.yr desc), '[]'::jsonb)
      from (select distinct extract(year from p.start_date)::int yr from public.accounting_periods p where p.legal_entity_id = _entity) y));
end $$;

-- ============ 6. COMBINED STATEMENTS OF SEVERAL LEGAL ENTITIES ============
-- Adds the statements of the legal entities side by side. Balances between the entities are not removed.
create function public.consolidated_statements(_org uuid, _from date, _to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text; _rows jsonb := '[]'::jsonb; e record; pl jsonb; bs jsonb;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  select * into sc from public.finance_scope(_org, 'finance.view', null, null);
  if cardinality(sc.entity_ids) = 0 then raise exception 'Combined statements need access to whole legal entities'; end if;
  _cur := public.scope_currency(_org, sc.entity_ids);
  for e in select le.id, le.name from public.legal_entities le where le.id = any(sc.entity_ids) order by le.name loop
    pl := public.profit_and_loss(_org, _from, _to, e.id);
    bs := public.balance_sheet(_org, _to, e.id);
    _rows := _rows || jsonb_build_object('legal_entity_id', e.id, 'name', e.name,
      'revenue', (select s->>'amount' from jsonb_array_elements(pl->'sections') s where s->>'section' = 'revenue'),
      'cost_of_sales', (select s->>'amount' from jsonb_array_elements(pl->'sections') s where s->>'section' = 'cost_of_sales'),
      'gross_profit', pl->'totals'->>'gross_profit',
      'operating_expenses', (select s->>'amount' from jsonb_array_elements(pl->'sections') s where s->>'section' = 'operating_expense'),
      'net_profit', pl->'totals'->>'net_profit', 'assets', bs->'totals'->>'assets', 'liabilities', bs->'totals'->>'liabilities', 'equity', bs->'totals'->>'equity_and_result');
  end loop;
  return jsonb_build_object('currency', _cur, 'from', _from, 'to', _to, 'all_entities', sc.org_wide, 'entities', _rows,
    'total', (select jsonb_object_agg(k, public.dec2((select coalesce(sum((r->>k)::numeric), 0) from jsonb_array_elements(_rows) r)))
                from unnest(array['revenue', 'cost_of_sales', 'gross_profit', 'operating_expenses', 'net_profit', 'assets', 'liabilities', 'equity']) k));
end $$;

-- ============ 7. GRANTS ============
revoke execute on function public.fin_money_accounts(uuid[]), public.fin_view_entity(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.cash_overview(uuid, uuid), public.cash_transfer_list(uuid, uuid, text, int), public.expense_list(uuid, uuid, uuid, text, date, date, int, int),
  public.expense_summary(uuid, date, date, uuid, uuid), public.expense_setup(uuid, uuid), public.writeoff_list(uuid, uuid), public.pending_approvals(uuid, uuid),
  public.cash_flow_statement(uuid, date, date, uuid), public.tax_report(uuid, uuid, date, date), public.closing_checklist(uuid, uuid), public.lock_period(uuid),
  public.post_year_end_close(uuid, int), public.year_end_status(uuid, uuid), public.consolidated_statements(uuid, date, date) from public, anon;
grant execute on function public.cash_overview(uuid, uuid), public.cash_transfer_list(uuid, uuid, text, int), public.expense_list(uuid, uuid, uuid, text, date, date, int, int),
  public.expense_summary(uuid, date, date, uuid, uuid), public.expense_setup(uuid, uuid), public.writeoff_list(uuid, uuid), public.pending_approvals(uuid, uuid),
  public.cash_flow_statement(uuid, date, date, uuid), public.tax_report(uuid, uuid, date, date), public.closing_checklist(uuid, uuid), public.lock_period(uuid),
  public.post_year_end_close(uuid, int), public.year_end_status(uuid, uuid), public.consolidated_statements(uuid, date, date) to authenticated, service_role;
