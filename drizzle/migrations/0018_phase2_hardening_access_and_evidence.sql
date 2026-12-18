-- Phase 2 hardening (1 of 4): granular authorization and record-specific evidence.
-- Findings 1 and 7 of the independent Phase 2 review.
--   * Physical readings (meters, dips, litres) are separated from money (cash, tenders, discounts, credit, deposits,
--     fiscal totals). Money needs sales.view, cash.view or assurance.view to read and sales.create or cash.create to write.
--   * Mixed records (shift header, reconciliation runs, daily report totals) lose their broad column grants and are
--     read through functions that remove what the caller may not see, including inside the stored JSON.
--   * Evidence is linked to the exact record it supports and is validated against the file that is really in storage.
-- Nothing here drops or rewrites existing rows.

-- ============ HELPERS ============
create function public.ops_lock_station(_station uuid) returns void
language sql security definer set search_path = public as $$
  select pg_advisory_xact_lock(hashtextextended('gofuel.station:' || _station::text, 0))
$$;

-- Does the caller hold one of the permissions at this station? (The demonstration seed identity keeps its Phase 2 rule.)
create function public.ops_can(_station uuid, _perms text[]) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(case when auth.uid() is not null then _station in (select public.perm_any_station_ids(_perms))
              else public.ops_actor() is not null
                   and exists (select 1 from public.stations s join public.organizations o on o.id = s.organization_id where s.id = _station and o.is_demo) end, false)
$$;

create function public.ops_require(_station uuid, _perms text[], _message text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.ops_can(_station, _perms), false) then raise exception '%', _message; end if;
end $$;

-- The same question for another person (used to validate a case reviewer, never for the caller's own rights).
create function public.user_can(_user uuid, _station uuid, _perms text[]) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.stations s
    join public.member_roles mr on mr.organization_id = s.organization_id
    join public.organization_members m on m.id = mr.member_id
    join public.profiles p on p.id = m.user_id
    join public.role_permissions rp on rp.role_id = mr.role_id
    where s.id = _station and m.user_id = _user and m.status = 'active' and not p.is_suspended and rp.permission_key = any(_perms)
      and ((mr.legal_entity_id is null and mr.station_id is null) or (mr.station_id is null and mr.legal_entity_id = s.legal_entity_id) or mr.station_id = s.id))
$$;

-- Which permission records a money entry of a category: sales entries need sales.create, cash custody entries need cash.create.
create function public.money_category_perm(_category text) returns text
language sql immutable set search_path = public as $$
  select case when _category like 'sale\_%' then 'sales.create' else 'cash.create' end
$$;

-- Which permissions may read a discrepancy case of a type.
create function public.case_view_perms(_type text) returns text[]
language sql immutable set search_path = public as $$
  select case when _type = 'cash_variance' then array['cash.view', 'assurance.view']
              when _type in ('sales_gap', 'fiscal_mismatch') then array['sales.view', 'assurance.view']
              else array['operations.view', 'inventory.view', 'assurance.view'] end
$$;

-- ============ MONEY ENTRIES: declaration and decision are different facts ============
alter table public.shift_money_records
  add column decision text check (decision in ('approved', 'rejected')),
  add column decided_by uuid, add column decided_at timestamptz, add column decision_reason text,
  add constraint shift_money_decision_complete check ((decision is null) = (decided_by is null) and (decision is null) = (decided_at is null));
comment on column public.shift_money_records.authorized_by_name is 'A name typed by the person who recorded the entry. It is a declaration, not an approval; an approval is decision = approved with decided_by.';

create or replace function public.record_shift_money(_shift uuid, _category text, _amount numeric, _details jsonb, _idempotency_key text) returns uuid
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; _out uuid; d jsonb := coalesce(_details, '{}'::jsonb);
begin
  sh := public.shift_editable(_shift, array['operations.view', 'operations.create', 'operations.update', 'cash.view', 'cash.create', 'sales.view', 'sales.create']);
  if _category is null or _category not in ('sale_cash', 'sale_mobile_money', 'sale_card', 'sale_bank_transfer', 'sale_credit', 'sale_other', 'sale_discount',
      'debtor_collection_cash', 'prepayment_cash', 'cash_transfer_in', 'cash_expense', 'cash_deposit', 'cash_transfer_out', 'cash_refund',
      'debtor_collection_electronic', 'prepayment_electronic') then raise exception 'Unknown type of entry'; end if;
  perform public.ops_require(sh.station_id, array[public.money_category_perm(_category)],
    case when _category like 'sale\_%' then 'Your role does not allow recording sales, discounts or credit for this station'
         else 'Your role does not allow recording cash, deposits, expenses or collections for this station' end);
  select id into _out from public.shift_money_records where shift_id = sh.id and idempotency_key = _idempotency_key;
  if _out is not null then return _out; end if;
  if nullif(btrim(_idempotency_key), '') is null then raise exception 'Missing request key'; end if;
  if _amount is null or _amount <= 0 or _amount <> round(_amount, 2) then raise exception 'Enter an amount greater than zero with at most two decimals'; end if;
  if _category in ('sale_credit', 'debtor_collection_cash', 'debtor_collection_electronic', 'prepayment_cash', 'prepayment_electronic') and nullif(btrim(d->>'counterparty'), '') is null then
    raise exception 'Name the customer'; end if;
  if _category in ('cash_expense', 'cash_refund', 'sale_discount') and (nullif(btrim(d->>'authorized_by_name'), '') is null or nullif(btrim(d->>'note'), '') is null) then
    raise exception 'Describe this entry and name the person who approved it'; end if;
  if _category in ('cash_deposit', 'cash_transfer_in', 'cash_transfer_out') and nullif(btrim(d->>'reference'), '') is null then raise exception 'Enter the deposit slip or transfer reference'; end if;
  if (d->>'product_id') is not null and not exists (select 1 from public.fuel_products p where p.id = (d->>'product_id')::uuid and p.organization_id = sh.organization_id) then
    raise exception 'Product does not belong to this organization'; end if;
  insert into public.shift_money_records (organization_id, legal_entity_id, station_id, shift_id, category, amount, counterparty, reference, note, authorized_by_name, product_id, litres, verification, recorded_by, idempotency_key)
  values (sh.organization_id, sh.legal_entity_id, sh.station_id, sh.id, _category, _amount, nullif(btrim(d->>'counterparty'), ''), nullif(btrim(d->>'reference'), ''), nullif(btrim(d->>'note'), ''),
          nullif(btrim(d->>'authorized_by_name'), ''), (d->>'product_id')::uuid, (d->>'litres')::numeric,
          case when _category in ('sale_mobile_money', 'sale_card', 'sale_bank_transfer', 'cash_deposit', 'debtor_collection_electronic', 'prepayment_electronic') then 'awaiting_verification' else 'manager_reported' end,
          public.ops_actor(), _idempotency_key)
  returning id into _out;
  return _out;
end $$;

create or replace function public.void_shift_record(_kind text, _id uuid, _reason text) returns void
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; _shift uuid; _cat text;
begin
  if _kind = 'money' then select shift_id, category into _shift, _cat from public.shift_money_records where id = _id and voided_at is null;
  elsif _kind = 'non_sale' then select shift_id into _shift from public.non_sale_dispensing where id = _id and voided_at is null;
  else raise exception 'Unknown record type'; end if;
  sh := public.shift_editable(_shift, array['operations.view', 'operations.create', 'operations.update', 'cash.view', 'cash.create', 'sales.view', 'sales.create']);
  if _kind = 'money' then
    perform public.ops_require(sh.station_id, array[public.money_category_perm(_cat)], 'Your role does not allow removing this kind of entry');
  else
    perform public.ops_require(sh.station_id, array['operations.update', 'operations.create'], 'Your role does not allow removing this kind of entry');
  end if;
  if nullif(btrim(_reason), '') is null then raise exception 'Give the reason for removing this entry'; end if;
  if _kind = 'money' then update public.shift_money_records set voided_at = now(), voided_by = public.ops_actor(), void_reason = btrim(_reason) where id = _id;
  else update public.non_sale_dispensing set voided_at = now(), voided_by = public.ops_actor(), void_reason = btrim(_reason) where id = _id; end if;
end $$;

-- A discount, cash expense or refund is a declaration until a second, signed-in person with the approval right decides it.
create function public.decide_shift_money(_record uuid, _approve boolean, _reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare m public.shift_money_records; sh public.shifts; a uuid := public.ops_actor();
begin
  select * into m from public.shift_money_records where id = _record;
  if not found then raise exception 'Entry not found'; end if;
  sh := public.shift_editable(m.shift_id, array['operations.view', 'cash.view', 'sales.view', 'assurance.view']);
  if m.category not in ('sale_discount', 'cash_expense', 'cash_refund') then raise exception 'This kind of entry does not need an approval'; end if;
  perform public.ops_require(sh.station_id, case when m.category = 'sale_discount' then array['sales.approve'] when m.category = 'cash_expense' then array['cash.approve', 'expenses.approve'] else array['cash.approve'] end,
    'Your role does not allow approving this kind of entry');
  if m.voided_at is not null then raise exception 'This entry was removed'; end if;
  if m.decision is not null then raise exception 'This entry has already been decided'; end if;
  if m.recorded_by = a then raise exception 'You cannot approve an entry you recorded'; end if;
  if _approve is null then raise exception 'Choose approve or reject'; end if;
  if not _approve and nullif(btrim(_reason), '') is null then raise exception 'Give a reason for rejecting'; end if;
  update public.shift_money_records set decision = case when _approve then 'approved' else 'rejected' end, decided_by = a, decided_at = now(), decision_reason = nullif(btrim(_reason), '') where id = m.id;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
  values (m.organization_id, m.legal_entity_id, m.station_id, 'money_record', m.id, case when _approve then 'approved' else 'rejected' end, a, nullif(btrim(_reason), ''));
end $$;

-- The cash count and the fiscal total are cash custody facts: only someone who may record cash can enter them.
create or replace function public.set_shift_closing(_shift uuid, _counted_cash numeric, _fiscal_total numeric, _fiscal_reference text, _variance_explanation text) returns void
language plpgsql security definer set search_path = public as $$
declare sh public.shifts;
begin
  sh := public.shift_editable(_shift, array['operations.view', 'operations.create', 'operations.update', 'cash.view', 'cash.create', 'sales.view']);
  perform public.ops_require(sh.station_id, array['cash.create'], 'Your role does not allow recording the cash count or the fiscal total');
  if _counted_cash is not null and (_counted_cash < 0 or _counted_cash <> round(_counted_cash, 2)) then raise exception 'Enter the counted cash with at most two decimals'; end if;
  if _fiscal_total is not null and _fiscal_total < 0 then raise exception 'The fiscal total cannot be negative'; end if;
  if _fiscal_total is not null and nullif(btrim(_fiscal_reference), '') is null then raise exception 'Enter the fiscal report reference'; end if;
  update public.shifts set counted_cash = _counted_cash, fiscal_total = _fiscal_total, fiscal_reference = nullif(btrim(_fiscal_reference), ''),
    variance_explanation = nullif(btrim(_variance_explanation), '') where id = sh.id;
  perform public.ops_mark_closing(sh);
end $$;

-- ============ REDACTION OF STORED CALCULATIONS ============
-- Removes sales figures and/or cash figures from a calculation, including the nested JSON, and recomputes the overall
-- status from what remains so that a hidden cash result cannot be inferred from it.
create function public.ops_redact_calc(_calc jsonb, _sales boolean, _cash boolean) returns jsonb
language plpgsql immutable set search_path = public as $$
declare c jsonb := _calc;
  sales_money text[] := array['sale_mobile_money', 'sale_card', 'sale_bank_transfer', 'sale_credit', 'sale_other', 'sale_discount', 'declared_sales', 'discounts',
    'discounts_declared_not_approved', 'expected_net_sales', 'sales_gap', 'electronic_total', 'fiscal_total', 'fiscal_gap', 'fiscal_reference'];
  cash_money text[] := array['opening_float', 'debtor_collection_cash', 'prepayment_cash', 'cash_transfer_in', 'cash_expense', 'cash_deposit', 'cash_transfer_out', 'cash_refund',
    'debtor_collection_electronic', 'prepayment_electronic', 'expected_cash', 'counted_cash', 'cash_variance', 'cash_out_declared_not_approved', 'awaiting_settlement'];
begin
  if c is null or (_sales and _cash) or not (c ? 'results') then return c; end if;
  if not _sales then
    if c ? 'money' then c := jsonb_set(c, '{money}', (c->'money') - sales_money); end if;
    if c ? 'totals' then c := jsonb_set(c, '{totals}', (c->'totals') - array['expected_sales', 'declared_sales', 'sales_gap']); end if;
    if c ? 'nozzles' then
      c := jsonb_set(c, '{nozzles}', (select coalesce(jsonb_agg((n.v - 'expected_sales') || jsonb_build_object('segments',
            (select coalesce(jsonb_agg(sg.v - 'value' order by sg.i), '[]'::jsonb) from jsonb_array_elements(n.v->'segments') with ordinality sg(v, i))) order by n.i), '[]'::jsonb)
          from jsonb_array_elements(c->'nozzles') with ordinality n(v, i)));
    end if;
    if c ? 'products' then
      c := jsonb_set(c, '{products}', (select coalesce(jsonb_agg(p.v - 'expected_sales' order by p.i), '[]'::jsonb) from jsonb_array_elements(c->'products') with ordinality p(v, i)));
    end if;
  end if;
  if not _cash then
    if c ? 'money' then c := jsonb_set(c, '{money}', (c->'money') - cash_money); end if;
    if c ? 'totals' then c := jsonb_set(c, '{totals}', (c->'totals') - array['expected_cash', 'counted_cash', 'cash_variance']); end if;
  end if;
  if not _sales and not _cash and c ? 'money' then c := jsonb_set(c, '{money}', '{}'::jsonb); end if;
  c := c - 'declarations';
  c := jsonb_set(c, '{results}', (select coalesce(jsonb_agg(e.v order by e.i), '[]'::jsonb) from jsonb_array_elements(c->'results') with ordinality e(v, i)
        where e.v->>'source' = 'fuel_stock' or (_sales and e.v->>'source' in ('meter_sales', 'tender_allocation', 'fiscal')) or (_cash and e.v->>'source' in ('cash', 'settlement'))));
  c := c || jsonb_build_object(
    'overall_status', (select case when bool_or(e->>'status' = 'critical_exception') then 'critical_exception'
                                   when bool_or(e->>'status' = 'unresolved_discrepancy') then 'unresolved_discrepancy'
                                   when bool_or(e->>'status' in ('pending_verification', 'unavailable')) then 'pending_verification'
                                   else 'reconciled' end from jsonb_array_elements(c->'results') e),
    'has_discrepancy', (select coalesce(bool_or(e->>'status' in ('critical_exception', 'unresolved_discrepancy')), false) from jsonb_array_elements(c->'results') e),
    'redacted', jsonb_build_object('sales', not _sales, 'cash', not _cash));
  return c;
end $$;

create or replace function public.shift_preview(_shift uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sh public.shifts; s public.stations;
begin
  select * into sh from public.shifts where id = _shift;
  s := public.ops_station(sh.station_id, array['operations.view', 'sales.view', 'cash.view', 'assurance.view']);
  begin
    return public.ops_redact_calc(public.shift_calc(sh.id), public.ops_can(s.id, array['sales.view', 'assurance.view']), public.ops_can(s.id, array['cash.view', 'assurance.view']));
  exception when raise_exception then
    return jsonb_build_object('ok', false, 'problem', sqlerrm);
  end;
end $$;

-- One shift: the money part of its header and every reconciliation run, with what the caller may not see removed.
create function public.shift_view(_shift uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sh public.shifts; s public.stations; _sales boolean; _cash boolean;
begin
  select * into sh from public.shifts where id = _shift;
  if not found then raise exception 'You do not have access to this station'; end if;
  s := public.ops_station(sh.station_id, array['operations.view', 'inventory.view', 'pumps.view', 'sales.view', 'cash.view', 'assurance.view']);
  _sales := public.ops_can(s.id, array['sales.view', 'assurance.view']);
  _cash := public.ops_can(s.id, array['cash.view', 'assurance.view']);
  return jsonb_build_object(
    'can', jsonb_build_object('sales', _sales, 'cash', _cash),
    'money', case when _cash then jsonb_build_object('opening_float', sh.opening_float::text, 'float_note', sh.float_note, 'counted_cash', sh.counted_cash::text) else '{}'::jsonb end
          || case when _sales or _cash then jsonb_build_object('fiscal_total', sh.fiscal_total::text, 'fiscal_reference', sh.fiscal_reference, 'variance_explanation', sh.variance_explanation) else '{}'::jsonb end,
    'runs', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'report_version', r.report_version, 'run_version', r.run_version, 'computed_at', r.computed_at, 'is_current', r.is_current,
                 'overall_status', x.c->>'overall_status', 'result', x.c) order by r.run_version desc), '[]'::jsonb)
               from public.reconciliation_runs r cross join lateral (select public.ops_redact_calc(r.result, _sales, _cash) c) x where r.shift_id = sh.id));
end $$;

-- Shift list with the current reconciliation summary, scoped and redacted.
create function public.shift_list(_org uuid, _from date default null, _to date default null, _statuses text[] default null, _entity uuid default null, _station uuid default null, _limit integer default 200) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ids uuid[]; sids uuid[]; cids uuid[];
begin
  ids := public.ops_scope(_org, array['operations.view', 'sales.view', 'cash.view', 'assurance.view'], _entity, _station);
  select coalesce(array_agg(x), '{}') into sids from unnest(ids) x where x in (select public.perm_any_station_ids(array['sales.view', 'assurance.view']));
  select coalesce(array_agg(x), '{}') into cids from unnest(ids) x where x in (select public.perm_any_station_ids(array['cash.view', 'assurance.view']));
  return (select coalesce(jsonb_agg(q.x), '[]'::jsonb) from (
    select jsonb_build_object('id', sh.id, 'station_id', sh.station_id, 'business_date', sh.business_date, 'name', sh.name, 'status', sh.status, 'opened_at', sh.opened_at,
             'submitted_at', sh.submitted_at, 'is_late', sh.is_late, 'needs_rereconciliation', sh.needs_rereconciliation, 'report_version', sh.report_version,
             'run_version', r.run_version, 'overall_status', x.c->>'overall_status', 'totals', x.c->'totals', 'redacted', x.c->'redacted') x
      from public.shifts sh left join public.reconciliation_runs r on r.shift_id = sh.id and r.is_current
      left join lateral (select public.ops_redact_calc(r.result, sh.station_id = any(sids), sh.station_id = any(cids)) c) x on true
     where sh.station_id = any(ids) and (_from is null or sh.business_date >= _from) and (_to is null or sh.business_date <= _to) and (_statuses is null or sh.status = any(_statuses))
     order by sh.business_date desc, sh.opened_at desc limit least(greatest(coalesce(_limit, 200), 1), 500)) q);
end $$;

-- ============ COLUMN GRANTS ON MIXED RECORDS ============
revoke select on public.shifts from authenticated;
grant select (id, organization_id, legal_entity_id, station_id, business_date, template_id, name, status, opened_at, opened_by, closing_started_at, closed_at,
  submitted_at, submitted_by, reviewed_by, reviewed_at, approved_at, opening_notes, report_version, needs_rereconciliation, is_late, row_version) on public.shifts to authenticated;
revoke select on public.reconciliation_runs from authenticated;
grant select (id, organization_id, legal_entity_id, station_id, shift_id, business_date, report_version, run_version, formula_version, computed_at, computed_by, is_current)
  on public.reconciliation_runs to authenticated;
alter table public.daily_station_reports add column source_runs jsonb not null default '[]'::jsonb;
revoke select on public.daily_station_reports from authenticated;
grant select (id, organization_id, legal_entity_id, station_id, business_date, version, status, shift_count, approved_shift_count, late_shift_count, missing,
  generated_at, generated_by, approved_by, approved_at, source_runs) on public.daily_station_reports to authenticated;

-- ============ ROW POLICIES BY KIND OF CONTENT ============
drop policy shift_money_records_select on public.shift_money_records;
create policy shift_money_records_select on public.shift_money_records for select to authenticated using (
  station_id in (select public.perm_any_station_ids(array['assurance.view']))
  or (category like 'sale\_%' and station_id in (select public.perm_any_station_ids(array['sales.view'])))
  or ((category not like 'sale\_%' or category = 'sale_cash') and station_id in (select public.perm_any_station_ids(array['cash.view']))));

drop policy reconciliation_results_select on public.reconciliation_results;
create policy reconciliation_results_select on public.reconciliation_results for select to authenticated using (
  (source = 'fuel_stock' and station_id in (select public.perm_any_station_ids(array['operations.view', 'inventory.view', 'assurance.view'])))
  or (source in ('meter_sales', 'tender_allocation', 'fiscal') and station_id in (select public.perm_any_station_ids(array['sales.view', 'assurance.view'])))
  or (source in ('cash', 'settlement') and station_id in (select public.perm_any_station_ids(array['cash.view', 'assurance.view']))));

drop policy pending_posting_events_select on public.pending_posting_events;
create policy pending_posting_events_select on public.pending_posting_events for select to authenticated using (
  station_id in (select public.perm_any_station_ids(array['finance.view', 'ledger.view', 'assurance.view']))
  or (event_type in ('fuel_sales', 'non_sale_dispensing') and station_id in (select public.perm_any_station_ids(array['sales.view'])))
  or (event_type = 'cash_custody' and station_id in (select public.perm_any_station_ids(array['cash.view'])))
  or (event_type in ('fuel_delivery', 'stock_adjustment', 'stock_opening_balance', 'stock_transfer') and station_id in (select public.perm_any_station_ids(array['inventory.view']))));

drop policy discrepancy_cases_select on public.discrepancy_cases;
create policy discrepancy_cases_select on public.discrepancy_cases for select to authenticated using (
  (case_type = 'cash_variance' and station_id in (select public.perm_any_station_ids(array['cash.view', 'assurance.view'])))
  or (case_type in ('sales_gap', 'fiscal_mismatch') and station_id in (select public.perm_any_station_ids(array['sales.view', 'assurance.view'])))
  or (case_type not in ('cash_variance', 'sales_gap', 'fiscal_mismatch') and station_id in (select public.perm_any_station_ids(array['operations.view', 'inventory.view', 'assurance.view']))));

drop policy discrepancy_case_events_select on public.discrepancy_case_events;
create policy discrepancy_case_events_select on public.discrepancy_case_events for select to authenticated using (
  case_id in (select c.id from public.discrepancy_cases c));

-- A decision on a money entry is visible only to people who may see money.
create policy approvals_money_restrict on public.approvals as restrictive for select to authenticated using (
  subject_type <> 'money_record' or station_id in (select public.perm_any_station_ids(array['cash.view', 'sales.view', 'assurance.view'])));

-- ============ EVIDENCE: linked to one record, checked against the stored file ============
alter table public.evidence_files drop constraint evidence_files_subject_type_check;
alter table public.evidence_files add constraint evidence_files_subject_type_check check (subject_type in (
  'shift', 'delivery', 'transfer', 'adjustment', 'meter_event', 'case', 'calibration_chart', 'money_record', 'incident',
  'pump_reading', 'tank_reading', 'cash_count', 'fiscal_report', 'daily_report'));
alter table public.evidence_files add column storage_etag text;
comment on column public.evidence_files.storage_etag is 'Content tag reported by storage for the stored file when it was registered.';

drop policy evidence_files_select on public.evidence_files;
create policy evidence_files_select on public.evidence_files for select to authenticated using (
  (subject_type in ('money_record', 'cash_count', 'fiscal_report') and station_id in (select public.perm_any_station_ids(array['cash.view', 'sales.view', 'assurance.view'])))
  or (subject_type = 'case' and subject_id in (select c.id from public.discrepancy_cases c))
  or (subject_type not in ('money_record', 'cash_count', 'fiscal_report', 'case')
      and station_id in (select public.perm_any_station_ids(array['operations.view', 'inventory.view', 'pumps.view', 'sales.view', 'cash.view', 'assurance.view']))));

create or replace function public.register_evidence(_station uuid, _subject_type text, _subject_id uuid, _storage_path text, _file_name text, _mime_type text, _size_bytes bigint, _note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; _out uuid; a uuid := public.ops_actor(); _sub uuid; _perms text[]; _cat text; _ctype text; _meta jsonb; _found boolean; _mime text; _size bigint;
begin
  s := public.ops_station(_station, array['operations.create', 'operations.update', 'operations.submit', 'operations.approve', 'inventory.create', 'inventory.update', 'inventory.configure',
    'cash.create', 'sales.create', 'pumps.create', 'pumps.configure', 'assurance.update']);
  -- the record decides the station and the permission; neither is taken from the caller on trust
  case _subject_type
    when 'shift' then select station_id into _sub from public.shifts where id = _subject_id; _perms := array['operations.create', 'operations.update'];
    when 'cash_count' then select station_id into _sub from public.shifts where id = _subject_id; _perms := array['cash.create'];
    when 'fiscal_report' then select station_id into _sub from public.shifts where id = _subject_id; _perms := array['cash.create', 'sales.create'];
    when 'pump_reading' then select station_id into _sub from public.pump_readings where id = _subject_id; _perms := array['operations.create', 'operations.update'];
    when 'tank_reading' then select station_id into _sub from public.tank_readings where id = _subject_id; _perms := array['operations.create', 'operations.update', 'inventory.create'];
    when 'money_record' then select station_id, category into _sub, _cat from public.shift_money_records where id = _subject_id; _perms := array[public.money_category_perm(_cat)];
    when 'delivery' then select station_id into _sub from public.fuel_deliveries where id = _subject_id; _perms := array['inventory.create'];
    when 'transfer' then select s.id into _sub from public.stock_transfers x where x.id = _subject_id and (x.station_id = s.id or x.to_station_id = s.id); _perms := array['inventory.create'];
    when 'adjustment' then select station_id into _sub from public.stock_adjustments where id = _subject_id; _perms := array['inventory.create', 'inventory.configure'];
    when 'meter_event' then select station_id into _sub from public.meter_events where id = _subject_id; _perms := array['pumps.create', 'pumps.configure'];
    when 'calibration_chart' then select station_id into _sub from public.tank_calibration_charts where id = _subject_id; _perms := array['inventory.update', 'inventory.configure'];
    when 'incident' then select station_id into _sub from public.operational_incidents where id = _subject_id; _perms := array['operations.create', 'operations.update', 'inventory.create'];
    when 'case' then select station_id, case_type into _sub, _ctype from public.discrepancy_cases where id = _subject_id; _perms := array['assurance.update', 'operations.approve', 'operations.update', 'inventory.update'];
    when 'daily_report' then select station_id into _sub from public.daily_station_reports where id = _subject_id; _perms := array['operations.submit', 'operations.approve'];
    else raise exception 'Unknown kind of record for evidence';
  end case;
  if _sub is null then raise exception 'The record this evidence belongs to was not found at this station'; end if;
  if _sub <> s.id then raise exception 'The record this evidence belongs to is at another station'; end if;
  perform public.ops_require(s.id, _perms, 'Your role does not allow attaching evidence to this kind of record');
  if _ctype is not null then perform public.ops_require(s.id, public.case_view_perms(_ctype), 'Your role does not allow attaching evidence to this kind of record'); end if;
  if _storage_path is null or _storage_path not like s.organization_id::text || '/' || s.id::text || '/' || a::text || '/%' then
    raise exception 'Evidence must be stored under this station, in your own upload folder'; end if;
  select true, o.metadata into _found, _meta from storage.objects o where o.bucket_id = 'evidence' and o.name = _storage_path;
  if not coalesce(_found, false) then raise exception 'The file was not found in evidence storage; upload it first'; end if;
  if exists (select 1 from public.evidence_files e where e.storage_path = _storage_path) then raise exception 'This file is already attached as evidence'; end if;
  -- what storage holds wins over what the caller says about the file
  _mime := coalesce(_meta->>'mimetype', _mime_type); _size := coalesce((_meta->>'size')::bigint, _size_bytes);
  if _mime is null or _mime not in ('image/jpeg', 'image/png', 'image/webp', 'application/pdf') then raise exception 'Only JPEG, PNG, WebP or PDF files are accepted'; end if;
  if _size is null or _size <= 0 or _size > 10485760 then raise exception 'Files must be 10 MB or smaller'; end if;
  insert into public.evidence_files (organization_id, legal_entity_id, station_id, subject_type, subject_id, storage_path, file_name, mime_type, size_bytes, note, uploaded_by, storage_etag)
  values (s.organization_id, s.legal_entity_id, s.id, _subject_type, _subject_id, _storage_path, left(coalesce(nullif(btrim(_file_name), ''), 'file'), 200), _mime, _size, nullif(btrim(_note), ''), a, _meta->>'eTag')
  returning id into _out;
  return _out;
end $$;

-- Storage: a file can be read only once it is registered against a record the caller may see; uploads go to the
-- caller's own folder of a station where they may record something. There is still no update or delete policy.
drop policy "evidence_read_own_stations" on storage.objects;
drop policy "evidence_upload_own_stations" on storage.objects;
create policy "evidence_read_registered" on storage.objects for select to authenticated
  using (bucket_id = 'evidence' and name in (select e.storage_path from public.evidence_files e));
create policy "evidence_upload_own_folder" on storage.objects for insert to authenticated
  with check (bucket_id = 'evidence' and split_part(name, '/', 3) = (select auth.uid())::text
    and public.evidence_station(name) in (select public.perm_any_station_ids(array['operations.create', 'operations.update', 'operations.submit', 'operations.approve',
      'inventory.create', 'inventory.update', 'inventory.configure', 'cash.create', 'sales.create', 'pumps.create', 'pumps.configure', 'assurance.update'])));

-- Nobody can claim independent or hardware verification for a record they type in: no trusted source exists in Phase 2.
create function public.ops_provenance_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if new.provenance is distinct from 'manager_reported' then
    raise exception 'Only a trusted independent source can mark a record as evidence-backed, verified or hardware sourced';
  end if;
  return new;
end $$;
create trigger tank_readings_provenance before insert or update of provenance on public.tank_readings for each row execute function public.ops_provenance_guard();
create trigger pump_readings_provenance before insert or update of provenance on public.pump_readings for each row execute function public.ops_provenance_guard();
create trigger meter_events_provenance before insert or update of provenance on public.meter_events for each row execute function public.ops_provenance_guard();
create trigger fuel_deliveries_provenance before insert or update of provenance on public.fuel_deliveries for each row execute function public.ops_provenance_guard();
create trigger non_sale_dispensing_provenance before insert or update of provenance on public.non_sale_dispensing for each row execute function public.ops_provenance_guard();

-- ============ PRIVILEGES ============
revoke execute on function public.ops_lock_station(uuid), public.ops_can(uuid, text[]), public.ops_require(uuid, text[], text), public.user_can(uuid, uuid, text[]),
  public.money_category_perm(text), public.case_view_perms(text), public.ops_redact_calc(jsonb, boolean, boolean), public.ops_provenance_guard(),
  public.decide_shift_money(uuid, boolean, text), public.shift_view(uuid), public.shift_list(uuid, date, date, text[], uuid, uuid, integer) from public, anon, authenticated;
grant execute on function public.decide_shift_money(uuid, boolean, text), public.shift_view(uuid), public.shift_list(uuid, date, date, text[], uuid, uuid, integer) to authenticated, service_role;
