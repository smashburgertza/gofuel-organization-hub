-- Phase 3 (2 of 2): financial statements, journal and account views, chart of accounts maintenance, period list and
-- stock valuation. Every figure is calculated here in NUMERIC from posted journal lines and returned as exact decimal
-- text; every read resolves the caller's scope through finance_scope.

-- ============ 1. JOURNALS ============
create function public.journal_list(_org uuid, _from date default null, _to date default null, _entity uuid default null, _station uuid default null,
  _source text default null, _limit int default 50, _offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, _station);
  return (
    with j as (
      select je.id, je.entry_number, je.entry_date, je.description, je.source_type, je.total_amount, je.currency_code, je.posted_at, je.posted_by,
             je.reverses_entry_id, je.reversed_by_entry_id, je.legal_entity_id
        from public.journal_entries je
       where je.organization_id = _org
         and (sc.org_wide or je.legal_entity_id = any(sc.entity_ids)
              or exists (select 1 from public.journal_lines l where l.journal_entry_id = je.id and l.station_id = any(sc.station_ids)))
         and (_from is null or je.entry_date >= _from) and (_to is null or je.entry_date <= _to)
         and (_source is null or je.source_type = _source))
    select jsonb_build_object('count', (select count(*) from j),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'entry_number', q.entry_number, 'entry_date', q.entry_date, 'description', q.description,
                 'source_type', q.source_type, 'total_amount', public.dec2(q.total_amount), 'currency', q.currency_code, 'posted_at', q.posted_at,
                 'posted_by', pr.full_name, 'legal_entity_name', le.name, 'is_reversal', q.reverses_entry_id is not null, 'is_reversed', q.reversed_by_entry_id is not null)
                 order by q.entry_date desc, q.entry_number desc)
               from (select * from j order by entry_date desc, entry_number desc
                      limit least(greatest(coalesce(_limit, 50), 1), 200) offset greatest(coalesce(_offset, 0), 0)) q
               join public.legal_entities le on le.id = q.legal_entity_id
               left join public.profiles pr on pr.id = q.posted_by), '[]'::jsonb)));
end $$;

create function public.journal_detail(_org uuid, _journal uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; je public.journal_entries; _full boolean;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', null, null);
  select * into je from public.journal_entries where id = _journal and organization_id = _org;
  _full := found and (sc.org_wide or je.legal_entity_id = any(sc.entity_ids));
  if not found or not (_full or exists (select 1 from public.journal_lines l where l.journal_entry_id = je.id and l.station_id = any(sc.station_ids))) then
    raise exception 'Journal not found';
  end if;
  return jsonb_build_object(
    'id', je.id, 'entry_number', je.entry_number, 'entry_date', je.entry_date, 'description', je.description, 'source_type', je.source_type, 'source_id', je.source_id,
    'reason', je.reason, 'total_amount', public.dec2(je.total_amount), 'currency', je.currency_code, 'posted_at', je.posted_at,
    'posted_by', (select pr.full_name from public.profiles pr where pr.id = je.posted_by),
    'legal_entity_name', (select le.name from public.legal_entities le where le.id = je.legal_entity_id),
    'period', (select jsonb_build_object('name', ap.name, 'status', ap.status) from public.accounting_periods ap where ap.id = je.period_id),
    'reverses', (select jsonb_build_object('id', x.id, 'entry_number', x.entry_number) from public.journal_entries x where x.id = je.reverses_entry_id),
    'reversed_by', (select jsonb_build_object('id', x.id, 'entry_number', x.entry_number) from public.journal_entries x where x.id = je.reversed_by_entry_id),
    'event', (select jsonb_build_object('id', e.id, 'event_type', e.event_type, 'business_date', e.business_date, 'source_type', e.source_type, 'source_id', e.source_id,
                       'station_name', (select s.name from public.stations s where s.id = e.station_id), 'status', e.status)
                from public.pending_posting_events e where e.journal_entry_id = je.id or e.reversal_journal_entry_id = je.id limit 1),
    'complete', _full,
    'can_reverse', je.reverses_entry_id is null and je.reversed_by_entry_id is null and je.source_type <> 'operational_event'
                   and public.has_permission(_org, 'ledger.reverse', je.legal_entity_id),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('line_no', l.line_no, 'account_code', a.code, 'account_name', a.name, 'station_name', s.name, 'product_name', p.name,
                'quantity', round(l.quantity, 3)::text, 'debit', public.dec2(l.debit), 'credit', public.dec2(l.credit), 'memo', l.memo) order by l.line_no), '[]'::jsonb)
              from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id
              left join public.stations s on s.id = l.station_id left join public.fuel_products p on p.id = l.product_id
             where l.journal_entry_id = je.id and (_full or l.station_id = any(sc.station_ids))));
end $$;

-- ============ 2. ACCOUNT STATEMENT, TRIAL BALANCE, PROFIT AND LOSS, BALANCE SHEET ============
create function public.account_statement(_org uuid, _code text, _from date, _to date, _entity uuid default null, _station uuid default null,
  _limit int default 100, _offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text; _open numeric;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, _station);
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  select coalesce(sum(fl.debit - fl.credit), 0) into _open from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
   where fl.account_code = _code and fl.entry_date < _from;
  return (
    with l as (
      select je.entry_date, je.entry_number, je.id as journal_entry_id, je.description, jl.memo, s.name as station_name, jl.debit, jl.credit,
             _open + sum(jl.debit - jl.credit) over (order by je.entry_date, je.entry_number, jl.line_no, jl.id) as balance,
             row_number() over (order by je.entry_date, je.entry_number, jl.line_no, jl.id) as rn
        from public.journal_lines jl
        join public.journal_entries je on je.id = jl.journal_entry_id
        join public.chart_of_accounts a on a.id = jl.account_id and a.code = _code
        left join public.stations s on s.id = jl.station_id
       where jl.organization_id = _org and (sc.org_wide or jl.legal_entity_id = any(sc.entity_ids) or jl.station_id = any(sc.station_ids))
         and jl.entry_date between _from and _to)
    select jsonb_build_object('currency', _cur, 'code', _code, 'from', _from, 'to', _to,
      'name', (select string_agg(distinct a.name, ' / ') from public.chart_of_accounts a where a.organization_id = _org and a.code = _code and a.legal_entity_id = any(sc.all_entity_ids)),
      'opening', public.dec2(_open), 'debit', public.dec2(coalesce((select sum(debit) from l), 0)), 'credit', public.dec2(coalesce((select sum(credit) from l), 0)),
      'closing', public.dec2(_open + coalesce((select sum(debit - credit) from l), 0)), 'count', (select count(*) from l),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('entry_date', q.entry_date, 'entry_number', q.entry_number, 'journal_entry_id', q.journal_entry_id,
                 'description', q.description, 'memo', q.memo, 'station_name', q.station_name, 'debit', public.dec2(q.debit), 'credit', public.dec2(q.credit),
                 'balance', public.dec2(q.balance)) order by q.rn)
               from (select * from l order by rn limit least(greatest(coalesce(_limit, 100), 1), 500) offset greatest(coalesce(_offset, 0), 0)) q), '[]'::jsonb)));
end $$;

create function public.trial_balance(_org uuid, _from date, _to date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, _station);
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  return (
    with t as (
      select fl.account_code as code, min(fl.account_name) as name, min(fl.account_type) as account_type,
             coalesce(sum(fl.debit - fl.credit) filter (where fl.entry_date < _from), 0) as opening,
             coalesce(sum(fl.debit) filter (where fl.entry_date >= _from), 0) as debit,
             coalesce(sum(fl.credit) filter (where fl.entry_date >= _from), 0) as credit,
             coalesce(sum(fl.debit - fl.credit), 0) as closing
        from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
       where fl.entry_date <= _to group by fl.account_code)
    select jsonb_build_object('currency', _cur, 'from', _from, 'to', _to, 'whole_books', sc.includes_unallocated,
      'rows', coalesce((select jsonb_agg(jsonb_build_object('code', t.code, 'name', t.name, 'account_type', t.account_type, 'opening', public.dec2(t.opening),
                 'debit', public.dec2(t.debit), 'credit', public.dec2(t.credit), 'closing', public.dec2(t.closing)) order by t.code)
               from t where t.opening <> 0 or t.debit <> 0 or t.credit <> 0), '[]'::jsonb),
      'totals', (select jsonb_build_object('debit', public.dec2(coalesce(sum(t.debit), 0)), 'credit', public.dec2(coalesce(sum(t.credit), 0)),
                   'closing_debit', public.dec2(coalesce(sum(t.closing) filter (where t.closing > 0), 0)),
                   'closing_credit', public.dec2(coalesce(-sum(t.closing) filter (where t.closing < 0), 0)),
                   'difference', public.dec2(coalesce(sum(t.closing), 0)), 'balanced', coalesce(sum(t.closing), 0) = 0) from t)));
end $$;

create function public.profit_and_loss(_org uuid, _from date, _to date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; cmp record; _cur text;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  select * into sc from public.finance_scope(_org, 'finance.view', _entity, _station);
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  select * into cmp from public.comparison_period(_from, _to);
  return (
    with l as (
      select fl.pl_section as section, fl.account_code as code, min(fl.account_name) as name,
             coalesce(sum(case when fl.pl_section in ('revenue', 'other_income') then fl.credit - fl.debit else fl.debit - fl.credit end) filter (where fl.entry_date between _from and _to), 0) as amount,
             coalesce(sum(case when fl.pl_section in ('revenue', 'other_income') then fl.credit - fl.debit else fl.debit - fl.credit end) filter (where fl.entry_date between cmp.prev_from and cmp.prev_to), 0) as previous
        from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
       where fl.pl_section is not null and fl.entry_date between least(_from, cmp.prev_from) and _to
       group by fl.pl_section, fl.account_code),
    s as (
      select v.section, v.label, v.ord, coalesce(sum(l.amount), 0) as amount, coalesce(sum(l.previous), 0) as previous,
             coalesce(jsonb_agg(jsonb_build_object('code', l.code, 'name', l.name, 'amount', public.dec2(l.amount), 'previous', public.dec2(l.previous)) order by l.code)
                      filter (where l.code is not null and (l.amount <> 0 or l.previous <> 0)), '[]'::jsonb) as accounts
        from (values ('revenue', 'Revenue', 1), ('cost_of_sales', 'Cost of sales', 2), ('operating_expense', 'Operating expenses', 3), ('other_income', 'Other income', 4),
                     ('other_expense', 'Other expenses', 5), ('financing_expense', 'Financing expenses', 6), ('income_tax', 'Income tax', 7)) v(section, label, ord)
        left join l on l.section = v.section group by v.section, v.label, v.ord),
    x as (
      select sum(amount) filter (where section = 'revenue') rev, sum(amount) filter (where section = 'cost_of_sales') cos, sum(amount) filter (where section = 'operating_expense') opex,
             sum(amount) filter (where section = 'other_income') oinc, sum(amount) filter (where section = 'other_expense') oexp, sum(amount) filter (where section = 'financing_expense') fin,
             sum(amount) filter (where section = 'income_tax') tax,
             sum(previous) filter (where section = 'revenue') prev, sum(previous) filter (where section = 'cost_of_sales') pcos, sum(previous) filter (where section = 'operating_expense') popex,
             sum(previous) filter (where section = 'other_income') poinc, sum(previous) filter (where section = 'other_expense') poexp, sum(previous) filter (where section = 'financing_expense') pfin,
             sum(previous) filter (where section = 'income_tax') ptax from s)
    select jsonb_build_object('currency', _cur, 'from', _from, 'to', _to, 'whole_books', sc.includes_unallocated,
      'comparison', jsonb_build_object('from', cmp.prev_from, 'to', cmp.prev_to, 'basis', cmp.basis),
      'sections', (select jsonb_agg(jsonb_build_object('section', s.section, 'label', s.label, 'amount', public.dec2(s.amount), 'previous', public.dec2(s.previous), 'accounts', s.accounts) order by s.ord) from s),
      'income_tax_recorded', x.tax <> 0,
      'totals', jsonb_build_object(
        'gross_profit', public.dec2(x.rev - x.cos), 'operating_profit', public.dec2(x.rev - x.cos - x.opex),
        'profit_before_tax', public.dec2(x.rev - x.cos - x.opex + x.oinc - x.oexp - x.fin), 'net_profit', public.dec2(x.rev - x.cos - x.opex + x.oinc - x.oexp - x.fin - x.tax),
        'gross_margin_pct', public.ratio_text(x.rev - x.cos, x.rev, 100, 2)),
      'previous', jsonb_build_object(
        'gross_profit', public.dec2(x.prev - x.pcos), 'operating_profit', public.dec2(x.prev - x.pcos - x.popex),
        'profit_before_tax', public.dec2(x.prev - x.pcos - x.popex + x.poinc - x.poexp - x.pfin), 'net_profit', public.dec2(x.prev - x.pcos - x.popex + x.poinc - x.poexp - x.pfin - x.ptax)))
    from x);
end $$;

create function public.balance_sheet(_org uuid, _as_of date, _entity uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text;
begin
  if _as_of is null then raise exception 'A date is required'; end if;
  select * into sc from public.finance_scope(_org, 'finance.view', _entity, null);
  if not sc.includes_unallocated then raise exception 'A balance sheet is prepared for a legal entity, not for a single station'; end if;
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  return (
    with l as (
      select fl.account_type, fl.account_code as code, min(fl.account_name) as name, min(fl.subtype) as subtype,
             sum(case when fl.account_type = 'asset' then fl.debit - fl.credit else fl.credit - fl.debit end) as amount
        from public.finance_lines(_org, sc.org_wide, sc.entity_ids, '{}'::uuid[]) fl
       where fl.entry_date <= _as_of group by fl.account_type, fl.account_code),
    x as (
      select coalesce(sum(amount) filter (where account_type = 'asset'), 0) a, coalesce(sum(amount) filter (where account_type = 'liability'), 0) li,
             coalesce(sum(amount) filter (where account_type = 'equity'), 0) eq,
             coalesce(sum(amount) filter (where account_type in ('revenue', 'cost_of_sales', 'expense')), 0) res from l)
    select jsonb_build_object('currency', _cur, 'as_of', _as_of,
      'groups', (select jsonb_agg(jsonb_build_object('account_type', v.t, 'label', v.label,
                    'total', public.dec2(coalesce((select sum(l.amount) from l where l.account_type = v.t), 0)),
                    'accounts', coalesce((select jsonb_agg(jsonb_build_object('code', l.code, 'name', l.name, 'subtype', l.subtype, 'amount', public.dec2(l.amount)) order by l.code)
                                            from l where l.account_type = v.t and l.amount <> 0), '[]'::jsonb)) order by v.ord)
                   from (values ('asset', 'Assets', 1), ('liability', 'Liabilities', 2), ('equity', 'Equity', 3)) v(t, label, ord)),
      'result_to_date', public.dec2(x.res),
      'totals', jsonb_build_object('assets', public.dec2(x.a), 'liabilities', public.dec2(x.li), 'equity', public.dec2(x.eq),
                  'equity_and_result', public.dec2(x.eq + x.res), 'liabilities_and_equity', public.dec2(x.li + x.eq + x.res),
                  'difference', public.dec2(x.a - x.li - x.eq - x.res), 'balanced', x.a - x.li - x.eq - x.res = 0))
    from x);
end $$;

-- ============ 3. STOCK VALUATION ============
create function public.inventory_valuation(_org uuid, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text;
begin
  select * into sc from public.finance_scope(_org, 'finance.view', _entity, _station);
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  return (
    with k as (
      select s.id as station_id, s.name as station_name, p.id as product_id, p.name as product_name, p.code as product_code,
             b.quantity, b.value, b.last_movement_date,
             (select sum(tb.quantity) from public.tank_book_balances tb join public.tanks t on t.id = tb.tank_id where t.station_id = s.id and t.product_id = p.id) as book
        from public.stations s
        join public.fuel_products p on p.organization_id = s.organization_id
        left join public.inventory_cost_balances b on b.station_id = s.id and b.product_id = p.id
       where s.organization_id = _org and (sc.org_wide or s.legal_entity_id = any(sc.entity_ids) or s.id = any(sc.station_ids))
         and (b.station_id is not null or exists (select 1 from public.tanks t where t.station_id = s.id and t.product_id = p.id)))
    select jsonb_build_object('currency', _cur, 'method', 'moving_weighted_average',
      'rows', coalesce((select jsonb_agg(jsonb_build_object('station_id', k.station_id, 'station_name', k.station_name, 'product_id', k.product_id, 'product_name', k.product_name,
                 'quantity', k.quantity::text, 'value', public.dec2(k.value), 'average_cost', case when k.quantity > 0 then round(k.value / k.quantity, 4)::text end,
                 'book_litres', k.book::numeric(20,3)::text, 'difference_litres', case when k.quantity is not null and k.book is not null then (k.quantity - k.book)::numeric(20,3)::text end,
                 'last_movement_date', k.last_movement_date,
                 'unposted', (select count(*) from public.pending_posting_events e where e.station_id = k.station_id and e.status in ('awaiting_accounting', 'reversed')))
                 order by k.station_name, k.product_code) from k), '[]'::jsonb),
      'total_value', public.dec2(coalesce((select sum(k.value) from k), 0)),
      'ledger_inventory', public.dec2(coalesce((select sum(fl.debit - fl.credit) from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl where fl.subtype = 'inventory'), 0))));
end $$;

create function public.inventory_cost_history(_org uuid, _station uuid, _product uuid, _limit int default 100) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record;
begin
  select * into sc from public.finance_scope(_org, 'finance.view', null, _station);
  return (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'movement_date', q.movement_date, 'kind', q.kind, 'quantity', q.quantity::text, 'value', public.dec2(q.value),
            'unit_cost', round(q.unit_cost, 4)::text, 'quantity_after', q.quantity_after::text, 'value_after', public.dec2(q.value_after),
            'average_after', case when q.quantity_after > 0 then round(q.value_after / q.quantity_after, 4)::text end,
            'entry_number', q.entry_number, 'journal_entry_id', q.journal_entry_id) order by q.seq desc), '[]'::jsonb)
          from (select m.*, je.entry_number from public.inventory_cost_movements m join public.journal_entries je on je.id = m.journal_entry_id
                 where m.organization_id = _org and m.station_id = _station and m.product_id = _product order by m.seq desc limit least(greatest(coalesce(_limit, 100), 1), 500)) q);
end $$;

-- ============ 4. PERIODS ============
create function public.period_list(_org uuid, _entity uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; st public.accounting_settings;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, null);
  if _entity is null or not (_entity = any(sc.entity_ids)) then raise exception 'Select a legal entity you can view the ledger of'; end if;
  select * into st from public.accounting_settings where legal_entity_id = _entity;
  return jsonb_build_object('can_configure', public.has_permission(_org, 'ledger.configure', _entity),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', ap.id, 'name', ap.name, 'start_date', ap.start_date, 'end_date', ap.end_date, 'status', ap.status, 'closed_at', ap.closed_at,
               'closed_by', (select pr.full_name from public.profiles pr where pr.id = ap.closed_by),
               'journal_count', (select count(*) from public.journal_entries je where je.period_id = ap.id),
               'unposted', (select count(*) from public.pending_posting_events e where e.legal_entity_id = _entity and e.status in ('awaiting_accounting', 'reversed')
                              and e.business_date between ap.start_date and ap.end_date and e.business_date >= coalesce(st.operational_posting_from, 'infinity'::date)))
               order by ap.start_date desc), '[]'::jsonb)
             from public.accounting_periods ap where ap.legal_entity_id = _entity));
end $$;

create or replace function public.set_period_status(_period uuid, _status text) returns void
language plpgsql security definer set search_path = public as $$
declare _p public.accounting_periods; _n int;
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
  end if;
  update public.accounting_periods
     set status = _status, closed_at = case when _status = 'closed' then now() end, closed_by = case when _status = 'closed' then auth.uid() end
   where id = _period;
end $$;

-- ============ 5. CHART OF ACCOUNTS ============
create function public.chart_list(_org uuid, _entity uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, null);
  if _entity is null or not (_entity = any(sc.entity_ids)) then raise exception 'Select a legal entity you can view the ledger of'; end if;
  return jsonb_build_object('can_configure', public.has_permission(_org, 'ledger.configure', _entity),
    'currency', (select e.currency_code from public.legal_entities e where e.id = _entity),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name, 'account_type', a.account_type, 'subtype', a.subtype, 'pl_section', a.pl_section,
               'normal_balance', a.normal_balance, 'is_active', a.is_active, 'line_count', coalesce(t.n, 0), 'balance', public.dec2(coalesce(t.bal, 0)),
               'used_for', (select string_agg(distinct r.label, ', ') from public.account_mappings m join public.posting_roles() r on r.role = m.role where m.account_id = a.id)) order by a.code), '[]'::jsonb)
             from public.chart_of_accounts a
             left join (select l.account_id, count(*) n, sum(l.debit - l.credit) bal from public.journal_lines l where l.legal_entity_id = _entity group by 1) t on t.account_id = a.id
            where a.legal_entity_id = _entity));
end $$;

create function public.save_account(_entity uuid, _id uuid, _code text, _name text, _type text, _subtype text, _pl_section text, _active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; a public.chart_of_accounts; _used boolean; _sec text := nullif(btrim(coalesce(_pl_section, '')), ''); _sub text := coalesce(nullif(btrim(coalesce(_subtype, '')), ''), 'other');
begin
  e := public.accounting_entity(_entity, 'ledger.configure');
  _code := btrim(coalesce(_code, '')); _name := btrim(coalesce(_name, ''));
  if _code !~ '^[0-9A-Za-z.-]{3,12}$' then raise exception 'Enter an account code of 3 to 12 letters or digits'; end if;
  if length(_name) < 2 or length(_name) > 120 then raise exception 'Enter an account name between 2 and 120 characters'; end if;
  if _type not in ('asset', 'liability', 'equity', 'revenue', 'cost_of_sales', 'expense') then raise exception 'Choose an account type'; end if;
  if _sub !~ '^[a-z_]{2,40}$' then raise exception 'The account group may contain lower-case letters and underscores only'; end if;
  if (_type = 'revenue' and coalesce(_sec, '') not in ('revenue', 'other_income')) or (_type = 'cost_of_sales' and coalesce(_sec, '') <> 'cost_of_sales')
     or (_type = 'expense' and coalesce(_sec, '') not in ('operating_expense', 'other_expense', 'financing_expense', 'income_tax'))
     or (_type in ('asset', 'liability', 'equity') and _sec is not null) then
    raise exception 'Choose the profit and loss section that fits this account type';
  end if;
  if exists (select 1 from public.chart_of_accounts x where x.legal_entity_id = _entity and x.code = _code and x.id is distinct from _id) then
    raise exception 'An account with this code already exists';
  end if;
  if _id is null then
    insert into public.chart_of_accounts (organization_id, legal_entity_id, code, name, account_type, subtype, normal_balance, pl_section, is_active)
    values (e.organization_id, _entity, _code, _name, _type, _sub, case when _type in ('asset', 'cost_of_sales', 'expense') then 'debit' else 'credit' end, _sec, coalesce(_active, true))
    returning id into _id;
    return _id;
  end if;
  select * into a from public.chart_of_accounts where id = _id and legal_entity_id = _entity for update;
  if not found then raise exception 'Account not found'; end if;
  _used := exists (select 1 from public.journal_lines l where l.account_id = a.id);
  if _used and (a.code <> _code or a.account_type <> _type) then raise exception 'This account has postings; its code and type can no longer be changed'; end if;
  if not coalesce(_active, true) and exists (select 1 from public.account_mappings m where m.account_id = a.id) then
    raise exception 'This account is used by the posting rules. Map another account first';
  end if;
  update public.chart_of_accounts
     set code = _code, name = _name, account_type = _type, subtype = _sub, pl_section = _sec, is_active = coalesce(_active, true),
         normal_balance = case when a.account_type = _type then a.normal_balance when _type in ('asset', 'cost_of_sales', 'expense') then 'debit' else 'credit' end
   where id = a.id;
  return a.id;
end $$;
create trigger audit_chart_of_accounts after insert or update or delete on public.chart_of_accounts for each row execute function public.audit_row();

-- ============ 6. GRANTS ============
revoke execute on function public.journal_list(uuid, date, date, uuid, uuid, text, int, int), public.journal_detail(uuid, uuid),
  public.account_statement(uuid, text, date, date, uuid, uuid, int, int), public.trial_balance(uuid, date, date, uuid, uuid),
  public.profit_and_loss(uuid, date, date, uuid, uuid), public.balance_sheet(uuid, date, uuid), public.inventory_valuation(uuid, uuid, uuid),
  public.inventory_cost_history(uuid, uuid, uuid, int), public.period_list(uuid, uuid), public.chart_list(uuid, uuid),
  public.save_account(uuid, uuid, text, text, text, text, text, boolean) from public, anon;
grant execute on function public.journal_list(uuid, date, date, uuid, uuid, text, int, int), public.journal_detail(uuid, uuid),
  public.account_statement(uuid, text, date, date, uuid, uuid, int, int), public.trial_balance(uuid, date, date, uuid, uuid),
  public.profit_and_loss(uuid, date, date, uuid, uuid), public.balance_sheet(uuid, date, uuid), public.inventory_valuation(uuid, uuid, uuid),
  public.inventory_cost_history(uuid, uuid, uuid, int), public.period_list(uuid, uuid), public.chart_list(uuid, uuid),
  public.save_account(uuid, uuid, text, text, text, text, text, boolean) to authenticated, service_role;
