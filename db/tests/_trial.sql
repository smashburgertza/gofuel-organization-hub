-- Phase 2 hardening (follow-up): one open fuel case per tank, and no zero litres shown to people who may not see litres.

-- Owner decision: an unchanged or changed fuel gap of a tank is carried on the case that already tracks that tank.
create or replace function public.ops_write_run(_sh public.shifts, _calc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare _run uuid; _rv integer; s public.stations; e jsonb; tkj jsonb; _sev text; _state text; tkcode text; c public.discrepancy_cases; _carried uuid; _key text; _seen text[] := '{}';
begin
  select * into s from public.stations where id = _sh.station_id;
  update public.reconciliation_runs set is_current = false where shift_id = _sh.id and is_current;
  _rv := coalesce((select max(run_version) from public.reconciliation_runs where shift_id = _sh.id), 0) + 1;
  insert into public.reconciliation_runs (organization_id, legal_entity_id, station_id, shift_id, business_date, report_version, run_version, formula_version, computed_by, result, overall_status)
  values (_sh.organization_id, _sh.legal_entity_id, _sh.station_id, _sh.id, _sh.business_date, _sh.report_version, _rv, _calc->>'formula_version', public.ops_actor(), _calc, _calc->>'overall_status')
  returning id into _run;
  insert into public.reconciliation_results (organization_id, station_id, run_id, source, tank_id, verification, status, unit, expected, actual, variance, tolerance, denominator, variance_pct, note)
  select _sh.organization_id, _sh.station_id, _run, x->>'source', (x->>'tank_id')::uuid, x->>'verification', x->>'status', x->>'unit', (x->>'expected')::numeric, (x->>'actual')::numeric,
         (x->>'variance')::numeric, (x->>'tolerance')::numeric, (x->>'denominator')::numeric, (x->>'variance_pct')::numeric, x->>'note'
    from jsonb_array_elements(_calc->'results') x;

  for e in select * from jsonb_array_elements(_calc->'results') loop
    continue when e->>'source' not in ('fuel_stock', 'cash', 'tender_allocation', 'fiscal');
    _state := case when e->>'status' in ('unresolved_discrepancy', 'critical_exception') then 'discrepancy'
                   when e->>'status' in ('reconciled', 'reconciled_with_approved_adjustment') then 'within' else 'unavailable' end;
    _sev := case when e->>'status' = 'critical_exception' then 'critical' else 'high' end;
    if e->>'source' = 'fuel_stock' then
      _key := _sh.id::text || ':tank:' || (e->>'tank_id');
      select code into tkcode from public.tanks where id = (e->>'tank_id')::uuid;
      -- A tank has one gap at a time. While an earlier case for this tank is not closed, a later shift updates that
      -- case with the current gap and how much it moved; it never opens a second case for the same litres.
      _carried := null;
      if not exists (select 1 from public.discrepancy_cases x where x.station_id = s.id and x.case_type = 'fuel_variance' and x.source_type = 'shift' and x.source_key = _key)
         and _state in ('within', 'discrepancy') then
        select x.id into _carried from public.discrepancy_cases x join public.shifts o on o.id = x.source_id
         where x.station_id = s.id and x.case_type = 'fuel_variance' and x.source_type = 'shift' and x.source_key like '%:tank:' || (e->>'tank_id')
           and x.status <> 'closed' and o.opened_at < _sh.opened_at order by o.opened_at desc limit 1;
      end if;
      if _carried is not null and _state = 'discrepancy' then
        update public.discrepancy_cases set litres = (e->>'variance')::numeric, severity = _sev, current_state = 'outstanding', current_checked_at = now(), current_verification = e->>'verification',
          status = case when status = 'awaiting_closure' then case when assigned_to is not null then 'assigned' else 'open' end else status end, row_version = row_version + 1 where id = _carried;
        insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
        values (s.organization_id, s.id, _carried, 'carried', public.ops_actor(),
          'The gap in tank ' || tkcode || ' was still present at the close of shift ' || _sh.name || ' ' || _sh.business_date::text || ': ' || (e->>'variance') || ' L, changed by ' || coalesce(e->>'change_in_shift', 'an unknown amount')
            || ' L during that shift. It is the gap of the same tank carried forward and updated, not an additional one.',
          jsonb_build_object('automatic', true, 'shift_id', _sh.id, 'run_id', _run, 'run_version', _rv, 'litres', e->>'variance', 'change_in_shift', e->>'change_in_shift'));
      elsif _carried is not null then
        -- the tank is back within tolerance at a later close: the earlier case waits for an independent reviewer, it is not closed here
        update public.discrepancy_cases set litres = (e->>'variance')::numeric, current_state = 'within_tolerance', current_checked_at = now(), current_verification = e->>'verification',
          status = case when status in ('open', 'assigned') then 'awaiting_closure' else status end, row_version = row_version + 1 where id = _carried;
        insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
        values (s.organization_id, s.id, _carried, 'awaiting_closure', public.ops_actor(),
          'At the close of shift ' || _sh.name || ' ' || _sh.business_date::text || ' the gap in tank ' || tkcode || ' is ' || (e->>'variance') || ' L, within tolerance. The case now waits for an independent reviewer to close it. This is a corrected or changed record; it is not recovered fuel.',
          jsonb_build_object('automatic', true, 'shift_id', _sh.id, 'run_id', _run, 'run_version', _rv, 'litres', e->>'variance', 'state', 'within_tolerance'));
      else
        perform public.ops_case_sync(s, _sh, 'fuel_variance', _key, 'Fuel variance in tank ' || tkcode || ' — ' || _sh.name || ' ' || _sh.business_date::text,
          'Physical closing stock is ' || (e->>'actual') || ' L against ' || (e->>'expected') || ' L expected by the book (' || (e->>'variance') || ' L, tolerance ' || (e->>'tolerance')
            || ' L). The gap when the shift opened was ' || coalesce(e->>'opening_gap', 'not known') || ' L and it changed by ' || coalesce(e->>'change_in_shift', 'an unknown amount') || ' L during the shift.'
            || ' This is a difference to explain, not a conclusion: check readings, calibration, deliveries, timing and temperature before anything else. If a leak is suspected, report it as a safety incident.',
          _state, _sev, null, (e->>'variance')::numeric, _run, _rv, e->>'verification');
      end if;
      _seen := _seen || ('fuel_variance|' || _key);
    elsif e->>'source' = 'cash' then
      perform public.ops_case_sync(s, _sh, 'cash_variance', _sh.id::text, 'Cash variance — ' || _sh.name || ' ' || _sh.business_date::text,
        'Counted cash is ' || (e->>'actual') || ' against ' || (e->>'expected') || ' expected (' || (e->>'variance') || ', tolerance ' || (e->>'tolerance') || '). Review the cash records, deposits and expenses of the shift.',
        _state, _sev, (e->>'variance')::numeric, null, _run, _rv, e->>'verification');
      _seen := _seen || ('cash_variance|' || _sh.id::text);
    elsif e->>'source' = 'tender_allocation' then
      perform public.ops_case_sync(s, _sh, 'sales_gap', _sh.id::text, 'Sales allocation gap — ' || _sh.name || ' ' || _sh.business_date::text,
        'Sales declared by payment type total ' || (e->>'actual') || ' against ' || (e->>'expected') || ' expected from the meters (' || (e->>'variance') || ', tolerance ' || (e->>'tolerance') || ').',
        _state, _sev, (e->>'variance')::numeric, null, _run, _rv, e->>'verification');
      _seen := _seen || ('sales_gap|' || _sh.id::text);
    else
      perform public.ops_case_sync(s, _sh, 'fiscal_mismatch', _sh.id::text, 'Fiscal total differs — ' || _sh.name || ' ' || _sh.business_date::text,
        'The fiscal total entered is ' || coalesce(e->>'actual', 'not available') || ' against ' || (e->>'expected') || ' expected from the meters (' || coalesce(e->>'variance', 'no comparison') || ').',
        _state, _sev, (e->>'variance')::numeric, null, _run, _rv, e->>'verification');
      _seen := _seen || ('fiscal_mismatch|' || _sh.id::text);
    end if;
  end loop;
  -- a case of this shift whose comparison is no longer in the calculation at all: the source is unavailable, not resolved
  for c in select * from public.discrepancy_cases x where x.source_type = 'shift' and x.source_id = _sh.id and x.case_type in ('fuel_variance', 'cash_variance', 'sales_gap', 'fiscal_mismatch')
              and not (x.case_type || '|' || x.source_key = any(_seen)) loop
    perform public.ops_case_sync(s, _sh, c.case_type, c.source_key, c.title, c.summary, 'unavailable', c.severity, null, null, _run, _rv, 'unavailable');
  end loop;
  -- safety: a closing reading above the safe working capacity is escalated, never treated as normal
  for tkj in select * from jsonb_array_elements(_calc->'tanks') loop
    if (tkj->>'above_safe_capacity')::boolean then
      perform public.ops_open_case(s, 'tank_over_safe_capacity', 'critical', 'shift', _sh.id, _sh.id::text || ':tank:' || (tkj->>'tank_id'),
        'Tank ' || (tkj->>'code') || ' is above its safe working capacity',
        'The closing reading of tank ' || (tkj->>'code') || ' (' || (tkj->>'physical') || ' L) is above its safe working capacity. Follow the site emergency procedure now and arrange an inspection by a qualified person. GoFuel AI does not conclude what caused it.',
        null, (tkj->>'physical')::numeric);
    end if;
    if (tkj->>'book_negative')::boolean then
      perform public.ops_open_case(s, 'negative_book_stock', 'high', 'shift', _sh.id, _sh.id::text || ':tank:' || (tkj->>'tank_id'),
        'Book stock of tank ' || (tkj->>'code') || ' is below zero',
        'The book expects ' || (tkj->>'expected_book') || ' L in tank ' || (tkj->>'code') || ' at the close of shift ' || _sh.name || ' ' || _sh.business_date::text
          || '. A tank cannot hold less than nothing, so a delivery, transfer, opening balance or reading is missing or wrong. Review the records; this is not a conclusion about anyone.',
        null, (tkj->>'expected_book')::numeric);
    end if;
  end loop;
  return _run;
end $$;

-- A person with no right to see operations gets no litre totals at all (not a misleading 0.000).
create or replace function public.ops_dashboard(_org uuid, _from date, _to date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ids uuid[]; pids uuid[]; sids uuid[]; cids uuid[]; iids uuid[]; fids uuid[]; gaps jsonb;
begin
  ids := public.ops_scope(_org, array['operations.view', 'inventory.view', 'sales.view', 'cash.view', 'assurance.view'], _entity, _station);
  if _from is null or _to is null or _to < _from then raise exception 'Choose a valid date range'; end if;
  select coalesce(array_agg(x), '{}') into pids from unnest(ids) x where x in (select public.perm_any_station_ids(array['operations.view', 'inventory.view', 'assurance.view']));
  select coalesce(array_agg(x), '{}') into sids from unnest(ids) x where x in (select public.perm_any_station_ids(array['sales.view', 'assurance.view']));
  select coalesce(array_agg(x), '{}') into cids from unnest(ids) x where x in (select public.perm_any_station_ids(array['cash.view', 'assurance.view']));
  select coalesce(array_agg(x), '{}') into iids from unnest(ids) x where x in (select public.perm_any_station_ids(array['inventory.view']));
  select coalesce(array_agg(x), '{}') into fids from unnest(ids) x where x in (select public.perm_any_station_ids(array['finance.view', 'ledger.view', 'assurance.view']));
  if cardinality(pids) > 0 then gaps := public.ops_tank_gaps(pids, _from, _to); end if;
  return (
    with runs as (
      select r.*, sh.status as shift_status, sh.submitted_at, sh.is_late, sh.needs_rereconciliation,
             r.station_id = any(pids) as p_ok, r.station_id = any(sids) as s_ok, r.station_id = any(cids) as c_ok
        from public.reconciliation_runs r join public.shifts sh on sh.id = r.shift_id
       where r.is_current and r.station_id = any(ids) and r.business_date between _from and _to and sh.status in ('submitted', 'under_review', 'approved', 'locked')),
    sh as (select * from public.shifts x where x.station_id = any(ids) and x.business_date between _from and _to),
    cs as (select * from public.discrepancy_cases c where c.station_id = any(ids) and c.status <> 'closed'
              and case when c.case_type = 'cash_variance' then c.station_id = any(cids) when c.case_type in ('sales_gap', 'fiscal_mismatch') then c.station_id = any(sids) else c.station_id = any(pids) end)
    select jsonb_build_object(
      'scope', jsonb_build_object('from', _from, 'to', _to, 'station_count', cardinality(ids), 'entity_id', _entity, 'station_id', _station),
      'can', jsonb_build_object('operations', cardinality(pids) > 0, 'sales', cardinality(sids) > 0, 'cash', cardinality(cids) > 0,
        'sales_hidden_stations', cardinality(ids) - cardinality(sids), 'cash_hidden_stations', cardinality(ids) - cardinality(cids)),
      'totals', (select jsonb_build_object(
          'gross_litres', case when cardinality(pids) > 0 then coalesce(sum((result->'totals'->>'gross_litres')::numeric) filter (where p_ok), 0)::numeric(20,3)::text end,
          'non_sale_litres', case when cardinality(pids) > 0 then coalesce(sum((result->'totals'->>'non_sale_litres')::numeric) filter (where p_ok), 0)::numeric(20,3)::text end,
          'saleable_litres', case when cardinality(pids) > 0 then coalesce(sum((result->'totals'->>'saleable_litres')::numeric) filter (where p_ok), 0)::numeric(20,3)::text end,
          'expected_sales', case when cardinality(sids) > 0 then coalesce(sum((result->'totals'->>'expected_sales')::numeric) filter (where s_ok), 0)::numeric(20,2)::text end,
          'declared_sales', case when cardinality(sids) > 0 then coalesce(sum((result->'totals'->>'declared_sales')::numeric) filter (where s_ok), 0)::numeric(20,2)::text end,
          'sales_gap', case when cardinality(sids) > 0 then coalesce(sum((result->'totals'->>'sales_gap')::numeric) filter (where s_ok), 0)::numeric(20,2)::text end,
          'sales_gap_under', case when cardinality(sids) > 0 then coalesce(sum(least((result->'totals'->>'sales_gap')::numeric, 0)) filter (where s_ok), 0)::numeric(20,2)::text end,
          'sales_gap_over', case when cardinality(sids) > 0 then coalesce(sum(greatest((result->'totals'->>'sales_gap')::numeric, 0)) filter (where s_ok), 0)::numeric(20,2)::text end,
          'cash_variance', case when cardinality(cids) > 0 then coalesce(sum((result->'totals'->>'cash_variance')::numeric) filter (where c_ok), 0)::numeric(20,2)::text end,
          'cash_shortage', case when cardinality(cids) > 0 then coalesce(sum(least((result->'totals'->>'cash_variance')::numeric, 0)) filter (where c_ok), 0)::numeric(20,2)::text end,
          'cash_surplus', case when cardinality(cids) > 0 then coalesce(sum(greatest((result->'totals'->>'cash_variance')::numeric, 0)) filter (where c_ok), 0)::numeric(20,2)::text end,
          'reports_in_figures', count(*), 'last_submitted_at', max(submitted_at)) from runs),
      'stock_gap', gaps->'totals',
      'stock_gap_basis', gaps->>'basis',
      'shifts', (select jsonb_build_object('total', count(*), 'open', count(*) filter (where status in ('open', 'closing')), 'correction_requested', count(*) filter (where status = 'correction_requested'),
          'submitted', count(*) filter (where status in ('submitted', 'under_review')), 'approved', count(*) filter (where status in ('approved', 'locked')),
          'late', count(*) filter (where is_late), 'needs_rereconciliation', count(*) filter (where needs_rereconciliation)) from sh),
      'statuses', (select coalesce(jsonb_object_agg(st, n), '{}'::jsonb) from (
          select st, count(*) n from (select (public.ops_redact_calc(result, s_ok, c_ok))->>'overall_status' st from runs) z group by 1) q),
      'cases', (select jsonb_build_object('open', count(*), 'critical', count(*) filter (where severity = 'critical'),
          'overdue', count(*) filter (where response_due_at < now() and status in ('open', 'assigned')),
          'awaiting_closure', count(*) filter (where status = 'awaiting_closure'),
          'reopened', count(*) filter (where reopened_count > 0), 'figures_not_current', count(*) filter (where current_state in ('stale', 'source_unavailable'))) from cs),
      'awaiting_accounting', (select count(*) from public.pending_posting_events e where e.station_id = any(ids) and e.status = 'awaiting_accounting' and e.business_date between _from and _to
          and (e.station_id = any(fids) or (e.event_type in ('fuel_sales', 'non_sale_dispensing') and e.station_id = any(sids)) or (e.event_type = 'cash_custody' and e.station_id = any(cids))
               or (e.event_type in ('fuel_delivery', 'stock_adjustment', 'stock_opening_balance', 'stock_transfer') and e.station_id = any(iids)))),
      'tenders', (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from (
          select kv.key k, sum((kv.value)::numeric)::numeric(20,2)::text v from runs, jsonb_each_text(runs.result->'money') kv
           where kv.value is not null
             and (((kv.key like 'sale\_%' or kv.key in ('electronic_total', 'declared_sales', 'discounts', 'expected_net_sales')) and runs.s_ok)
               or ((kv.key = 'sale_cash' or kv.key like 'cash\_%' or kv.key like 'debtor\_%' or kv.key like 'prepayment\_%') and runs.c_ok))
             and kv.key not in ('cash_variance', 'cash_out_declared_not_approved')
           group by kv.key) q),
      'fiscal', case when cardinality(sids) > 0 then (select jsonb_build_object('reports_with_fiscal', count(*) filter (where result->'money'->>'fiscal_total' is not null),
          'reports_without_fiscal', count(*) filter (where result->'money'->>'fiscal_total' is null),
          'fiscal_total', sum((result->'money'->>'fiscal_total')::numeric)::numeric(20,2)::text,
          'expected_for_those', sum((result->'money'->>'expected_net_sales')::numeric) filter (where result->'money'->>'fiscal_total' is not null)::numeric(20,2)::text,
          'gap', sum((result->'money'->>'fiscal_gap')::numeric)::numeric(20,2)::text) from runs where s_ok) end,
      'products', (select coalesce(jsonb_agg(x order by x->>'code'), '[]'::jsonb) from (
          select jsonb_build_object('product_id', p->>'product_id', 'code', p->>'code', 'name', p->>'name',
                   'gross_litres', sum((p->>'gross_litres')::numeric)::numeric(20,3)::text, 'saleable_litres', sum((p->>'saleable_litres')::numeric)::numeric(20,3)::text,
                   'non_sale_litres', sum((p->>'non_sale_litres')::numeric)::numeric(20,3)::text,
                   'expected_sales', case when cardinality(sids) > 0 then coalesce(sum((p->>'expected_sales')::numeric) filter (where runs.s_ok), 0)::numeric(20,2)::text end) x
            from runs, jsonb_array_elements(runs.result->'products') p where runs.p_ok group by p->>'product_id', p->>'code', p->>'name') q),
      'nozzles', (select coalesce(jsonb_agg(x order by x->>'station_code', x->>'pump_code', x->>'code'), '[]'::jsonb) from (
          select jsonb_build_object('nozzle_id', n->>'nozzle_id', 'code', n->>'code', 'pump_code', n->>'pump_code', 'product_code', n->>'product_code', 'station_code', s.code,
                   'gross_litres', sum((n->>'gross_litres')::numeric)::numeric(20,3)::text, 'saleable_litres', sum((n->>'saleable_litres')::numeric)::numeric(20,3)::text,
                   'expected_sales', case when bool_or(runs.s_ok) then sum((n->>'expected_sales')::numeric)::numeric(20,2)::text end, 'reports', count(*)) x
            from runs join public.stations s on s.id = runs.station_id, jsonb_array_elements(runs.result->'nozzles') n where runs.p_ok
           group by n->>'nozzle_id', n->>'code', n->>'pump_code', n->>'product_code', s.code) q),
      'stations', (select coalesce(jsonb_agg(x order by x->>'code'), '[]'::jsonb) from (
          select jsonb_build_object('station_id', s.id, 'code', s.code, 'name', s.name,
                   'can', jsonb_build_object('operations', s.id = any(pids), 'sales', s.id = any(sids), 'cash', s.id = any(cids)),
                   'saleable_litres', case when s.id = any(pids) then coalesce(sum((r.result->'totals'->>'saleable_litres')::numeric), 0)::numeric(20,3)::text end,
                   'expected_sales', case when s.id = any(sids) then coalesce(sum((r.result->'totals'->>'expected_sales')::numeric), 0)::numeric(20,2)::text end,
                   'declared_sales', case when s.id = any(sids) then coalesce(sum((r.result->'totals'->>'declared_sales')::numeric), 0)::numeric(20,2)::text end,
                   'sales_gap', case when s.id = any(sids) then coalesce(sum((r.result->'totals'->>'sales_gap')::numeric), 0)::numeric(20,2)::text end,
                   'cash_variance', case when s.id = any(cids) then coalesce(sum((r.result->'totals'->>'cash_variance')::numeric), 0)::numeric(20,2)::text end,
                   'stock_gap', (select g from jsonb_array_elements(gaps->'by_station') g where g->>'station_id' = s.id::text),
                   'reports', count(r.id), 'last_submitted_at', max(r.submitted_at),
                   'open_shifts', (select count(*) from sh where sh.station_id = s.id and sh.status in ('open', 'closing', 'correction_requested')),
                   'awaiting_review', (select count(*) from sh where sh.station_id = s.id and sh.status in ('submitted', 'under_review')),
                   'open_cases', (select count(*) from cs where cs.station_id = s.id)) x
            from public.stations s left join runs r on r.station_id = s.id where s.id = any(ids) group by s.id, s.code, s.name) q),
      'daily', (select coalesce(jsonb_agg(x order by x->>'date'), '[]'::jsonb) from (
          select jsonb_build_object('date', business_date, 'saleable_litres', sum((result->'totals'->>'saleable_litres')::numeric) filter (where p_ok)::numeric(20,3)::text,
                   'expected_sales', case when cardinality(sids) > 0 then coalesce(sum((result->'totals'->>'expected_sales')::numeric) filter (where s_ok), 0)::numeric(20,2)::text end,
                   'reports', count(*)) x from runs group by business_date) q),
      'basis', 'Operational figures from submitted and approved shift reports. Litres dispensed and sales are flows for the period; fuel stock gaps are balances per tank and are not added across shifts. Nothing here is posted to the financial ledger; accounting recognition starts in Phase 3.'));
end $$;
-- Phase 2 test harness: fuel operations.
-- Run (database owner):  select app_tests.phase2_operations();
-- Builds isolated fixtures (two organizations, two legal entities in one of them, sibling stations, people with
-- owner, station manager, supervisor, cashier and auditor grants), runs every check as the real `authenticated`
-- role with that person's identity, then ALWAYS raises 'TEST_RESULTS {json}', so everything is rolled back.
-- Real and demonstration records are only read. A check passes only on the exact expected value or refusal message.

create or replace function app_tests.must(_txt text) returns uuid language plpgsql as $fn$
begin
  if _txt is null or _txt like 'ERR:%' or _txt = '<null>' then raise exception 'FIXTURE STEP FAILED: %', _txt; end if;
  return _txt::uuid;
end $fn$;

create or replace function app_tests.phase2_operations() returns void language plpgsql as $fn$
declare
  r jsonb := '[]'::jsonb;
  uA uuid := 'f2000000-0000-4000-8000-000000000001';    -- owner of organization A
  uMgr uuid := 'f2000000-0000-4000-8000-000000000002';  -- station manager, station S11 only
  uMgr2 uuid := 'f2000000-0000-4000-8000-000000000003'; -- station manager, sibling station S12 only
  uSup uuid := 'f2000000-0000-4000-8000-000000000004';  -- supervisor (regional manager), legal entity A1
  uCash uuid := 'f2000000-0000-4000-8000-000000000005'; -- cashier, station S11
  uAud uuid := 'f2000000-0000-4000-8000-000000000006';  -- internal auditor, organization A
  uB uuid := 'f2000000-0000-4000-8000-000000000007';    -- owner of organization B
  uAtt uuid := 'f2000000-0000-4000-8000-000000000009';  -- pump attendant, station S12
  uInv uuid := 'f2000000-0000-4000-8000-00000000000a';  -- inventory officer, station S12
  uView uuid := 'f2000000-0000-4000-8000-00000000000b'; -- viewer, organization A
  rAtt uuid; rInv uuid; rView uuid; T15 uuid; M5 uuid; h1 uuid; h2 uuid; h3 uuid; h4 uuid; mny uuid; exp uuid; rf uuid; csf uuid; csc uuid; dY date; dT date; gq text; bal_t1 text; ver_d1 text;
  uOut uuid := 'f2000000-0000-4000-8000-000000000008';  -- confirmed account, member of nothing
  demo uuid := 'd0000000-0000-4000-8000-000000000001';
  orgA uuid; orgB uuid; entA1 uuid; entA2 uuid; entB1 uuid; s11 uuid; s12 uuid; s21 uuid; sb1 uuid; pA uuid; pAgo uuid; pB uuid;
  rMgr uuid; rSup uuid; rCash uuid; rAud uuid; tok text; x text; y text; pass int; fail int;
  t0 timestamptz := now(); tz text := 'Africa/Dar_es_Salaam'; bd1 date; bdx date;
  T1 uuid; T12 uuid; T13 uuid; T14 uuid; TA uuid; TB uuid; T21 uuid; P1 uuid; Q1 uuid;
  N1 uuid; N2 uuid; N3 uuid; N4 uuid; M1 uuid; M2 uuid; M3 uuid; M9 uuid;
  ev uuid; adj uuid; sh1 uuid; sh2 uuid; shx uuid; run1 text; run2 text; d1 uuid; d2 uuid; d3 uuid; tr uuid; pr2 uuid; ch1 uuid; ch2 uuid; ch3 uuid; cs uuid;
  j0 int; n0 int;
  function_list text;
begin
  select id into rMgr from public.roles where key = 'station_manager' and organization_id is null;
  select id into rSup from public.roles where key = 'regional_manager' and organization_id is null;
  select id into rCash from public.roles where key = 'cashier' and organization_id is null;
  select id into rAud from public.roles where key = 'internal_auditor' and organization_id is null;
  select id into rAtt from public.roles where key = 'pump_attendant' and organization_id is null;
  select id into rInv from public.roles where key = 'inventory_officer' and organization_id is null;
  select id into rView from public.roles where key = 'viewer' and organization_id is null;
  bd1 := ((t0 - interval '21 hours') at time zone tz)::date;   -- S11's business day is made to start 21 hours ago (below), so the fixture does not depend on the time of day
  bdx := ((t0 - interval '10 hours') at time zone tz)::date;
  select count(*) into j0 from public.journal_entries;

  -- ================= fixtures: people, organizations, stations, grants =================
  set constraints public.profiles_id_fkey deferred;
  perform set_config('app.audit_source', 'test_fixture', true);
  insert into public.profiles (id, email, full_name, email_verified) values
    (uA, 'owner.a@p2.test', 'Owner A', true), (uMgr, 'mgr.s11@p2.test', 'Manager S11', true), (uMgr2, 'mgr.s12@p2.test', 'Manager S12', true),
    (uSup, 'sup.a1@p2.test', 'Supervisor A1', true), (uCash, 'cash.s11@p2.test', 'Cashier S11', true), (uAud, 'aud.a@p2.test', 'Auditor A', true),
    (uB, 'owner.b@p2.test', 'Owner B', true), (uOut, 'outsider@p2.test', 'Outsider', true),
    (uAtt, 'att.s12@p2.test', 'Attendant S12', true), (uInv, 'inv.s12@p2.test', 'Inventory S12', true), (uView, 'view.a@p2.test', 'Viewer A', true);
  orgA := app_tests.must(app_tests.run_as(uA, $q$select public.create_organization('P2 Fixture Org A', 'P2 A1 Ltd')::text$q$));
  orgB := app_tests.must(app_tests.run_as(uB, $q$select public.create_organization('P2 Fixture Org B', 'P2 B1 Ltd')::text$q$));
  select id into entA1 from public.legal_entities where organization_id = orgA;
  select id into entB1 from public.legal_entities where organization_id = orgB;
  perform app_tests.exec_as(uA, format($q$insert into public.legal_entities (organization_id, name) values (%L, 'P2 A2 Ltd')$q$, orgA));
  select id into entA2 from public.legal_entities where organization_id = orgA and name = 'P2 A2 Ltd';
  perform app_tests.exec_as(uA, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'S11', 'Fixture S11'), (%L, %L, 'S12', 'Fixture S12'), (%L, %L, 'S21', 'Fixture S21')$q$, orgA, entA1, orgA, entA1, orgA, entA2));
  perform app_tests.exec_as(uB, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'SB1', 'Fixture SB1')$q$, orgB, entB1));
  select id into s11 from public.stations where organization_id = orgA and code = 'S11';
  select id into s12 from public.stations where organization_id = orgA and code = 'S12';
  select id into s21 from public.stations where organization_id = orgA and code = 'S21';
  select id into sb1 from public.stations where organization_id = orgB and code = 'SB1';
  insert into public.station_settings (station_id, organization_id, legal_entity_id, business_day_start, is_24_hours) values (s11, orgA, entA1, ((t0 - interval '21 hours') at time zone tz)::time, true)
    on conflict (station_id) do update set business_day_start = excluded.business_day_start, is_24_hours = true;
  select id into pA from public.fuel_products where organization_id = orgA and code = 'PMS';
  select id into pAgo from public.fuel_products where organization_id = orgA and code = 'AGO';
  select id into pB from public.fuel_products where organization_id = orgB and code = 'PMS';
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, null, %L)', orgA, 'mgr.s11@p2.test', rMgr, s11)); perform app_tests.must(app_tests.run_as(uMgr, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, null, %L)', orgA, 'mgr.s12@p2.test', rMgr, s12)); perform app_tests.must(app_tests.run_as(uMgr2, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, %L)', orgA, 'sup.a1@p2.test', rSup, entA1)); perform app_tests.must(app_tests.run_as(uSup, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, null, %L)', orgA, 'cash.s11@p2.test', rCash, s11)); perform app_tests.must(app_tests.run_as(uCash, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L)', orgA, 'aud.a@p2.test', rAud)); perform app_tests.must(app_tests.run_as(uAud, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, null, %L)', orgA, 'att.s12@p2.test', rAtt, s12)); perform app_tests.must(app_tests.run_as(uAtt, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, null, %L)', orgA, 'inv.s12@p2.test', rInv, s12)); perform app_tests.must(app_tests.run_as(uInv, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L)', orgA, 'view.a@p2.test', rView)); perform app_tests.must(app_tests.run_as(uView, format('select public.accept_invitation(%L)::text', tok)));

  -- ================= station configuration =================
  r := app_tests.chk(r, 'config.tank.manager_cannot_configure', app_tests.run_as(uMgr, format($q$select public.save_tank(%L, null, %L, 'T1', 'Tank 1', 30000, 28000, 1000, 'volume_entry')::text$q$, s11, pA)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'config.tank.other_org_owner_refused', app_tests.run_as(uB, format($q$select public.save_tank(%L, null, %L, 'T1', 'Tank 1', 30000, 28000, 1000, 'volume_entry')::text$q$, s11, pA)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'config.tank.cross_tenant_product_refused', app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T1', 'Tank 1', 30000, 28000, 1000, 'volume_entry')::text$q$, s11, pB)), 'ERR: Product does not belong to this organization or is inactive');
  r := app_tests.chk(r, 'config.tank.safe_capacity_above_capacity_refused', app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T1', 'Tank 1', 30000, 31000, 1000)::text$q$, s11, pA)), 'ERR: Safe working capacity must be greater than zero and not above the tank capacity');
  T1 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T1', 'Tank 1', 30000, 28000, 1000, 'volume_entry')::text$q$, s11, pA)));
  r := app_tests.chk(r, 'config.tank.duplicate_code_refused', app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T1', 'Again', 30000, 28000, 1000)::text$q$, s11, pA)), 'ERR: A tank with this code already exists at this station');
  T12 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T12', 'Dip tank', 20000, 18000, 500, 'manual_dip')::text$q$, s12, pA)));
  T13 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T13', 'Spare', 10000, 9000, 0, 'volume_entry')::text$q$, s12, pA)));
  T14 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T14', 'Main', 10000, 9000, 0, 'volume_entry')::text$q$, s12, pA)));
  TA := app_tests.must(app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'TA', 'Diesel', 10000, 9000, 0, 'volume_entry')::text$q$, s12, pAgo)));
  T21 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T21', 'Other entity', 10000, 9000, 0, 'volume_entry')::text$q$, s21, pA)));
  TB := app_tests.must(app_tests.run_as(uB, format($q$select public.save_tank(%L, null, %L, 'TB', 'Org B', 10000, 9000, 0, 'volume_entry')::text$q$, sb1, pB)));
  P1 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_pump(%L, null, 'P1', 'Pump 1')::text$q$, s11)));
  Q1 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_pump(%L, null, 'Q1', 'Pump Q1')::text$q$, s12)));
  r := app_tests.chk(r, 'config.nozzle.pump_of_other_station_refused', app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'N1')::text$q$, s11, Q1, pA)), 'ERR: Pump does not belong to this station');
  N1 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'N1')::text$q$, s11, P1, pA)));
  N2 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'N2', null, 3, 100000)::text$q$, s11, P1, pA)));
  N3 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'N3')::text$q$, s11, P1, pA)));
  N4 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'N4')::text$q$, s11, P1, pA)));
  M1 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'M1')::text$q$, s12, Q1, pA)));
  M2 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'M2')::text$q$, s12, Q1, pA)));
  M3 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'M3')::text$q$, s12, Q1, pA)));
  M9 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'M9')::text$q$, s12, Q1, pA)));
  r := app_tests.chk(r, 'config.supply.tank_of_other_station_refused', app_tests.exec_as(uA, format($q$select public.set_nozzle_tanks(%L, %L::jsonb, %L)$q$, M9, jsonb_build_array(jsonb_build_object('tank_id', T1)), t0 - interval '40 hours')), 'ERR: Tank does not belong to this station');
  r := app_tests.chk(r, 'config.supply.product_mismatch_refused', app_tests.exec_as(uA, format($q$select public.set_nozzle_tanks(%L, %L::jsonb, %L)$q$, M9, jsonb_build_array(jsonb_build_object('tank_id', TA)), t0 - interval '40 hours')), 'ERR: Tank TA holds a different product from nozzle M9');
  r := app_tests.chk(r, 'config.supply.two_tanks_without_shares_refused', app_tests.exec_as(uA, format($q$select public.set_nozzle_tanks(%L, %L::jsonb, %L)$q$, M9, jsonb_build_array(jsonb_build_object('tank_id', T13), jsonb_build_object('tank_id', T14)), t0 - interval '40 hours')), 'ERR: Tank shares must total 100 percent; a nozzle supplied by several tanks needs an explicit share for each');
  r := app_tests.chk(r, 'config.supply.two_tanks_with_explicit_shares', app_tests.exec_as(uA, format($q$select public.set_nozzle_tanks(%L, %L::jsonb, %L)$q$, M9, jsonb_build_array(jsonb_build_object('tank_id', T13, 'allocation_pct', 60), jsonb_build_object('tank_id', T14, 'allocation_pct', 40)), t0 - interval '40 hours')), 'OK');
  perform app_tests.exec_as(uA, format($q$select public.set_nozzle_tanks(n, %L::jsonb, %L) from unnest(%L::uuid[]) n$q$, jsonb_build_array(jsonb_build_object('tank_id', T1)), t0 - interval '40 hours', array[N1, N2, N3]));
  perform app_tests.exec_as(uA, format($q$select public.set_nozzle_tanks(n, %L::jsonb, %L) from unnest(%L::uuid[]) n$q$, jsonb_build_array(jsonb_build_object('tank_id', T14)), t0 - interval '40 hours', array[M1, M2, M3]));
  r := app_tests.chk(r, 'config.supply.assignments_created', (select count(*)::text from public.nozzle_tank_assignments where station_id in (s11, s12) and effective_to is null), '8');

  -- prices
  r := app_tests.chk(r, 'price.manager_cannot_set', app_tests.run_as(uMgr, format($q$select public.set_fuel_price(%L, %L, 3000, %L, 'Opening price')::text$q$, s11, pA, t0 - interval '40 hours')), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'price.reason_required', app_tests.run_as(uA, format($q$select public.set_fuel_price(%L, %L, 3000, %L, ' ')::text$q$, s11, pA, t0 - interval '40 hours')), 'ERR: Give the reason for this price');
  perform app_tests.must(app_tests.run_as(uA, format($q$select public.set_fuel_price(%L, %L, 3000, %L, 'Opening price')::text$q$, s11, pA, t0 - interval '40 hours')));
  perform app_tests.must(app_tests.run_as(uA, format($q$select public.set_fuel_price(%L, %L, 2000.55, %L, 'Opening price')::text$q$, s12, pA, t0 - interval '40 hours')));
  r := app_tests.chk(r, 'price.compliance_unverified_without_schedule', (select compliance_status from public.fuel_prices where station_id = s11 and product_id = pA), 'unverified');
  r := app_tests.chk(r, 'price.overlap_or_backdate_refused', app_tests.run_as(uA, format($q$select public.set_fuel_price(%L, %L, 2900, %L, 'Backdated')::text$q$, s11, pA, t0 - interval '41 hours')), 'ERR: A price already applies from that time or later; prices cannot overlap or be backdated');
  perform app_tests.must(app_tests.run_as(uA, format($q$select public.save_regulatory_price(%L, %L, null, 2500, %L, null, 'Manually entered cap notice 1')::text$q$, orgA, pAgo, (t0 - interval '60 days')::date)));
  r := app_tests.chk(r, 'price.above_recorded_cap_refused', app_tests.run_as(uA, format($q$select public.set_fuel_price(%L, %L, 2600, %L, 'Diesel price')::text$q$, s12, pAgo, t0 - interval '40 hours')), 'ERR: Price is above the recorded regulatory cap of 2500.00');
  y := app_tests.run_as(uA, format($q$select public.set_fuel_price(%L, %L, 2500, %L, 'Diesel price')::text$q$, s12, pAgo, t0 - interval '40 hours'));
  r := app_tests.chk(r, 'price.within_recorded_cap', y || ' / ' || coalesce((select string_agg(price_per_litre::text || ':' || compliance_status, ',') from public.fuel_prices where station_id = s12 and product_id = pAgo), 'none'), '%-%-%-%-% / 2500.00:within_recorded_cap');

  -- meter opening readings: recorded by a manager, approved by someone else
  r := app_tests.chk(r, 'shift.open.refused_without_approved_meter_opening', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'pre', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 10000)), t0 - interval '20 hours')), 'ERR: Nozzle N1 has no approved opening meter reading');
  ev := app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_meter_event(%L, 'opening', %L, null, 1000.250, 'Reading at go-live', 'mo-n1')::text$q$, N1, t0 - interval '30 hours')));
  r := app_tests.chk(r, 'meter.event.retry_same_key_returns_same_event', app_tests.run_as(uMgr, format($q$select public.record_meter_event(%L, 'opening', %L, null, 1000.250, 'Reading at go-live', 'mo-n1')::text$q$, N1, t0 - interval '30 hours')), ev::text);
  r := app_tests.chk(r, 'meter.event.manager_cannot_approve', app_tests.exec_as(uMgr, format('select public.decide_meter_event(%L, true)', ev)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'meter.event.approved_by_supervisor', app_tests.exec_as(uSup, format('select public.decide_meter_event(%L, true)', ev)), 'OK');
  ev := app_tests.must(app_tests.run_as(uSup, format($q$select public.record_meter_event(%L, 'opening', %L, null, 5000, 'Reading at go-live', 'mo-n3')::text$q$, N3, t0 - interval '30 hours')));
  r := app_tests.chk(r, 'meter.event.self_approval_refused', app_tests.exec_as(uSup, format('select public.decide_meter_event(%L, true)', ev)), 'ERR: You cannot approve a meter event you recorded');
  perform app_tests.exec_as(uA, format('select public.decide_meter_event(%L, true)', ev));
  perform app_tests.exec_as(uSup, format('select public.decide_meter_event(%L, true)', app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_meter_event(%L, 'opening', %L, null, 99990, 'Reading at go-live', 'mo-n2')::text$q$, N2, t0 - interval '30 hours')))));
  perform app_tests.exec_as(uSup, format('select public.decide_meter_event(%L, true)', app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_meter_event(%L, 'opening', %L, null, 0, 'Reading at go-live', 'mo-m1')::text$q$, M1, t0 - interval '30 hours')))));
  perform app_tests.exec_as(uSup, format('select public.decide_meter_event(%L, true)', app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_meter_event(%L, 'opening', %L, null, 500, 'Reading at go-live', 'mo-m2')::text$q$, M2, t0 - interval '30 hours')))));
  perform app_tests.exec_as(uSup, format('select public.decide_meter_event(%L, true)', app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_meter_event(%L, 'opening', %L, null, 800, 'Reading at go-live', 'mo-m3')::text$q$, M3, t0 - interval '30 hours')))));
  r := app_tests.chk(r, 'meter.rollover_not_configured_refused', app_tests.run_as(uMgr, format($q$select public.record_meter_event(%L, 'rollover', %L, 999999, 0, 'Meter rolled over', 'ro-n1')::text$q$, N1, t0 - interval '17 hours')), 'ERR: Rollover is not configured for this nozzle');

  -- opening stock: requested by a manager, approved by someone else
  adj := app_tests.must(app_tests.run_as(uMgr, format($q$select public.request_stock_adjustment(%L, 'opening_balance', 10000, 'Opening stock count', %L, 'ob-t1')::text$q$, T1, t0 - interval '30 hours')));
  r := app_tests.chk(r, 'stock.opening.no_movement_before_approval', (select count(*)::text from public.stock_movements where tank_id = T1), '0');
  r := app_tests.chk(r, 'stock.opening.manager_cannot_approve', app_tests.exec_as(uMgr, format('select public.decide_stock_adjustment(%L, true)', adj)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'stock.opening.approved_by_supervisor', app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', adj)), 'OK');
  r := app_tests.chk(r, 'stock.opening.second_opening_refused', app_tests.run_as(uMgr, format($q$select public.request_stock_adjustment(%L, 'opening_balance', 500, 'Again', %L, 'ob-t1b')::text$q$, T1, t0 - interval '30 hours')), 'ERR: This tank already has an opening balance or recorded movements; use an adjustment instead');
  r := app_tests.chk(r, 'stock.opening.book_balance', (select quantity::text from public.tank_book_balances where tank_id = T1), '10000.000');
  perform app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', app_tests.must(app_tests.run_as(uMgr2, format($q$select public.request_stock_adjustment(%L, 'opening_balance', 5000, 'Opening stock count', %L, 'ob-t14')::text$q$, T14, t0 - interval '30 hours')))));
  adj := app_tests.must(app_tests.run_as(uSup, format($q$select public.request_stock_adjustment(%L, 'approved_gain', 1, 'Self test', %L, 'self-1')::text$q$, T14, t0 - interval '29 hours')));
  r := app_tests.chk(r, 'stock.adjustment.self_approval_refused', app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', adj)), 'ERR: You cannot approve an adjustment you requested');
  r := app_tests.chk(r, 'stock.adjustment.rejection_needs_reason', app_tests.exec_as(uA, format('select public.decide_stock_adjustment(%L, false)', adj)), 'ERR: Give a reason for rejecting');
  perform app_tests.exec_as(uA, format($q$select public.decide_stock_adjustment(%L, false, 'Not needed')$q$, adj));
  r := app_tests.chk(r, 'stock.adjustment.rejected_writes_no_movement', (select quantity::text from public.tank_book_balances where tank_id = T14), '5000.000');

  -- negative book stock: blocked by default, or an explicit reviewed exception
  adj := app_tests.must(app_tests.run_as(uMgr2, format($q$select public.request_stock_adjustment(%L, 'correction', -50, 'Test of negative stock', %L, 'neg-1')::text$q$, T13, t0 - interval '29 hours')));
  r := app_tests.chk(r, 'stock.negative.blocked_by_default', app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', adj)), 'ERR: This movement would make the book stock of tank T13 negative (-50.000 L)');
  r := app_tests.chk(r, 'stock.negative.no_partial_record_after_refusal', (select status from public.stock_adjustments where id = adj) || '/' || (select count(*)::text from public.stock_movements where tank_id = T13), 'pending/0');
  perform app_tests.exec_as(uA, format($q$select public.save_station_settings(%L, '{"negative_stock_policy":"exception"}'::jsonb)$q$, s12));
  y := app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', adj));
  r := app_tests.chk(r, 'stock.negative.exception_policy_records_and_opens_case', y || '/' || (select quantity::text from public.tank_book_balances where tank_id = T13) || '/' || (select count(*)::text from public.discrepancy_cases where station_id = s12 and case_type = 'negative_book_stock'), 'OK/-50.000/1');
  perform app_tests.exec_as(uA, format($q$select public.save_station_settings(%L, '{"negative_stock_policy":"block"}'::jsonb)$q$, s12));

  -- ================= calibration charts =================
  ch1 := app_tests.must(app_tests.run_as(uMgr2, format($q$select public.save_calibration_chart(%L, '[{"height_mm":100,"volume_litres":1000},{"height_mm":200,"volume_litres":2500}]'::jsonb, 'Certificate 1')::text$q$, T12)));
  r := app_tests.chk(r, 'calibration.no_conversion_before_approval', app_tests.run_as(uA, format('select public.tank_dip_volume(%L, 150)', T12)), 'ERR: This tank has no approved calibration chart');
  r := app_tests.chk(r, 'calibration.manager_cannot_approve', app_tests.exec_as(uMgr2, format('select public.decide_calibration_chart(%L, true)', ch1)), 'ERR: You do not have access to this station');
  ch2 := app_tests.must(app_tests.run_as(uSup, format($q$select public.save_calibration_chart(%L, '[{"height_mm":0,"volume_litres":0},{"height_mm":200,"volume_litres":2500}]'::jsonb, 'Certificate 2')::text$q$, T12)));
  r := app_tests.chk(r, 'calibration.self_approval_refused', app_tests.exec_as(uSup, format('select public.decide_calibration_chart(%L, true)', ch2)), 'ERR: You cannot approve a chart you entered');
  r := app_tests.chk(r, 'calibration.approved_by_other_person', app_tests.exec_as(uSup, format('select public.decide_calibration_chart(%L, true)', ch1)), 'OK');
  r := app_tests.chk(r, 'calibration.interpolation_150mm', app_tests.run_as(uA, format('select public.tank_dip_volume(%L, 150)', T12)), '1750.000');
  r := app_tests.chk(r, 'calibration.exact_point_100mm', app_tests.run_as(uA, format('select public.tank_dip_volume(%L, 100)', T12)), '1000.000');
  r := app_tests.chk(r, 'calibration.exact_point_200mm', app_tests.run_as(uA, format('select public.tank_dip_volume(%L, 200)', T12)), '2500.000');
  r := app_tests.chk(r, 'calibration.fraction_133_33mm', app_tests.run_as(uA, format('select public.tank_dip_volume(%L, 133.33)', T12)), '1499.950');
  r := app_tests.chk(r, 'calibration.extrapolation_below_refused', app_tests.run_as(uA, format('select public.tank_dip_volume(%L, 50)', T12)), 'ERR: Dip height is outside the calibration chart; extrapolation is not allowed');
  r := app_tests.chk(r, 'calibration.extrapolation_above_refused', app_tests.run_as(uA, format('select public.tank_dip_volume(%L, 250)', T12)), 'ERR: Dip height is outside the calibration chart; extrapolation is not allowed');
  r := app_tests.chk(r, 'calibration.invalid.volume_not_increasing', app_tests.run_as(uMgr2, format($q$select public.save_calibration_chart(%L, '[{"height_mm":100,"volume_litres":1000},{"height_mm":200,"volume_litres":900}]'::jsonb, 'Bad')::text$q$, T12)), 'ERR: Volume must increase with height');
  r := app_tests.chk(r, 'calibration.invalid.single_point', app_tests.run_as(uMgr2, format($q$select public.save_calibration_chart(%L, '[{"height_mm":100,"volume_litres":1000}]'::jsonb, 'Bad')::text$q$, T12)), 'ERR: A calibration chart needs at least two points');
  r := app_tests.chk(r, 'calibration.invalid.duplicate_height', app_tests.run_as(uMgr2, format($q$select public.save_calibration_chart(%L, '[{"height_mm":100,"volume_litres":1000},{"height_mm":100,"volume_litres":1100}]'::jsonb, 'Bad')::text$q$, T12)), 'ERR: Each height may appear only once');
  r := app_tests.chk(r, 'calibration.invalid.above_capacity', app_tests.run_as(uMgr2, format($q$select public.save_calibration_chart(%L, '[{"height_mm":100,"volume_litres":1000},{"height_mm":900,"volume_litres":25000}]'::jsonb, 'Bad')::text$q$, T12)), 'ERR: Chart volume is above the tank capacity');
  r := app_tests.chk(r, 'calibration.invalid.missing_source', app_tests.run_as(uMgr2, format($q$select public.save_calibration_chart(%L, '[{"height_mm":100,"volume_litres":1000},{"height_mm":200,"volume_litres":2500}]'::jsonb, '')::text$q$, T12)), 'ERR: Enter the source of this chart (certificate or document reference)');
  ch3 := app_tests.must(app_tests.run_as(uMgr2, format($q$select public.save_calibration_chart(%L, '[{"height_mm":0,"volume_litres":0},{"height_mm":100,"volume_litres":1000},{"height_mm":200,"volume_litres":2500},{"height_mm":300,"volume_litres":4000}]'::jsonb, 'Certificate 3')::text$q$, T12)));
  perform app_tests.exec_as(uSup, format('select public.decide_calibration_chart(%L, true)', ch3));
  r := app_tests.chk(r, 'calibration.new_version_supersedes_and_keeps_history', (select string_agg(version || ':' || status, ',' order by version) from public.tank_calibration_charts where tank_id = T12), '1:superseded,2:draft,3:approved');
  r := app_tests.chk(r, 'calibration.new_version_used', app_tests.run_as(uA, format('select public.tank_dip_volume(%L, 250)', T12)), '3250.000');
  r := app_tests.chk(r, 'calibration.points_cannot_be_edited', app_tests.run_owner(format('update public.tank_calibration_points set volume_litres = 1 where chart_id = %L returning 1', ch1)), 'ERR: tank_calibration_points is append-only');
  ev := app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_spot_tank_reading(%L, '{"dip_mm":150}'::jsonb)::text$q$, T12)));
  r := app_tests.chk(r, 'tank.reading.dip_converted_through_chart', (select volume_litres::text || '/' || method from public.tank_readings where id = ev), '1750.000/dip');
  r := app_tests.chk(r, 'tank.reading.direct_volume_refused_on_dip_tank', app_tests.run_as(uMgr2, format($q$select public.record_spot_tank_reading(%L, '{"volume_litres":1750}'::jsonb)::text$q$, T12)), 'ERR: Tank T12 is measured by dip; enter the dip height');
  r := app_tests.chk(r, 'tank.reading.above_capacity_refused', app_tests.run_as(uMgr, format($q$select public.record_spot_tank_reading(%L, '{"volume_litres":31000}'::jsonb)::text$q$, T1)), 'ERR: Reading for tank T1 is above the tank capacity');

  -- ================= shift 1 (station S11): meters, rollover, non-sale, delivery, transfer, cash =================
  r := app_tests.chk(r, 'shift.open.sibling_manager_refused', app_tests.run_as(uMgr2, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'x1', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 10000)), t0 - interval '20 hours')), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'shift.open.cashier_refused', app_tests.run_as(uCash, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'x2', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 10000)), t0 - interval '20 hours')), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'shift.open.float_difference_needs_explanation', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 100000, null, '[{"person_name":"Asha"}]'::jsonb, null, 'x3', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 10000)), t0 - interval '20 hours')), 'ERR: Explain why the opening float differs from the standard float of 0%');
  r := app_tests.chk(r, 'shift.open.staff_required', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 0, null, '[]'::jsonb, null, 'x4', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 10000)), t0 - interval '20 hours')), 'ERR: Confirm at least one person on duty');
  r := app_tests.chk(r, 'shift.open.tank_reading_required', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, '[]'::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'x5', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), t0 - interval '20 hours')), 'ERR: Enter the opening reading for tank T1');
  r := app_tests.chk(r, 'shift.open.nozzle_without_tank_refused', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, '[]'::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'x6', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N4)), t0 - interval '20 hours')), 'ERR: Nozzle N4 is not connected to a tank');
  r := app_tests.chk(r, 'shift.open.nozzle_of_other_station_refused', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, '[]'::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'x7', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', M1)), t0 - interval '20 hours')), 'ERR: Nozzle does not belong to this station');
  r := app_tests.chk(r, 'shift.open.business_date_two_days_back_refused', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'x8', %L)::text$q$,
    s11, bd1 - 2, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 10000)), t0 - interval '20 hours')), 'ERR: The business date for this opening time is %; a shift cannot be assigned to another day');
  r := app_tests.chk(r, 'shift.open.business_date_in_future_refused', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'x9', %L)::text$q$,
    s11, bd1 + 1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 10000)), t0 - interval '20 hours')), 'ERR: The business date for this opening time is %; a shift cannot be assigned to another day');
  r := app_tests.chk(r, 'shift.open.opening_time_older_than_a_day_refused', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'x10', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 10000)), t0 - interval '30 hours')), 'ERR: The opening time must be within the last 24 hours');
  r := app_tests.chk(r, 'shift.open.changed_opening_reading_refused', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'x11', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1, 'reading', 1000)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 10000)), t0 - interval '20 hours')), 'ERR: Opening reading for nozzle N1 must be the carried-forward reading 1000.250; record a meter event and have it approved to change it');
  r := app_tests.chk(r, 'shift.open.no_orphan_rows_after_refusals', (select count(*)::text from public.shifts where station_id = s11) || '/' || (select count(*)::text from public.pump_readings where station_id = s11), '0/0');
  x := format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 100000, 'Float agreed for the fixture', '[{"person_name":"Asha","duty":"supervisor"},{"person_name":"Juma"}]'::jsonb, null, 'sh1', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1), jsonb_build_object('nozzle_id', N2), jsonb_build_object('nozzle_id', N3)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 10000)), t0 - interval '20 hours');
  sh1 := app_tests.must(app_tests.run_as(uMgr, x));
  r := app_tests.chk(r, 'shift.open.retry_same_key_returns_same_shift', app_tests.run_as(uMgr, x), sh1::text);
  r := app_tests.chk(r, 'shift.open.retry_creates_no_duplicates', (select count(*)::text from public.shifts where station_id = s11) || '/' || (select count(*)::text from public.pump_readings where shift_id = sh1) || '/' || (select count(*)::text from public.shift_assignments where shift_id = sh1), '1/3/2');
  r := app_tests.chk(r, 'shift.open.readings_carried_forward', (select string_agg(n.code || '=' || p.reading, ',' order by n.code) from public.pump_readings p join public.nozzles n on n.id = p.nozzle_id where p.shift_id = sh1 and p.kind = 'opening'), 'N1=1000.250,N2=99990.000,N3=5000.000');
  r := app_tests.chk(r, 'shift.open.duplicate_name_and_date_refused', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'day', null, %L::jsonb, '[]'::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'dup', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N4)), t0 - interval '19 hours')), 'ERR: A shift with this name already exists for this business date');
  r := app_tests.chk(r, 'shift.open.nozzle_in_two_open_shifts_refused', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Overlap', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'ovl', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 10000)), t0 - interval '19 hours')), 'ERR: Nozzle N1 is already in an open shift');
  r := app_tests.chk(r, 'shift.preview.missing_closing_meter_reading', app_tests.run_as(uMgr, format($q$select public.shift_preview(%L)->>'problem'$q$, sh1)), 'Closing meter reading is missing for nozzle N1');
  r := app_tests.chk(r, 'meter.reading.opening_cannot_be_entered', app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'opening', 1, %L)::text$q$, sh1, N1, t0 - interval '19 hours')), 'ERR: Opening readings are carried forward and cannot be entered');
  r := app_tests.chk(r, 'meter.reading.negative_refused', app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', -1, %L)::text$q$, sh1, N1, t0 - interval '12 hours')), 'ERR: Enter the meter reading');
  r := app_tests.chk(r, 'meter.reading.more_decimals_than_meter_refused', app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 1500.7505, %L)::text$q$, sh1, N1, t0 - interval '12 hours')), 'ERR: The reading has more decimals than the meter of nozzle N1 shows');
  r := app_tests.chk(r, 'meter.reading.before_shift_refused', app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 1500.750, %L)::text$q$, sh1, N1, t0 - interval '21 hours')), 'ERR: The reading time must be during the shift');
  r := app_tests.chk(r, 'meter.reading.nozzle_not_in_shift_refused', app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 10, %L)::text$q$, sh1, N4, t0 - interval '12 hours')), 'ERR: This nozzle is not part of the shift');
  r := app_tests.chk(r, 'meter.reading.cashier_refused', app_tests.run_as(uCash, format($q$select public.record_pump_reading(%L, %L, 'closing', 1500.750, %L)::text$q$, sh1, N1, t0 - interval '12 hours')), 'ERR: You do not have access to this station');
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 1500.750, %L)::text$q$, sh1, N1, t0 - interval '12 hours')));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 20, %L)::text$q$, sh1, N2, t0 - interval '12 hours')));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 5669.5, %L)::text$q$, sh1, N3, t0 - interval '12 hours')));
  r := app_tests.chk(r, 'shift.state.open_becomes_closing_on_first_closing_reading', (select status from public.shifts where id = sh1), 'closing');
  r := app_tests.chk(r, 'meter.decrease_without_event_is_never_treated_as_rollover', app_tests.run_as(uMgr, format($q$select public.shift_preview(%L)->>'problem'$q$, sh1)), 'The reading of nozzle N2 went down from 99990.000 to 20.000; a rollover, reset or replacement must be recorded and approved first');
  ev := app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_meter_event(%L, 'rollover', %L, 99999.999, 0, 'Meter passed its last digit', 'ro-n2')::text$q$, N2, t0 - interval '17 hours')));
  r := app_tests.chk(r, 'meter.rollover_pending_event_not_used', app_tests.run_as(uMgr, format($q$select public.shift_preview(%L)->>'problem'$q$, sh1)), 'The reading of nozzle N2 went down from 99990.000 to 20.000; a rollover, reset or replacement must be recorded and approved first');
  perform app_tests.exec_as(uSup, format('select public.decide_meter_event(%L, true)', ev));
  r := app_tests.chk(r, 'shift.preview.missing_tank_reading', app_tests.run_as(uMgr, format($q$select public.shift_preview(%L)->>'problem'$q$, sh1)), 'Closing physical reading is missing for tank T1');

  -- non-sale dispensing
  r := app_tests.chk(r, 'nonsale.return_to_other_product_tank_refused', app_tests.run_as(uMgr, format($q$select public.record_non_sale(%L, %L, 'test_returned', 10, 'Calibration test', 'Supervisor Asha', %L, %L, 'ns-x')::text$q$, sh1, N3, T12, t0 - interval '15 hours')), 'ERR: Fuel can only be returned to a tank of the same product at this station');
  r := app_tests.chk(r, 'nonsale.authorizer_required', app_tests.run_as(uMgr, format($q$select public.record_non_sale(%L, %L, 'internal_use', 5, 'Generator', '', null, %L, 'ns-y')::text$q$, sh1, N3, t0 - interval '15 hours')), 'ERR: Name the person who authorized this');
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_non_sale(%L, %L, 'test_returned', 10, 'Calibration test', 'Supervisor Asha', %L, %L, 'ns-1')::text$q$, sh1, N3, T1, t0 - interval '15 hours')));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_non_sale(%L, %L, 'internal_use', 5, 'Generator', 'Supervisor Asha', null, %L, 'ns-2')::text$q$, sh1, N3, t0 - interval '15 hours')));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_non_sale(%L, %L, 'internal_use', 5, 'Generator', 'Supervisor Asha', null, %L, 'ns-2')::text$q$, sh1, N3, t0 - interval '15 hours')));
  r := app_tests.chk(r, 'nonsale.retry_creates_no_duplicate', (select count(*)::text from public.non_sale_dispensing where shift_id = sh1), '2');
  x := app_tests.run_as(uMgr, format($q$select public.record_non_sale(%L, %L, 'internal_use', 31, 'Too much', 'Supervisor Asha', null, %L, 'ns-3')::text$q$, sh1, N2, t0 - interval '15 hours'));

  -- delivery during the shift
  r := app_tests.chk(r, 'delivery.cashier_refused', app_tests.run_as(uCash, format($q$select public.record_delivery(%L, '{}'::jsonb, 'd-x')::text$q$, T1)), 'ERR: You do not have access to this station');
  y := jsonb_build_object('delivery_note_number', 'DN-1001', 'supplier_name', 'Fixture Supplier', 'declared_litres', 5050, 'started_at', t0 - interval '16 hours', 'finished_at', t0 - interval '15 hours 30 minutes',
        'before', jsonb_build_object('volume_litres', 8000, 'taken_at', t0 - interval '16 hours 5 minutes'), 'after', jsonb_build_object('volume_litres', 12700, 'taken_at', t0 - interval '15 hours 20 minutes'),
        'dispensed_during_litres', 300)::text;
  d1 := app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_delivery(%L, %L::jsonb, 'del-1')::text$q$, T1, y)));
  r := app_tests.chk(r, 'delivery.measured_5000_from_8000_to_12700_plus_300_dispensed', (select measured_litres::text || '/' || variance_litres::text || '/' || measurement_status from public.fuel_deliveries where id = d1), '5000.000/-50.000/measured');
  r := app_tests.chk(r, 'delivery.physical_reading_not_changed_to_match_declaration', (select after_volume::text || '/' || declared_litres::text from public.fuel_deliveries where id = d1), '12700.000/5050.000');
  r := app_tests.chk(r, 'delivery.retry_same_key_returns_same_delivery', app_tests.run_as(uMgr, format($q$select public.record_delivery(%L, %L::jsonb, 'del-1')::text$q$, T1, y)), d1::text);
  r := app_tests.chk(r, 'delivery.duplicate_note_number_refused', app_tests.run_as(uMgr, format($q$select public.record_delivery(%L, %L::jsonb, 'del-1b')::text$q$, T1, y)), 'ERR: A delivery with this delivery note number is already recorded');
  r := app_tests.chk(r, 'delivery.one_movement_and_one_variance_case', (select count(*)::text from public.stock_movements where source_type = 'delivery' and source_id = d1) || '/' || (select count(*)::text || ':' || max(litres)::text from public.discrepancy_cases where source_type = 'delivery' and source_id = d1 and case_type = 'delivery_variance'), '1/1:-50.000');
  r := app_tests.chk(r, 'delivery.manager_cannot_approve_own', app_tests.exec_as(uMgr, format('select public.decide_delivery(%L, true)', d1)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'delivery.approved_by_supervisor', app_tests.exec_as(uSup, format('select public.decide_delivery(%L, true)', d1)), 'OK');
  y := jsonb_build_object('delivery_note_number', 'DN-1002', 'supplier_name', 'Fixture Supplier', 'declared_litres', 100, 'before', jsonb_build_object('volume_litres', 12700), 'after', jsonb_build_object('volume_litres', 12800))::text;
  d2 := app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_delivery(%L, %L::jsonb, 'del-2')::text$q$, T1, y)));
  r := app_tests.chk(r, 'delivery.missing_times_marked_unverified', (select measurement_status || '/' || unverified_reason from public.fuel_deliveries where id = d2) || '/' || (select count(*)::text from public.discrepancy_cases where source_id = d2 and case_type = 'delivery_unverified'), 'unverified/Measurement times are missing/1');
  r := app_tests.chk(r, 'delivery.unverified_needs_reason_to_decide', app_tests.exec_as(uSup, format('select public.decide_delivery(%L, true)', d2)), 'ERR: Give a reason for this decision');
  y := app_tests.exec_as(uSup, format($q$select public.decide_delivery(%L, false, 'Measurement cannot be relied on')$q$, d2));
  r := app_tests.chk(r, 'delivery.rejection_is_a_signed_reversal', y || '/' || (select string_agg(movement_type || ':' || quantity, ',' order by created_at, movement_type) from public.stock_movements m where (m.source_type = 'delivery' and m.source_id = d2) or m.reverses_movement_id in (select id from public.stock_movements where source_id = d2)), 'OK/delivery:100.000,reversal:-100.000');
  y := jsonb_build_object('delivery_note_number', 'DN-1003', 'supplier_name', 'Fixture Supplier', 'declared_litres', 500, 'started_at', t0 - interval '3 hours', 'finished_at', t0 - interval '2 hours 30 minutes',
        'before', jsonb_build_object('volume_litres', 28500, 'taken_at', t0 - interval '3 hours 5 minutes'), 'after', jsonb_build_object('volume_litres', 29000, 'taken_at', t0 - interval '2 hours 20 minutes'))::text;
  d3 := app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_delivery(%L, %L::jsonb, 'del-3')::text$q$, T1, y)));
  r := app_tests.chk(r, 'delivery.above_safe_capacity_recorded_as_critical_exception', (select safety_exception::text from public.fuel_deliveries where id = d3) || '/' || (select severity from public.discrepancy_cases where source_id = d3 and case_type = 'tank_over_safe_capacity'), 'true/critical');
  r := app_tests.chk(r, 'delivery.unsafe_delivery_cannot_be_approved', app_tests.exec_as(uSup, format('select public.decide_delivery(%L, true)', d3)), 'ERR: This delivery took the tank above its safe working capacity; it stays recorded as an exception and cannot be approved');
  perform app_tests.exec_as(uSup, format($q$select public.decide_delivery(%L, false, 'Fixture clean-up')$q$, d3));
  r := app_tests.chk(r, 'delivery.zero_measured_refused', app_tests.run_as(uMgr, format($q$select public.record_delivery(%L, %L::jsonb, 'del-4')::text$q$, T1, jsonb_build_object('delivery_note_number', 'DN-1004', 'supplier_name', 'S', 'declared_litres', 100, 'before', jsonb_build_object('volume_litres', 9000), 'after', jsonb_build_object('volume_litres', 9000))::text)), 'ERR: The measured receipt is not greater than zero; check the readings');
  r := app_tests.chk(r, 'delivery.no_partial_record_after_refusal', (select count(*)::text from public.fuel_deliveries where delivery_note_number = 'DN-1004') || '/' || (select count(*)::text from public.tank_readings where tank_id = T1 and volume_litres = 9000), '0/0');

  -- transfer out of T1 (S11) to T12 (sibling station S12, same legal entity)
  r := app_tests.chk(r, 'transfer.to_other_organization_refused', app_tests.run_as(uMgr, format($q$select public.dispatch_transfer(%L, %L, 200, %L, 'TR-X', 'tr-x')::text$q$, T1, TB, t0 - interval '14 hours')), 'ERR: Receiving tank not found in this organization');
  r := app_tests.chk(r, 'transfer.to_other_legal_entity_refused', app_tests.run_as(uMgr, format($q$select public.dispatch_transfer(%L, %L, 200, %L, 'TR-X', 'tr-y')::text$q$, T1, T21, t0 - interval '14 hours')), 'ERR: Transfers between legal entities are not available yet');
  r := app_tests.chk(r, 'transfer.to_other_product_refused', app_tests.run_as(uMgr, format($q$select public.dispatch_transfer(%L, %L, 200, %L, 'TR-X', 'tr-z')::text$q$, T1, TA, t0 - interval '14 hours')), 'ERR: Both tanks must hold the same product');
  tr := app_tests.must(app_tests.run_as(uMgr, format($q$select public.dispatch_transfer(%L, %L, 200, %L, 'TR-1', 'tr-1')::text$q$, T1, T12, t0 - interval '14 hours')));
  r := app_tests.chk(r, 'transfer.retry_same_key_no_duplicate_movement', app_tests.run_as(uMgr, format($q$select public.dispatch_transfer(%L, %L, 200, %L, 'TR-1', 'tr-1')::text$q$, T1, T12, t0 - interval '14 hours')) || '/' || (select count(*)::text from public.stock_movements where source_type = 'transfer' and source_id = tr), tr::text || '/1');
  r := app_tests.chk(r, 'transfer.receipt_by_sending_station_manager_refused', app_tests.run_as(uMgr, format($q$select public.receive_transfer(%L, 120, %L, false, 'rc-0')$q$, tr, t0 - interval '13 hours')), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'transfer.partial_receipt_stays_in_transit', app_tests.run_as(uMgr2, format($q$select public.receive_transfer(%L, 120, %L, false, 'rc-1')$q$, tr, t0 - interval '13 hours')), 'in_transit');
  r := app_tests.chk(r, 'transfer.receipt_retry_no_duplicate', app_tests.run_as(uMgr2, format($q$select public.receive_transfer(%L, 120, %L, false, 'rc-1')$q$, tr, t0 - interval '13 hours')) || '/' || (select count(*)::text from public.stock_transfer_receipts where transfer_id = tr) || '/' || (select quantity::text from public.tank_book_balances where tank_id = T12), 'in_transit/1/120.000');
  r := app_tests.chk(r, 'transfer.in_transit_quantity_reported', app_tests.run_as(uA, format($q$select public.fuel_overview(%L)->'in_transit'->0->>'litres'$q$, orgA)), '80.000');
  r := app_tests.chk(r, 'transfer.receipt_above_in_transit_refused', app_tests.run_as(uMgr2, format($q$select public.receive_transfer(%L, 90, %L, false, 'rc-2')$q$, tr, t0 - interval '13 hours')), 'ERR: Received quantity is greater than the quantity still in transit');
  r := app_tests.chk(r, 'transfer.final_short_receipt_is_a_mismatch', app_tests.run_as(uMgr2, format($q$select public.receive_transfer(%L, 70, %L, true, 'rc-3')$q$, tr, t0 - interval '13 hours')), 'received_with_mismatch');
  r := app_tests.chk(r, 'transfer.mismatch_case_and_balances', (select litres::text from public.discrepancy_cases where source_id = tr and case_type = 'transfer_mismatch') || '/' || (select quantity::text from public.tank_book_balances where tank_id = T12) || '/' || (select count(*)::text from public.pending_posting_events where source_id = tr), '-10.000/190.000/1');
  r := app_tests.chk(r, 'transfer.closed_transfer_refuses_more_receipts', app_tests.run_as(uMgr2, format($q$select public.receive_transfer(%L, 1, %L, false, 'rc-4')$q$, tr, t0 - interval '13 hours')), 'ERR: This transfer is already closed');

  -- closing of shift 1
  r := app_tests.chk(r, 'shift.tank_closing_reading', app_tests.run_as(uMgr, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, sh1, T1, jsonb_build_object('volume_litres', 13590, 'taken_at', t0 - interval '12 hours')::text)), '13590.000');
  r := app_tests.chk(r, 'nonsale.greater_than_gross_refused', app_tests.run_as(uMgr, format($q$select public.shift_preview(%L)->>'problem'$q$, sh1)), 'Non-sale dispensing (31.000 L) is greater than the litres dispensed (30.000 L) on nozzle N2');
  r := app_tests.chk(r, 'nonsale.void_needs_reason', app_tests.exec_as(uMgr, format($q$select public.void_shift_record('non_sale', %L, '')$q$, x)), 'ERR: Give the reason for removing this entry');
  perform app_tests.exec_as(uMgr, format($q$select public.void_shift_record('non_sale', %L, 'Entered on the wrong nozzle')$q$, x));
  r := app_tests.chk(r, 'shift.preview.missing_cash_count', app_tests.run_as(uMgr, format($q$select public.shift_preview(%L)->>'problem'$q$, sh1)), 'Enter the closing cash count');
  r := app_tests.chk(r, 'money.credit_sale_needs_customer', app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_credit', 555000, '{}'::jsonb, 'm-x')::text$q$, sh1)), 'ERR: Name the customer');
  r := app_tests.chk(r, 'money.expense_needs_description_and_approver', app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'cash_expense', 40000, '{"note":"Cleaning"}'::jsonb, 'm-y')::text$q$, sh1)), 'ERR: Describe this entry and name the person who approved it');
  r := app_tests.chk(r, 'money.deposit_needs_reference', app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'cash_deposit', 1800000, '{}'::jsonb, 'm-z')::text$q$, sh1)), 'ERR: Enter the deposit slip or transfer reference');
  r := app_tests.chk(r, 'money.three_decimals_refused', app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_cash', 10.005, '{}'::jsonb, 'm-w')::text$q$, sh1)), 'ERR: Enter an amount greater than zero with at most two decimals');
  r := app_tests.chk(r, 'money.zero_refused', app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_cash', 0, '{}'::jsonb, 'm-v')::text$q$, sh1)), 'ERR: Enter an amount greater than zero with at most two decimals');
  r := app_tests.chk(r, 'money.cashier_can_record_cash_sales', (app_tests.run_as(uCash, format($q$select public.record_shift_money(%L, 'sale_cash', 2000000, '{}'::jsonb, 'm-1')::text$q$, sh1)) like '%-%-%-%-%')::text, 'true');
  perform app_tests.run_as(uCash, format($q$select public.record_shift_money(%L, 'sale_cash', 2000000, '{}'::jsonb, 'm-1')::text$q$, sh1));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_mobile_money', 1000000, '{"reference":"MM batch 1"}'::jsonb, 'm-2')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_credit', 555000, '{"counterparty":"Fixture Transport Ltd"}'::jsonb, 'm-3')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'debtor_collection_cash', 150000, '{"counterparty":"Fixture Transport Ltd"}'::jsonb, 'm-4')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'prepayment_cash', 50000, '{"counterparty":"Fixture Farm"}'::jsonb, 'm-5')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'cash_transfer_in', 20000, '{"reference":"HO-1"}'::jsonb, 'm-6')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'cash_expense', 40000, '{"note":"Cleaning","authorized_by_name":"Asha"}'::jsonb, 'm-7')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'cash_deposit', 1800000, '{"reference":"Slip 77"}'::jsonb, 'm-8')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'cash_transfer_out', 30000, '{"reference":"HO-2"}'::jsonb, 'm-9')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'cash_refund', 10000, '{"note":"Wrong product","authorized_by_name":"Asha"}'::jsonb, 'm-10')::text$q$, sh1)));
  r := app_tests.chk(r, 'money.retry_creates_no_duplicate', (select count(*)::text from public.shift_money_records where shift_id = sh1), '10');
  r := app_tests.chk(r, 'money.electronic_and_deposits_await_verification', (select string_agg(distinct verification, ',' order by verification) from public.shift_money_records where shift_id = sh1 and category in ('sale_mobile_money', 'cash_deposit')), 'awaiting_verification');
  r := app_tests.chk(r, 'money.fiscal_total_needs_reference', app_tests.exec_as(uMgr, format($q$select public.set_shift_closing(%L, 430000, 3555000, null, null)$q$, sh1)), 'ERR: Enter the fiscal report reference');
  perform app_tests.exec_as(uMgr, format($q$select public.set_shift_closing(%L, 430000, null, null, null)$q$, sh1));

  x := app_tests.run_as(uMgr, format('select public.shift_preview(%L)::text', sh1));
  r := app_tests.chk(r, 'meter.gross_1000_250_to_1500_750_is_500_500', (select n->>'gross_litres' from jsonb_array_elements(x::jsonb->'nozzles') n where n->>'code' = 'N1'), '500.500');
  r := app_tests.chk(r, 'meter.rollover_99990_to_20_modulus_100000_is_30', (select (n->>'gross_litres') || '/' || (n->'segments'->0->>'meter_event') from jsonb_array_elements(x::jsonb->'nozzles') n where n->>'code' = 'N2'), '30.000/rollover');
  r := app_tests.chk(r, 'nonsale.excluded_from_saleable_litres', (select (n->>'gross_litres') || '/' || (n->>'non_sale_litres') || '/' || (n->>'saleable_litres') || '/' || (n->>'expected_sales') from jsonb_array_elements(x::jsonb->'nozzles') n where n->>'code' = 'N3'), '669.500/15.000/654.500/1963500.00');
  r := app_tests.chk(r, 'sales.gross_and_saleable_tracked_separately', (x::jsonb->'totals'->>'gross_litres') || '/' || (x::jsonb->'totals'->>'saleable_litres') || '/' || (x::jsonb->'totals'->>'expected_sales'), '1200.000/1185.000/3555000.00');
  r := app_tests.chk(r, 'tank.expected_13610_physical_13590_variance_minus_20', (select (t->>'opening_book') || '+' || (t->>'received') || '+' || (t->>'returned_to_tank') || '-' || (t->>'gross_dispensed') || (t->>'transfer_out') || '=' || (t->>'expected_book') || ' phys ' || (t->>'physical') || ' var ' || (t->>'variance') from jsonb_array_elements(x::jsonb->'tanks') t), '10000.000+5000.000+10.000-1200.000-200.000=13610.000 phys 13590.000 var -20.000');
  r := app_tests.chk(r, 'tank.only_returned_test_fuel_goes_back_to_book', (select t->>'returned_to_tank' from jsonb_array_elements(x::jsonb->'tanks') t), '10.000');
  r := app_tests.chk(r, 'tank.variance_percentage_of_throughput', (select t->>'variance_pct' from jsonb_array_elements(x::jsonb->'tanks') t), '-1.667');
  r := app_tests.chk(r, 'cash.expected_440000_counted_430000_shortage_10000', (x::jsonb->'money'->>'expected_cash') || '/' || (x::jsonb->'money'->>'counted_cash') || '/' || (x::jsonb->'money'->>'cash_variance'), '440000.00/430000.00/-10000.00');
  r := app_tests.chk(r, 'cash.collections_and_deposits_are_not_sales', (x::jsonb->'money'->>'declared_sales') || '/' || (x::jsonb->'money'->>'sales_gap'), '3555000.00/0.00');
  r := app_tests.chk(r, 'cash.credit_and_electronic_are_not_cash', ((x::jsonb->'money'->>'expected_cash')::numeric - 100000 - 2000000 - 150000 - 50000 - 20000 + 40000 + 1800000 + 30000 + 10000)::text, '0.00');
  r := app_tests.chk(r, 'verify.fiscal_missing_is_unavailable_not_reconciled', (select (e->>'status') || '/' || (e->>'verification') || '/' || coalesce(e->>'actual', 'null') from jsonb_array_elements(x::jsonb->'results') e where e->>'source' = 'fiscal'), 'unavailable/unavailable/null');
  r := app_tests.chk(r, 'verify.bank_and_mobile_money_await_independent_verification', (select (e->>'status') || '/' || (e->>'verification') from jsonb_array_elements(x::jsonb->'results') e where e->>'source' = 'settlement'), 'pending_verification/awaiting_verification');
  r := app_tests.chk(r, 'verify.sources_and_overall_status', (select string_agg((e->>'source') || ':' || (e->>'status'), ',' order by e->>'source') from jsonb_array_elements(x::jsonb->'results') e) || ' => ' || (x::jsonb->>'overall_status'),
    'cash:unresolved_discrepancy,fiscal:unavailable,fuel_stock:unresolved_discrepancy,meter_sales:reconciled,settlement:pending_verification,tender_allocation:reconciled => unresolved_discrepancy');
  r := app_tests.chk(r, 'verify.preview_writes_nothing', (select count(*)::text from public.reconciliation_runs where shift_id = sh1) || '/' || (select count(*)::text from public.stock_movements where source_type = 'shift' and station_id = s11), '0/0');

  r := app_tests.chk(r, 'shift.submit.explanation_required_for_discrepancy', app_tests.run_as(uMgr, format('select public.shift_submit(%L)::text', sh1)), 'ERR: Explain the variances before submitting');
  perform app_tests.exec_as(uMgr, format($q$select public.set_shift_closing(%L, 430000, null, null, 'Cash short at count; tank reading taken after delivery settled')$q$, sh1));
  r := app_tests.chk(r, 'shift.submit.cashier_refused', app_tests.run_as(uCash, format('select public.shift_submit(%L)::text', sh1)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'shift.review.before_submission_refused', app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'x')$q$, sh1)), 'ERR: Only a submitted report can be reviewed');
  run1 := app_tests.run_as(uMgr, format('select public.shift_submit(%L)::text', sh1));
  perform app_tests.must(run1);
  r := app_tests.chk(r, 'shift.submit.retry_returns_same_run', app_tests.run_as(uMgr, format('select public.shift_submit(%L)::text', sh1)), run1);
  r := app_tests.chk(r, 'shift.submit.retry_creates_no_duplicates', (select count(*)::text from public.reconciliation_runs where shift_id = sh1) || '/' || (select count(*)::text from public.stock_movements where source_type = 'shift' and source_id = sh1) || '/' || (select count(*)::text from public.discrepancy_cases where source_type = 'shift' and source_id = sh1), '1/2/2');
  r := app_tests.chk(r, 'shift.submit.book_stock_after_shift', (select quantity::text from public.tank_book_balances where tank_id = T1), '13610.000');
  r := app_tests.chk(r, 'tank.book_not_overwritten_by_physical_reading', (select count(*)::text from public.stock_movements where tank_id = T1 and movement_type = 'adjustment'), '0');
  r := app_tests.chk(r, 'shift.submit.cases_are_not_accusations', (select string_agg(case_type || ':' || coalesce(litres::text, amount::text), ',' order by case_type) from public.discrepancy_cases where source_type = 'shift' and source_id = sh1) || '/' || (select count(*)::text from public.discrepancy_cases where source_id = sh1 and (summary ilike '%theft%' or summary ilike '%stolen%')), 'cash_variance:-10000.00,fuel_variance:-20.000/0');
  r := app_tests.chk(r, 'shift.state.records_frozen_after_submission', app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_cash', 1, '{}'::jsonb, 'late')::text$q$, sh1)), 'ERR: This shift report is submitted and can no longer be changed');
  r := app_tests.chk(r, 'shift.state.readings_frozen_after_submission', app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 1500.751, %L)::text$q$, sh1, N1, t0 - interval '12 hours')), 'ERR: This shift report is submitted and can no longer be changed');
  r := app_tests.chk(r, 'immutable.submitted_readings_even_for_database_owner', app_tests.run_owner(format('update public.pump_readings set reading = 1 where shift_id = %L returning 1', sh1)), 'ERR: This shift report is submitted and its records cannot be changed');
  r := app_tests.chk(r, 'shift.review.manager_cannot_approve', app_tests.exec_as(uMgr, format($q$select public.shift_review(%L, 'approve', 'ok')$q$, sh1)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'shift.review.auditor_cannot_approve', app_tests.exec_as(uAud, format($q$select public.shift_review(%L, 'approve', 'ok')$q$, sh1)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'shift.review.discrepancy_needs_reviewer_reason', app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve')$q$, sh1)), 'ERR: This report has unresolved discrepancies; give your reason for approving it');
  y := app_tests.exec_as(uSup, format('select public.shift_begin_review(%L)', sh1));
  r := app_tests.chk(r, 'shift.state.under_review', y || '/' || (select status from public.shifts where id = sh1), 'OK/under_review');
  y := app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'Cases opened; figures accepted as reported')$q$, sh1));
  r := app_tests.chk(r, 'shift.review.approved_by_supervisor', y || '/' || (select status from public.shifts where id = sh1), 'OK/approved');
  r := app_tests.chk(r, 'shift.review.second_approval_refused', app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'again')$q$, sh1)), 'ERR: Only a submitted report can be reviewed');
  r := app_tests.chk(r, 'accounting.pending_events_stable_and_unique', (select string_agg(event_type || '=' || source_ref, ',' order by event_type) from public.pending_posting_events where source_type = 'shift' and source_id = sh1),
    format('cash_custody=shift:%s:v1:r1:cash_custody,fuel_sales=shift:%s:v1:r1:fuel_sales,non_sale_dispensing=shift:%s:v1:r1:non_sale_dispensing', sh1, sh1, sh1));
  r := app_tests.chk(r, 'accounting.duplicate_reference_cannot_be_queued', app_tests.run_owner(format($q$insert into public.pending_posting_events (organization_id, legal_entity_id, station_id, event_type, source_type, source_id, source_ref, business_date, payload) values (%L, %L, %L, 'fuel_sales', 'shift', %L, %L, %L, '{}') returning 1$q$, orgA, entA1, s11, sh1, 'shift:' || sh1 || ':v1:r1:fuel_sales', bd1)), 'ERR: duplicate key value violates unique constraint%');
  r := app_tests.chk(r, 'accounting.approved_operations_post_no_journal', (select count(*)::text from public.journal_entries where organization_id = orgA) || '/' || (select count(*)::text from public.posting_events where organization_id = orgA) || '/' || ((select count(*) from public.journal_entries) - j0)::text, '0/0/0');
  r := app_tests.chk(r, 'immutable.approved_shift_cannot_be_edited', app_tests.run_owner(format('update public.shifts set counted_cash = 440000 where id = %L returning 1', sh1)), 'ERR: An approved shift report cannot be edited');
  r := app_tests.chk(r, 'immutable.shift_cannot_be_deleted', app_tests.run_owner(format('delete from public.shifts where id = %L returning 1', sh1)), 'ERR: Shifts cannot be deleted');

  -- ================= shift 2 (S11): carry-forward, price change with checkpoint, sales allocation gap =================
  x := format($q$select public.open_shift(%L, %L, 'Evening', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Neema"}]'::jsonb, null, 'sh2', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 13590)), t0 - interval '11 hours');
  sh2 := app_tests.must(app_tests.run_as(uA, x));
  r := app_tests.chk(r, 'shift.carry_forward_from_previous_accepted_closing', (select reading::text || ' <- ' || carried_from from public.pump_readings where shift_id = sh2 and kind = 'opening'), '1500.750 <- Closing reading of shift "Day" on ' || bd1::text);
  pr2 := app_tests.must(app_tests.run_as(uA, format($q$select public.set_fuel_price(%L, %L, 3100, %L, 'Price review')::text$q$, s11, pA, t0 - interval '8 hours')));
  r := app_tests.chk(r, 'price.history_kept', (select string_agg(price_per_litre::text || case when effective_to is null then ' current' else ' ended' end, ', ' order by effective_from) from public.fuel_prices where station_id = s11 and product_id = pA), '3000.00 ended, 3100.00 current');
  perform app_tests.must(app_tests.run_as(uA, format($q$select public.record_pump_reading(%L, %L, 'closing', 1650.750, %L)::text$q$, sh2, N1, t0 - interval '5 hours')));
  perform app_tests.run_as(uA, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, sh2, T1, jsonb_build_object('volume_litres', 13440, 'taken_at', t0 - interval '5 hours')::text));
  perform app_tests.must(app_tests.run_as(uA, format($q$select public.record_shift_money(%L, 'sale_cash', 450000, '{}'::jsonb, 'm-1')::text$q$, sh2)));
  perform app_tests.exec_as(uA, format($q$select public.set_shift_closing(%L, 450000, null, null, 'Allocation short; tank gap carried from the earlier shift')$q$, sh2));
  r := app_tests.chk(r, 'price.change_in_shift_requires_checkpoint', app_tests.run_as(uA, format($q$select public.shift_preview(%L)->>'problem'$q$, sh2)), 'The price of Petrol changed during this shift; record a checkpoint meter reading for nozzle N1 at the price change');
  r := app_tests.chk(r, 'price.submit_refused_without_checkpoint', app_tests.run_as(uA, format('select public.shift_submit(%L)::text', sh2)), 'ERR: The price of Petrol changed during this shift; record a checkpoint meter reading for nozzle N1 at the price change');
  perform app_tests.must(app_tests.run_as(uA, format($q$select public.record_pump_reading(%L, %L, 'checkpoint', 1600.750, null, %L)::text$q$, sh2, N1, pr2)));
  x := app_tests.run_as(uA, format('select public.shift_preview(%L)::text', sh2));
  r := app_tests.chk(r, 'price.segments_100L_at_3000_plus_50L_at_3100_is_455000', (select string_agg((s->>'saleable_litres') || 'x' || (s->>'price') || '=' || (s->>'value'), ' + ' order by s->>'from_reading') from jsonb_array_elements(x::jsonb->'nozzles'->0->'segments') s) || ' = ' || (x::jsonb->'totals'->>'expected_sales'), '100.000x3000.00=300000.00 + 50.000x3100.00=155000.00 = 455000.00');
  r := app_tests.chk(r, 'price.whole_shift_not_priced_at_latest_price', ((x::jsonb->'totals'->>'expected_sales')::numeric <> 150 * 3100)::text, 'true');
  r := app_tests.chk(r, 'sales.allocation_gap_455000_expected_450000_declared_is_minus_5000', (x::jsonb->'money'->>'sales_gap') || '/' || (x::jsonb->'money'->>'cash_variance'), '-5000.00/0.00');
  r := app_tests.chk(r, 'tank.gap_carried_not_reset_by_earlier_physical_reading', (select (t->>'opening_book') || '/' || (t->>'expected_book') || '/' || (t->>'variance') from jsonb_array_elements(x::jsonb->'tanks') t), '13610.000/13460.000/-20.000');
  run2 := app_tests.run_as(uA, format('select public.shift_submit(%L)::text', sh2));
  perform app_tests.must(run2);
  r := app_tests.chk(r, 'shift.review.self_review_refused', app_tests.exec_as(uA, format($q$select public.shift_review(%L, 'approve', 'mine')$q$, sh2)), 'ERR: You cannot review a report you submitted');
  r := app_tests.chk(r, 'shift.review.self_begin_review_refused', app_tests.exec_as(uA, format('select public.shift_begin_review(%L)', sh2)), 'ERR: You cannot review a report you submitted');
  r := app_tests.chk(r, 'case.sales_gap_opened_once', (select count(*)::text || ':' || max(amount)::text from public.discrepancy_cases where source_id = sh2 and case_type = 'sales_gap'), '1:-5000.00');

  -- ================= controlled correction of approved shift 1 =================
  r := app_tests.chk(r, 'correction.reopen_without_request_refused', app_tests.exec_as(uSup, format($q$select public.approve_shift_reopen(%L, 'x')$q$, sh1)), 'ERR: There is no reopening request for this report');
  r := app_tests.chk(r, 'correction.request_needs_reason', app_tests.exec_as(uMgr, format($q$select public.request_shift_reopen(%L, '')$q$, sh1)), 'ERR: Give the reason for the correction');
  r := app_tests.chk(r, 'correction.requested_by_manager', app_tests.exec_as(uMgr, format($q$select public.request_shift_reopen(%L, 'Closing reading of nozzle N3 was misread')$q$, sh1)), 'OK');
  r := app_tests.chk(r, 'correction.manager_cannot_approve_own_request', app_tests.exec_as(uMgr, format($q$select public.approve_shift_reopen(%L, 'x')$q$, sh1)), 'ERR: You do not have access to this station');
  y := app_tests.exec_as(uSup, format($q$select public.approve_shift_reopen(%L, 'Agreed')$q$, sh1));
  r := app_tests.chk(r, 'correction.reopened_by_supervisor', y || '/' || (select status || '/v' || report_version from public.shifts where id = sh1), 'OK/correction_requested/v2');
  r := app_tests.chk(r, 'correction.stock_reversed_with_signed_movements', (select quantity::text from public.tank_book_balances where tank_id = T1) || '/' || (select string_agg(movement_type || ':' || quantity, ',' order by quantity) from public.stock_movements where reverses_movement_id in (select id from public.stock_movements where source_type = 'shift' and source_id = sh1)), '14650.000/reversal:-10.000,reversal:1200.000');
  r := app_tests.chk(r, 'correction.original_movements_kept', (select count(*)::text from public.stock_movements where source_type = 'shift' and source_id = sh1), '2');
  r := app_tests.chk(r, 'correction.queued_accounting_events_superseded_not_deleted', (select string_agg(status, ',' order by event_type) from public.pending_posting_events where source_type = 'shift' and source_id = sh1), 'superseded,superseded,superseded');
  r := app_tests.chk(r, 'correction.later_shift_flagged_for_reconciliation', (select needs_rereconciliation::text from public.shifts where id = sh2), 'true');
  r := app_tests.chk(r, 'correction.continuity_reading_used_by_later_shift_cannot_change', app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 1501, %L)::text$q$, sh1, N1, t0 - interval '12 hours')), 'ERR: The closing reading of nozzle N1 is the opening reading (1500.750) of a later shift and cannot change; record a meter event instead');
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 5670.5, %L)::text$q$, sh1, N3, t0 - interval '12 hours')));
  r := app_tests.chk(r, 'correction.later_report_cannot_be_approved_until_reconciled_again', app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'ok')$q$, sh2)), 'ERR: An earlier shift was corrected; reconcile this report again before approving it');
  perform app_tests.must(app_tests.run_as(uMgr, format('select public.shift_submit(%L)::text', sh1)));
  r := app_tests.chk(r, 'correction.new_version_and_run_history_kept', (select string_agg('v' || report_version || '.' || run_version || case when is_current then '*' else '' end, ',' order by run_version) from public.reconciliation_runs where shift_id = sh1), 'v1.1,v2.2*');
  r := app_tests.chk(r, 'correction.stock_posted_once_for_new_version', (select quantity::text from public.tank_book_balances where tank_id = T1) || '/' || (select count(*)::text from public.stock_movements where source_type = 'shift' and source_id = sh1), '13459.000/4');
  r := app_tests.chk(r, 'correction.cases_updated_not_duplicated', (select count(*)::text || '/' || max(litres) filter (where case_type = 'fuel_variance')::text from public.discrepancy_cases where source_type = 'shift' and source_id = sh1), '3/-19.000');
  y := app_tests.run_as(uSup, format('select public.shift_rereconcile(%L)::text', sh2));
  r := app_tests.chk(r, 'correction.rereconcile_writes_new_run_without_new_stock', (y <> run2 and y like '%-%-%-%-%')::text || '/' || (select count(*)::text from public.reconciliation_runs where shift_id = sh2) || '/' || (select count(*)::text from public.stock_movements where source_type = 'shift' and source_id = sh2) || '/' || (select result->'tanks'->0->>'variance' from public.reconciliation_runs where shift_id = sh2 and is_current), 'true/2/1/-19.000');
  r := app_tests.chk(r, 'immutable.reconciliation_run_cannot_be_changed', app_tests.run_owner(format($q$update public.reconciliation_runs set overall_status = 'reconciled' where id = %L returning 1$q$, run1)), 'ERR: A reconciliation run cannot be changed; run it again to create a new version');
  perform app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'Corrected reading accepted')$q$, sh1));
  perform app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'Gap case opened')$q$, sh2));
  r := app_tests.chk(r, 'accounting.each_version_queued_once', (select string_agg(status || ':' || n, ',' order by status) from (select status, count(*) n from public.pending_posting_events where source_type = 'shift' and source_id = sh1 group by status) q), 'awaiting_accounting:3,superseded:3');
  r := app_tests.chk(r, 'shift.history_preserved', (select count(*)::text || ' steps: ' || string_agg(distinct to_status, ',' order by to_status) from public.shift_status_history where shift_id = sh1), '8 steps: approved,closing,correction_requested,open,submitted,under_review');

  -- ================= daily station report =================
  r := app_tests.chk(r, 'daily.cashier_cannot_generate', app_tests.run_as(uCash, format('select public.daily_report_refresh(%L, %L)::text', s11, bd1)), 'ERR: You do not have access to this station');
  perform app_tests.must(app_tests.run_as(uMgr, format('select public.daily_report_refresh(%L, %L)::text', s11, bd1)));
  perform app_tests.must(app_tests.run_as(uMgr, format('select public.daily_report_refresh(%L, %L)::text', s11, bd1)));
  r := app_tests.chk(r, 'daily.each_shift_counted_once', (select shift_count::text || '/' || (totals->>'expected_sales') || '/' || (totals->>'gross_litres') || '/v' || version from public.daily_station_reports where station_id = s11 and business_date = bd1), '2/4013000.00/1351.000/v2');
  perform app_tests.must(app_tests.run_as(uA, format($q$select public.save_shift_template(%L, null, 'Night', '22:00', '06:00')::text$q$, s11)));
  perform app_tests.run_as(uMgr, format('select public.daily_report_refresh(%L, %L)::text', s11, bd1));
  r := app_tests.chk(r, 'daily.missing_report_identified', (select missing->0->>'kind' || ':' || (missing->0->>'name') from public.daily_station_reports where station_id = s11 and business_date = bd1), 'no_report:Night');
  r := app_tests.chk(r, 'daily.approval_refused_while_a_report_is_missing', app_tests.exec_as(uSup, format('select public.daily_report_approve(%L, %L)', s11, bd1)), 'ERR: Some shifts of this day are missing or not submitted');
  perform app_tests.run_as(uA, format($q$select public.save_shift_template(%L, t.id, 'Night', '22:00', '06:00', false)::text from public.shift_templates t where t.station_id = %L$q$, s11, s11));
  r := app_tests.chk(r, 'daily.submitter_cannot_approve_the_day', app_tests.exec_as(uA, format('select public.daily_report_approve(%L, %L)', s11, bd1)), 'ERR: You cannot approve a daily report that contains a shift you submitted');
  y := app_tests.exec_as(uSup, format('select public.daily_report_approve(%L, %L)', s11, bd1));
  r := app_tests.chk(r, 'daily.approved_and_shifts_locked', y || '/' || (select string_agg(status, ',') from public.shifts where station_id = s11), 'OK/locked,locked');
  r := app_tests.chk(r, 'daily.locked_report_cannot_be_regenerated', app_tests.run_as(uMgr, format('select public.daily_report_refresh(%L, %L)::text', s11, bd1)), 'ERR: This daily report is approved and locked');
  r := app_tests.chk(r, 'correction.locked_report_cannot_be_reopened', app_tests.exec_as(uMgr, format($q$select public.request_shift_reopen(%L, 'again')$q$, sh1)), 'ERR: A locked report cannot be reopened; record an approved adjustment instead');
  r := app_tests.chk(r, 'immutable.locked_shift_status_even_for_database_owner', app_tests.run_owner(format($q$update public.shifts set status = 'approved' where id = %L returning 1$q$, sh1)), 'ERR: A locked shift report cannot be reopened');

  -- ================= shift X (sibling station S12): replacement, fractions, zero litres, positive variances, tolerances =================
  x := format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Rehema"}]'::jsonb, null, 'shx', %L)::text$q$,
    s12, bdx, jsonb_build_array(jsonb_build_object('nozzle_id', M1), jsonb_build_object('nozzle_id', M2), jsonb_build_object('nozzle_id', M3)), jsonb_build_array(jsonb_build_object('tank_id', T14, 'volume_litres', 5000)), t0 - interval '10 hours');
  shx := app_tests.must(app_tests.run_as(uMgr2, x));
  perform app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_pump_reading(%L, %L, 'closing', 33.333, %L)::text$q$, shx, M1, t0 - interval '2 hours')));
  perform app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_pump_reading(%L, %L, 'closing', 500, %L)::text$q$, shx, M2, t0 - interval '2 hours')));
  perform app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_pump_reading(%L, %L, 'closing', 25, %L)::text$q$, shx, M3, t0 - interval '2 hours')));
  perform app_tests.run_as(uMgr2, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, shx, T14, jsonb_build_object('volume_litres', 4896.667, 'taken_at', t0 - interval '2 hours')::text));
  perform app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_shift_money(%L, 'sale_cash', 216725.58, '{}'::jsonb, 'm-1')::text$q$, shx)));
  perform app_tests.exec_as(uMgr2, format($q$select public.set_shift_closing(%L, 217225.58, 216725.58, 'Z-0001', 'Cash over; tank reading slightly above book')$q$, shx));
  r := app_tests.chk(r, 'meter.unapproved_reset_or_replacement_rejected', app_tests.run_as(uMgr2, format($q$select public.shift_preview(%L)->>'problem'$q$, shx)), 'The reading of nozzle M3 went down from 800.000 to 25.000; a rollover, reset or replacement must be recorded and approved first');
  ev := app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_meter_event(%L, 'replacement', %L, 850, 0, 'Meter head replaced', 'rp-m3', 'Work order 12')::text$q$, M3, t0 - interval '6 hours')));
  r := app_tests.chk(r, 'meter.pending_replacement_still_rejected', app_tests.run_as(uMgr2, format($q$select public.shift_preview(%L)->>'ok'$q$, shx)), 'false');
  perform app_tests.exec_as(uSup, format('select public.decide_meter_event(%L, true)', ev));
  x := app_tests.run_as(uMgr2, format('select public.shift_preview(%L)::text', shx));
  r := app_tests.chk(r, 'meter.replacement_keeps_continuity_50_plus_25_is_75', (select (n->>'gross_litres') || '/' || (n->'segments'->0->>'meter_event') from jsonb_array_elements(x::jsonb->'nozzles') n where n->>'code' = 'M3'), '75.000/replacement');
  r := app_tests.chk(r, 'meter.fraction_33_333L_at_2000_55_rounds_to_66684_33', (select (n->>'gross_litres') || '/' || (n->>'expected_sales') from jsonb_array_elements(x::jsonb->'nozzles') n where n->>'code' = 'M1'), '33.333/66684.33');
  r := app_tests.chk(r, 'meter.zero_litres_is_valid', (select (n->>'gross_litres') || '/' || (n->>'expected_sales') from jsonb_array_elements(x::jsonb->'nozzles') n where n->>'code' = 'M2'), '0.000/0.00');
  r := app_tests.chk(r, 'sales.line_rounding_then_sum', x::jsonb->'totals'->>'expected_sales', '216725.58');
  r := app_tests.chk(r, 'cash.positive_variance_is_an_excess', x::jsonb->'money'->>'cash_variance', '500.00');
  r := app_tests.chk(r, 'tank.positive_variance_is_an_excess', (select (t->>'expected_book') || '/' || (t->>'variance') from jsonb_array_elements(x::jsonb->'tanks') t), '4891.667/5.000');
  r := app_tests.chk(r, 'verify.fiscal_zero_gap_reconciled_and_not_added_to_sales', (select (e->>'status') || '/' || (e->>'variance') from jsonb_array_elements(x::jsonb->'results') e where e->>'source' = 'fiscal') || '/' || (x::jsonb->'totals'->>'expected_sales'), 'reconciled/0.00/216725.58');
  r := app_tests.chk(r, 'tolerance.zero_tolerance_any_difference_is_unresolved', (select string_agg((e->>'source') || ':' || (e->>'status'), ',' order by e->>'source') from jsonb_array_elements(x::jsonb->'results') e where e->>'source' in ('cash', 'fuel_stock')), 'cash:unresolved_discrepancy,fuel_stock:unresolved_discrepancy');
  perform app_tests.exec_as(uA, format($q$select public.save_station_settings(%L, '{"cash_variance_abs":500,"fuel_variance_abs_litres":5}'::jsonb)$q$, s12));
  r := app_tests.chk(r, 'tolerance.boundary_equal_to_tolerance_is_within', (select string_agg((e->>'source') || ':' || (e->>'status'), ',' order by e->>'source') from jsonb_array_elements(app_tests.run_as(uMgr2, format('select public.shift_preview(%L)::text', shx))::jsonb->'results') e where e->>'source' in ('cash', 'fuel_stock')), 'cash:reconciled,fuel_stock:reconciled');
  perform app_tests.exec_as(uA, format($q$select public.save_station_settings(%L, '{"cash_variance_abs":499.99,"fuel_variance_abs_litres":4.999}'::jsonb)$q$, s12));
  r := app_tests.chk(r, 'tolerance.just_above_tolerance_is_unresolved', (select string_agg((e->>'source') || ':' || (e->>'status'), ',' order by e->>'source') from jsonb_array_elements(app_tests.run_as(uMgr2, format('select public.shift_preview(%L)::text', shx))::jsonb->'results') e where e->>'source' in ('cash', 'fuel_stock')), 'cash:unresolved_discrepancy,fuel_stock:unresolved_discrepancy');
  perform app_tests.exec_as(uA, format($q$select public.save_station_settings(%L, '{"cash_variance_abs":50,"fuel_variance_abs_litres":0,"fuel_variance_pct":4.63,"critical_multiplier":5}'::jsonb)$q$, s12));
  r := app_tests.chk(r, 'tolerance.critical_above_multiplier_and_percentage_of_throughput', (select string_agg((e->>'source') || ':' || (e->>'status') || ':' || (e->>'tolerance'), ',' order by e->>'source') from jsonb_array_elements(app_tests.run_as(uMgr2, format('select public.shift_preview(%L)::text', shx))::jsonb->'results') e where e->>'source' in ('cash', 'fuel_stock')), 'cash:critical_exception:50.00,fuel_stock:reconciled:5.016');
  perform app_tests.exec_as(uA, format($q$select public.save_station_settings(%L, '{"fuel_variance_pct":4.6}'::jsonb)$q$, s12));
  r := app_tests.chk(r, 'tolerance.percentage_denominator_is_tank_throughput_108_333', (select (e->>'status') || ':' || (e->>'tolerance') || ':' || (e->>'denominator') from jsonb_array_elements(app_tests.run_as(uMgr2, format('select public.shift_preview(%L)::text', shx))::jsonb->'results') e where e->>'source' = 'fuel_stock'), 'unresolved_discrepancy:4.983:108.333');
  r := app_tests.chk(r, 'tolerance.status_function_boundaries', public.ops_status(10, 10, 5) || ',' || public.ops_status(-10, 10, 5) || ',' || public.ops_status(10.001, 10, 5) || ',' || public.ops_status(50, 10, 5) || ',' || public.ops_status(-50.01, 10, 5) || ',' || public.ops_status(0, 0, 5) || ',' || public.ops_status(0.01, 0, 5),
    'reconciled,reconciled,unresolved_discrepancy,unresolved_discrepancy,critical_exception,reconciled,unresolved_discrepancy');
  perform app_tests.exec_as(uA, format($q$select public.save_station_settings(%L, '{"cash_variance_abs":0,"fuel_variance_abs_litres":0,"fuel_variance_pct":0}'::jsonb)$q$, s12));
  perform app_tests.must(app_tests.run_as(uMgr2, format('select public.shift_submit(%L)::text', shx)));
  r := app_tests.chk(r, 'meter.next_opening_follows_replacement_meter', (select reading::text from public.nozzle_current_reading(M3)), '25.000');
  r := app_tests.chk(r, 'shift.business_date.before_day_start_belongs_to_previous_day', public.ops_business_date(s12, timestamptz '2027-03-01 01:30:00+03')::text || '/' || public.ops_business_date(s12, timestamptz '2027-02-28 23:59:59+03')::text, '2027-03-01/2027-02-28');
  perform app_tests.exec_as(uA, format($q$select public.save_station_settings(%L, '{"business_day_start":"06:00","is_24_hours":true}'::jsonb)$q$, s12));
  r := app_tests.chk(r, 'shift.business_date.cross_midnight_with_06_00_day_start', public.ops_business_date(s12, timestamptz '2027-03-01 01:30:00+03')::text || '/' || public.ops_business_date(s12, timestamptz '2027-03-01 06:00:00+03')::text || '/' || public.ops_business_date(s12, timestamptz '2028-03-01 02:00:00+03')::text || '/' || public.ops_business_date(s12, timestamptz '2027-01-01 05:59:00+03')::text,
    '2027-02-28/2027-03-01/2028-02-29/2026-12-31');
  r := app_tests.chk(r, 'shift.business_date.utc_evening_is_next_local_day', public.ops_business_date(s21, timestamptz '2027-03-01 21:30:00+00')::text, '2027-03-02');

  -- ================= tenancy, scope and privilege =================
  r := app_tests.chk(r, 'rls.other_organization_sees_nothing', app_tests.run_as(uB, format($q$select concat_ws('/', (select count(*) from public.tanks where organization_id = %1$L), (select count(*) from public.shifts where organization_id = %1$L), (select count(*) from public.stock_movements where organization_id = %1$L), (select count(*) from public.reconciliation_runs where organization_id = %1$L), (select count(*) from public.discrepancy_cases where organization_id = %1$L), (select count(*) from public.pending_posting_events where organization_id = %1$L), (select count(*) from public.fuel_prices where organization_id = %1$L), (select count(*) from public.shift_money_records where organization_id = %1$L))$q$, orgA)), '0/0/0/0/0/0/0/0');
  r := app_tests.chk(r, 'rls.sibling_station_manager_sees_only_own_station', app_tests.run_as(uMgr2, format($q$select concat_ws('/', (select count(*) from public.shifts where station_id = %1$L), (select count(*) from public.shifts where station_id = %2$L), (select count(*) from public.tanks where station_id = %1$L), (select count(*) from public.pump_readings where station_id = %1$L), (select count(*) from public.discrepancy_cases where station_id = %1$L), (select count(*) from public.reconciliation_results where station_id = %1$L))$q$, s11, s12)), '0/1/0/0/0/0');
  r := app_tests.chk(r, 'rls.entity_supervisor_does_not_see_other_legal_entity', app_tests.run_as(uSup, format($q$select concat_ws('/', (select count(*) from public.tanks where station_id = %L), (select count(*) from public.tanks where station_id = %L))$q$, s21, s11)), '0/1');
  r := app_tests.chk(r, 'rls.transfer_visible_at_both_stations_only', app_tests.run_as(uMgr, 'select count(*)::text from public.stock_transfers') || '/' || app_tests.run_as(uMgr2, 'select count(*)::text from public.stock_transfers') || '/' || app_tests.run_as(uB, 'select count(*)::text from public.stock_transfers'), '1/1/0');
  r := app_tests.chk(r, 'rls.auditor_reads_all_stations_of_the_organization', app_tests.run_as(uAud, 'select count(*)::text from public.shifts'), '3');
  r := app_tests.chk(r, 'rls.outsider_sees_nothing', app_tests.run_as(uOut, $q$select concat_ws('/', (select count(*) from public.tanks), (select count(*) from public.shifts), (select count(*) from public.stock_movements), (select count(*) from public.evidence_files))$q$), '0/0/0/0');
  r := app_tests.chk(r, 'scope.dashboard_other_organization_refused', app_tests.run_as(uB, format('select public.ops_dashboard(%L, %L, %L)::text', orgA, bd1, bd1)), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'scope.dashboard_sibling_station_refused', app_tests.run_as(uMgr, format('select public.ops_dashboard(%L, %L, %L, null, %L)::text', orgA, bd1, bd1, s12)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'scope.dashboard_mismatched_ids_refused', app_tests.run_as(uA, format('select public.ops_dashboard(%L, %L, %L, %L, %L)::text', orgA, bd1, bd1, entA2, s11)), 'ERR: Scope mismatch: station does not belong to this legal entity');
  r := app_tests.chk(r, 'scope.dashboard_station_of_other_organization_refused', app_tests.run_as(uA, format('select public.ops_dashboard(%L, %L, %L, null, %L)::text', orgA, bd1, bd1, sb1)), 'ERR: Scope mismatch: station does not belong to this organization');
  r := app_tests.chk(r, 'scope.dashboard_restricted_to_managers_station', app_tests.run_as(uMgr, format($q$select (d->'scope'->>'station_count') || '/' || (d->'totals'->>'expected_sales') || '/' || jsonb_array_length(d->'stations') from (select public.ops_dashboard(%L, %L, %L) d) q$q$, orgA, bd1 - 1, bdx + 1)), '1/4013000.00/1');
  r := app_tests.chk(r, 'scope.dashboard_owner_sees_both_stations', app_tests.run_as(uA, format($q$select (d->'scope'->>'station_count') || '/' || (d->'totals'->>'expected_sales') || '/' || (d->'totals'->>'reports_in_figures') from (select public.ops_dashboard(%L, %L, %L) d) q$q$, orgA, bd1 - 1, bdx + 1)), '3/4229725.58/3');
  r := app_tests.chk(r, 'scope.dashboard_metadata_scoped', app_tests.run_as(uMgr2, format($q$select (d->'shifts'->>'total') || '/' || (d->'cases'->>'open') || '/' || (d->'awaiting_accounting')::text from (select public.ops_dashboard(%L, %L, %L) d) q$q$, orgA, bd1 - 1, bdx + 1)), '1/' || (select count(*)::text from public.discrepancy_cases where station_id = s12 and status <> 'closed') || '/' || (select count(*)::text from public.pending_posting_events where station_id = s12 and status = 'awaiting_accounting' and business_date between bd1 - 1 and bdx + 1));
  r := app_tests.chk(r, 'scope.dashboard_cashier_sees_money_of_own_station_but_no_litres', app_tests.run_as(uCash, format($q$select concat_ws('/', d->'can'->>'operations', d->'can'->>'sales', d->'can'->>'cash', coalesce(d->'totals'->>'saleable_litres', 'hidden'), d->'totals'->>'expected_sales', d->'scope'->>'station_count', coalesce((d->'stock_gap')::text, 'hidden')) from (select public.ops_dashboard(%L, %L, %L) d) q$q$, orgA, bd1, bd1)), 'false/true/true/hidden/4013000.00/1/null');
  r := app_tests.chk(r, 'scope.fuel_overview_other_organization_refused', app_tests.run_as(uB, format('select public.fuel_overview(%L)::text', orgA)), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'scope.fuel_overview_restricted_to_managers_station', app_tests.run_as(uMgr2, format($q$select (select string_agg(distinct t->>'station_code', ',') from jsonb_array_elements(d->'tanks') t) from (select public.fuel_overview(%L) d) q$q$, orgA)), 'S12');
  r := app_tests.chk(r, 'scope.variance_analysis_other_organization_refused', app_tests.run_as(uB, format('select public.tank_variance_analysis(%L, %L)::text', orgA, bdx)), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'scope.preview_of_sibling_station_refused', app_tests.run_as(uMgr2, format('select public.shift_preview(%L)::text', sh1)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'scope.dip_conversion_of_other_organization_refused', app_tests.run_as(uB, format('select public.tank_dip_volume(%L, 150)', T12)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'write.direct_insert_tank_refused', app_tests.exec_as(uA, format($q$insert into public.tanks (organization_id, legal_entity_id, station_id, product_id, code, capacity_litres, safe_capacity_litres) values (%L, %L, %L, %L, 'X', 1, 1)$q$, orgA, entA1, s11, pA)), 'ERR: permission denied for table tanks');
  r := app_tests.chk(r, 'write.direct_update_shift_refused', app_tests.exec_as(uA, format($q$update public.shifts set status = 'approved' where id = %L$q$, shx)), 'ERR: permission denied for table shifts');
  r := app_tests.chk(r, 'write.direct_stock_movement_refused', app_tests.exec_as(uA, format($q$delete from public.stock_movements where tank_id = %L$q$, T1)), 'ERR: permission denied for table stock_movements');
  r := app_tests.chk(r, 'write.direct_price_change_refused', app_tests.exec_as(uA, format($q$update public.fuel_prices set price_per_litre = 1 where station_id = %L$q$, s11)), 'ERR: permission denied for table fuel_prices');
  r := app_tests.chk(r, 'write.direct_case_close_refused', app_tests.exec_as(uA, $q$update public.discrepancy_cases set status = 'closed'$q$), 'ERR: permission denied for table discrepancy_cases');
  r := app_tests.chk(r, 'write.direct_accounting_queue_refused', app_tests.exec_as(uA, $q$delete from public.pending_posting_events$q$), 'ERR: permission denied for table pending_posting_events');
  r := app_tests.chk(r, 'write.direct_audit_log_refused', app_tests.exec_as(uA, $q$delete from public.audit_logs$q$), 'ERR: permission denied for table audit_logs');
  r := app_tests.chk(r, 'immutable.stock_movements_even_for_database_owner', app_tests.run_owner(format('update public.stock_movements set quantity = 1 where tank_id = %L returning 1', T1)), 'ERR: stock_movements is append-only');
  r := app_tests.chk(r, 'immutable.approvals_even_for_database_owner', app_tests.run_owner(format('delete from public.approvals where station_id = %L returning 1', s11)), 'ERR: approvals is append-only');
  r := app_tests.chk(r, 'immutable.audit_log_even_for_database_owner', app_tests.run_owner(format('delete from public.audit_logs where organization_id = %L returning 1', orgA)), 'ERR: audit_logs is append-only');
  r := app_tests.chk(r, 'immutable.accounting_queue_payload', app_tests.run_owner(format($q$update public.pending_posting_events set payload = '{}' where station_id = %L returning 1$q$, s11)), 'ERR: A queued accounting event can only be marked as superseded');
  r := app_tests.chk(r, 'audit.server_recorded_shift_and_approval_events', (select (count(*) filter (where table_name = 'shifts') > 0)::text || '/' || (count(*) filter (where table_name = 'fuel_deliveries') > 0)::text || '/' || (count(*) filter (where table_name = 'fuel_prices') > 0)::text || '/' || (count(*) filter (where table_name = 'tanks' and actor_id = uA) > 0)::text from public.audit_logs where organization_id = orgA), 'true/true/true/true');
  perform set_config('app.seed_mode', 'demo', true), set_config('app.seed_actor', uOut::text, true);
  r := app_tests.chk(r, 'escalate.seed_mode_cannot_be_used_by_a_signed_in_person', app_tests.run_as(uOut, format($q$select public.save_pump(%L, null, 'HACK', 'x')::text$q$, 'd0000000-0000-4000-8000-000000000011')), 'ERR: You do not have access to this station');
  perform set_config('app.seed_mode', '', true), set_config('app.seed_actor', '', true);
  r := app_tests.chk(r, 'escalate.internal_actor_function_not_callable', app_tests.run_as(uOut, 'select public.ops_actor()::text'), 'ERR: permission denied for function ops_actor');
  r := app_tests.chk(r, 'escalate.internal_stock_writer_not_callable', app_tests.run_as(uA, format($q$select public.ops_move(%L, 'adjustment', 1000, now(), 'hack', gen_random_uuid(), '')::text$q$, T1)), 'ERR: permission denied for function ops_move');
  r := app_tests.chk(r, 'escalate.internal_calculation_not_callable', app_tests.run_as(uB, format('select public.shift_calc(%L)::text', sh1)), 'ERR: permission denied for function shift_calc');
  r := app_tests.chk(r, 'anon.cannot_call_operations', app_tests.run_anon(format('select public.fuel_overview(%L)::text', orgA)), 'ERR: permission denied for function fuel_overview');
  r := app_tests.chk(r, 'anon.cannot_read_operations', app_tests.run_anon('select count(*)::text from public.shifts'), 'ERR: permission denied for table shifts');

  -- cases
  select id into cs from public.discrepancy_cases where source_id = shx and case_type = 'cash_variance';
  r := app_tests.chk(r, 'case.manager_cannot_close', app_tests.exec_as(uMgr2, format($q$select public.case_close(%L, 'explained', 'fine')$q$, cs)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'case.manager_can_respond', app_tests.exec_as(uMgr2, format($q$select public.case_comment(%L, 'Recount found the float was 500 higher')$q$, cs)), 'OK');
  r := app_tests.chk(r, 'case.other_organization_cannot_comment', app_tests.exec_as(uB, format($q$select public.case_comment(%L, 'x')$q$, cs)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'case.assign_to_non_member_refused', app_tests.exec_as(uAud, format('select public.case_assign(%L, %L)', cs, uB)), 'ERR: The reviewer must be an active member of this organization');
  y := app_tests.exec_as(uAud, format('select public.case_assign(%L, %L)', cs, uSup));
  r := app_tests.chk(r, 'case.assigned_by_auditor', y || '/' || (select status from public.discrepancy_cases where id = cs), 'OK/assigned');
  r := app_tests.chk(r, 'case.closure_needs_reason', app_tests.exec_as(uSup, format($q$select public.case_close(%L, 'explained', ' ')$q$, cs)), 'ERR: Give the reason for closing');
  y := app_tests.exec_as(uSup, format($q$select public.case_close(%L, 'explained', 'Float difference confirmed by recount')$q$, cs));
  r := app_tests.chk(r, 'case.closed_with_reason_and_history', y || '/' || (select string_agg(event_type, ',' order by event_type) from public.discrepancy_case_events where case_id = cs), 'OK/assigned,closed,comment,opened');
  r := app_tests.chk(r, 'case.history_cannot_be_edited', app_tests.run_owner(format($q$update public.discrepancy_case_events set note = 'x' where case_id = %L returning 1$q$, cs)), 'ERR: discrepancy_case_events is append-only');
  select id into cs from public.discrepancy_cases where source_id = sh2 and case_type = 'sales_gap';
  r := app_tests.chk(r, 'case.submitter_cannot_close_case_on_own_report', app_tests.exec_as(uA, format($q$select public.case_close(%L, 'explained', 'mine')$q$, cs)), 'ERR: You cannot close a case raised by your own report');
  ev := app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_incident(%L, null, 'suspected_leak', 'low', 'Fuel smell near the fill point', now(), 'inc-1')::text$q$, s12)));
  r := app_tests.chk(r, 'incident.suspected_leak_opens_critical_safety_case', (select severity || '/' || case_type || '/' || (summary like '%qualified person%')::text || '/' || (summary ilike '%theft%')::text from public.discrepancy_cases where source_id = ev), 'critical/safety_escalation/true/false');

  -- evidence metadata (files must exist in storage, under the uploader's own folder of the station)
  insert into storage.objects (bucket_id, name, owner, metadata) values
    ('evidence', orgA || '/' || s11 || '/' || uMgr || '/a.exe', uMgr, '{"mimetype":"application/x-msdownload","size":2000}'),
    ('evidence', orgA || '/' || s11 || '/' || uMgr || '/big.pdf', uMgr, '{"mimetype":"application/pdf","size":10485761}'),
    ('evidence', orgA || '/' || s11 || '/' || uMgr || '/slip.jpg', uMgr, '{"mimetype":"image/jpeg","size":2000,"eTag":"\"abc\""}');
  r := app_tests.chk(r, 'evidence.path_of_other_station_refused', app_tests.run_as(uMgr, format($q$select public.register_evidence(%L, 'shift', %L, %L, 'slip.jpg', 'image/jpeg', 2000)::text$q$, s11, sh1, orgA || '/' || s12 || '/' || uMgr || '/slip.jpg')), 'ERR: Evidence must be stored under this station, in your own upload folder');
  r := app_tests.chk(r, 'evidence.folder_of_another_person_refused', app_tests.run_as(uMgr, format($q$select public.register_evidence(%L, 'shift', %L, %L, 'slip.jpg', 'image/jpeg', 2000)::text$q$, s11, sh1, orgA || '/' || s11 || '/' || uCash || '/slip.jpg')), 'ERR: Evidence must be stored under this station, in your own upload folder');
  r := app_tests.chk(r, 'evidence.missing_file_refused', app_tests.run_as(uMgr, format($q$select public.register_evidence(%L, 'shift', %L, %L, 'none.jpg', 'image/jpeg', 2000)::text$q$, s11, sh1, orgA || '/' || s11 || '/' || uMgr || '/none.jpg')), 'ERR: The file was not found in evidence storage; upload it first');
  r := app_tests.chk(r, 'evidence.file_type_from_storage_wins_over_claim', app_tests.run_as(uMgr, format($q$select public.register_evidence(%L, 'shift', %L, %L, 'a.jpg', 'image/jpeg', 2000)::text$q$, s11, sh1, orgA || '/' || s11 || '/' || uMgr || '/a.exe')), 'ERR: Only JPEG, PNG, WebP or PDF files are accepted');
  r := app_tests.chk(r, 'evidence.file_size_from_storage_wins_over_claim', app_tests.run_as(uMgr, format($q$select public.register_evidence(%L, 'shift', %L, %L, 'big.pdf', 'application/pdf', 100)::text$q$, s11, sh1, orgA || '/' || s11 || '/' || uMgr || '/big.pdf')), 'ERR: Files must be 10 MB or smaller');
  r := app_tests.chk(r, 'evidence.other_organization_refused', app_tests.run_as(uB, format($q$select public.register_evidence(%L, 'shift', %L, %L, 'slip.jpg', 'image/jpeg', 2000)::text$q$, s11, sh1, orgA || '/' || s11 || '/' || uMgr || '/slip.jpg')), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'evidence.record_of_sibling_station_refused', app_tests.run_as(uMgr, format($q$select public.register_evidence(%L, 'shift', %L, %L, 'slip.jpg', 'image/jpeg', 2000)::text$q$, s11, shx, orgA || '/' || s11 || '/' || uMgr || '/slip.jpg')), 'ERR: The record this evidence belongs to is at another station');
  r := app_tests.chk(r, 'evidence.unknown_record_refused', app_tests.run_as(uMgr, format($q$select public.register_evidence(%L, 'pump_reading', %L, %L, 'slip.jpg', 'image/jpeg', 2000)::text$q$, s11, gen_random_uuid(), orgA || '/' || s11 || '/' || uMgr || '/slip.jpg')), 'ERR: The record this evidence belongs to was not found at this station');
  r := app_tests.chk(r, 'evidence.unread_before_registration', app_tests.run_as(uMgr, $q$select count(*)::text from storage.objects where bucket_id = 'evidence' and name like '%/slip.jpg'$q$), '0');
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.register_evidence(%L, 'shift', %L, %L, 'slip.jpg', 'image/jpeg', 2000)::text$q$, s11, sh1, orgA || '/' || s11 || '/' || uMgr || '/slip.jpg')));
  r := app_tests.chk(r, 'evidence.same_file_twice_refused', app_tests.run_as(uMgr, format($q$select public.register_evidence(%L, 'shift', %L, %L, 'slip.jpg', 'image/jpeg', 2000)::text$q$, s11, sh1, orgA || '/' || s11 || '/' || uMgr || '/slip.jpg')), 'ERR: This file is already attached as evidence');
  r := app_tests.chk(r, 'evidence.metadata_scoped_to_station', app_tests.run_as(uMgr, 'select count(*)::text from public.evidence_files') || '/' || app_tests.run_as(uMgr2, 'select count(*)::text from public.evidence_files') || '/' || app_tests.run_as(uB, 'select count(*)::text from public.evidence_files'), '1/0/0');
  r := app_tests.chk(r, 'evidence.file_readable_only_with_its_record', app_tests.run_as(uMgr, $q$select count(*)::text from storage.objects where bucket_id = 'evidence' and name like '%/slip.jpg'$q$) || '/' || app_tests.run_as(uMgr2, $q$select count(*)::text from storage.objects where bucket_id = 'evidence'$q$) || '/' || app_tests.run_as(uB, $q$select count(*)::text from storage.objects where bucket_id = 'evidence'$q$), '1/0/0');
  r := app_tests.chk(r, 'evidence.original_cannot_be_overwritten', app_tests.exec_as(uMgr, $q$update storage.objects set metadata = '{}' where bucket_id = 'evidence' and name like '%/slip.jpg'$q$) || '/' || (select (metadata->>'size') from storage.objects where name like '%' || uMgr || '/slip.jpg'), 'OK/2000');
  r := app_tests.chk(r, 'evidence.original_cannot_be_deleted', app_tests.exec_as(uMgr, $q$delete from storage.objects where bucket_id = 'evidence' and name like '%/slip.jpg'$q$) || '/' || (select count(*)::text from storage.objects where name like '%' || uMgr || '/slip.jpg'), '%/1');
  r := app_tests.chk(r, 'evidence.generic_shift_file_does_not_raise_any_source', coalesce((public.shift_calc(sh1)->'results')::text ~ 'evidence_attached', false)::text, 'false');
  r := app_tests.chk(r, 'evidence.bucket_is_private', coalesce((select public::text from storage.buckets where id = 'evidence'), 'missing'), 'false');
  r := app_tests.chk(r, 'evidence.files_of_other_station_refused_by_storage_policy', app_tests.exec_as(uMgr2, format($q$insert into storage.objects (bucket_id, name, owner) values ('evidence', %L, %L)$q$, orgA || '/' || s11 || '/' || uMgr2 || '/x.jpg', uMgr2)), 'ERR: new row violates row-level security policy for table "objects"');
  r := app_tests.chk(r, 'evidence.upload_into_another_persons_folder_refused', app_tests.exec_as(uMgr, format($q$insert into storage.objects (bucket_id, name, owner) values ('evidence', %L, %L)$q$, orgA || '/' || s11 || '/' || uCash || '/x.jpg', uMgr)), 'ERR: new row violates row-level security policy for table "objects"');

  -- variance analysis
  r := app_tests.chk(r, 'variance.analysis_change_unknown_without_a_reading_before_the_window', app_tests.run_as(uA, format($q$select (t->>'gap_now') || '/' || (select string_agg((w->>'days') || 'd:' || coalesce(w->>'change_litres', 'unknown') || ' of ' || (w->>'throughput_litres'), ' ' order by (w->>'days')::int) from jsonb_array_elements(t->'windows') w where (w->>'days')::int > 1) from jsonb_array_elements(public.tank_variance_analysis(%L, %L)) t where t->>'code' = 'T1'$q$, orgA, bd1)), '-19.000/7d:unknown of 1351.000 30d:unknown of 1351.000');

  bal_t1 := (select quantity::text from public.tank_book_balances where tank_id = T1);
  ver_d1 := (select version::text from public.daily_station_reports where station_id = s11 and business_date = bd1);
  -- =====================================================================================================
  -- PHASE 2 HARDENING (independent review, findings 1 to 7). Station S12, a tank and nozzle of their own.
  -- The business day of S12 is made to start between shift H1 and shift H2, so H1 is "yesterday" and the
  -- later shifts are "today" whatever time this harness runs.
  -- =====================================================================================================
  update public.station_settings set business_day_start = ((t0 - interval '95 minutes') at time zone tz)::time, is_24_hours = true,
         fuel_variance_abs_litres = 0, fuel_variance_pct = 0, cash_variance_abs = 0, sales_gap_abs = 0 where station_id = s12;
  dY := public.ops_business_date(s12, t0 - interval '110 minutes'); dT := public.ops_business_date(s12, t0 - interval '90 minutes');
  r := app_tests.chk(r, 'h5.boundary.shift_after_day_start_belongs_to_next_business_day', (dT - dY)::text || '/' || (public.ops_business_date(s12, t0) - dT)::text, '1/0');
  T15 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T15', 'Hardening tank', 10000, 9000, 0, 'volume_entry')::text$q$, s12, pA)));
  M5 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'M5')::text$q$, s12, Q1, pA)));
  perform app_tests.exec_as(uA, format($q$select public.set_nozzle_tanks(%L, %L::jsonb, %L)$q$, M5, jsonb_build_array(jsonb_build_object('tank_id', T15)), t0 - interval '40 hours'));
  perform app_tests.exec_as(uSup, format('select public.decide_meter_event(%L, true)', app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_meter_event(%L, 'opening', %L, null, 0, 'Reading at go-live', 'mo-m5')::text$q$, M5, t0 - interval '30 hours')))));
  perform app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', app_tests.must(app_tests.run_as(uMgr2, format($q$select public.request_stock_adjustment(%L, 'opening_balance', 5000, 'Opening stock count', %L, 'ob-t15')::text$q$, T15, t0 - interval '30 hours')))));

  -- ---- finding 1: a pump attendant works with readings, never with money ----
  r := app_tests.chk(r, 'h1.attendant_cannot_declare_cash_float', app_tests.run_as(uAtt, format($q$select public.open_shift(%L, %L, 'H1', null, %L::jsonb, %L::jsonb, 5000, 'x', '[{"person_name":"Zawadi"}]'::jsonb, null, 'h1x', %L)::text$q$,
    s12, dY, jsonb_build_array(jsonb_build_object('nozzle_id', M5)), jsonb_build_array(jsonb_build_object('tank_id', T15, 'volume_litres', 4950)), t0 - interval '110 minutes')), 'ERR: Your role does not allow declaring the cash float; leave it empty and the standard float is used');
  r := app_tests.chk(r, 'h5.open.other_business_date_than_the_derived_one_refused', app_tests.run_as(uAtt, format($q$select public.open_shift(%L, %L, 'H1', null, %L::jsonb, %L::jsonb, null, null, '[{"person_name":"Zawadi"}]'::jsonb, null, 'h1y', %L)::text$q$,
    s12, dT, jsonb_build_array(jsonb_build_object('nozzle_id', M5)), jsonb_build_array(jsonb_build_object('tank_id', T15, 'volume_litres', 4950)), t0 - interval '110 minutes')), 'ERR: The business date for this opening time is ' || dY::text || '; a shift cannot be assigned to another day');
  r := app_tests.chk(r, 'h1.open.duty_list_member_of_other_organization_refused', app_tests.run_as(uAtt, format($q$select public.open_shift(%L, %L, 'H1', null, %L::jsonb, %L::jsonb, null, null, %L::jsonb, null, 'h1z', %L)::text$q$,
    s12, dY, jsonb_build_array(jsonb_build_object('nozzle_id', M5)), jsonb_build_array(jsonb_build_object('tank_id', T15, 'volume_litres', 4950)),
    jsonb_build_array(jsonb_build_object('person_name', 'Outsider', 'member_id', (select id from public.organization_members where user_id = uB and organization_id = orgB))), t0 - interval '110 minutes')), 'ERR: A person on the duty list is not an active member with access to this station');
  h1 := app_tests.must(app_tests.run_as(uAtt, format($q$select public.open_shift(%L, %L, 'H1', null, %L::jsonb, %L::jsonb, null, null, '[{"person_name":"Zawadi"}]'::jsonb, null, 'h1', %L)::text$q$,
    s12, dY, jsonb_build_array(jsonb_build_object('nozzle_id', M5)), jsonb_build_array(jsonb_build_object('tank_id', T15, 'volume_litres', 4950)), t0 - interval '110 minutes')));
  r := app_tests.chk(r, 'h3.open.tank_supply_snapshot_taken', (select count(*)::text || '/' || max(allocation_pct)::numeric(6,2)::text from public.shift_nozzle_tanks where shift_id = h1), '1/100.00');
  r := app_tests.chk(r, 'h3.supply_change_during_open_shift_refused', app_tests.exec_as(uA, format($q$select public.set_nozzle_tanks(%L, %L::jsonb, %L)$q$, M5, jsonb_build_array(jsonb_build_object('tank_id', T13)), t0)),
    'ERR: Nozzle M5 is in a shift that is open or being corrected; close and submit that shift before changing its tank supply');
  r := app_tests.chk(r, 'h3.supply_change_in_the_future_refused', app_tests.exec_as(uA, format($q$select public.set_nozzle_tanks(%L, %L::jsonb, %L)$q$, M9, jsonb_build_array(jsonb_build_object('tank_id', T13)), t0 + interval '1 day')),
    'ERR: A tank supply change cannot be scheduled for the future; make the change when it happens, between shifts');
  r := app_tests.chk(r, 'h3.snapshot_cannot_be_edited_even_by_database_owner', app_tests.run_owner(format('update public.shift_nozzle_tanks set allocation_pct = 50 where shift_id = %L returning 1', h1)), 'ERR: %');
  perform app_tests.must(app_tests.run_as(uAtt, format($q$select public.record_pump_reading(%L, %L, 'closing', 100, %L)::text$q$, h1, M5, t0 - interval '100 minutes')));
  perform app_tests.run_as(uAtt, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, h1, T15, jsonb_build_object('volume_litres', 4850, 'taken_at', t0 - interval '100 minutes')::text));
  r := app_tests.chk(r, 'h1.attendant_recorded_meter_and_tank_readings', (select count(*)::text from public.pump_readings where shift_id = h1 and kind = 'closing') || '/' || (select count(*)::text from public.tank_readings where shift_id = h1 and kind = 'closing'), '1/1');
  r := app_tests.chk(r, 'h1.attendant_cannot_record_cash_sale', app_tests.run_as(uAtt, format($q$select public.record_shift_money(%L, 'sale_cash', 1000, '{}'::jsonb, 'a-1')::text$q$, h1)), 'ERR: Your role does not allow recording sales, discounts or credit for this station');
  r := app_tests.chk(r, 'h1.attendant_cannot_record_credit_sale', app_tests.run_as(uAtt, format($q$select public.record_shift_money(%L, 'sale_credit', 1000, '{"counterparty":"X"}'::jsonb, 'a-2')::text$q$, h1)), 'ERR: Your role does not allow recording sales, discounts or credit for this station');
  r := app_tests.chk(r, 'h1.attendant_cannot_record_deposit', app_tests.run_as(uAtt, format($q$select public.record_shift_money(%L, 'cash_deposit', 1000, '{"reference":"S1"}'::jsonb, 'a-3')::text$q$, h1)), 'ERR: Your role does not allow recording cash, deposits, expenses or collections for this station');
  r := app_tests.chk(r, 'h1.attendant_cannot_record_expense', app_tests.run_as(uAtt, format($q$select public.record_shift_money(%L, 'cash_expense', 1000, '{"note":"x","authorized_by_name":"Me"}'::jsonb, 'a-4')::text$q$, h1)), 'ERR: Your role does not allow recording cash, deposits, expenses or collections for this station');
  r := app_tests.chk(r, 'h1.attendant_cannot_enter_cash_count', app_tests.exec_as(uAtt, format($q$select public.set_shift_closing(%L, 1, null, null, null)$q$, h1)), 'ERR: Your role does not allow%');
  r := app_tests.chk(r, 'h1.inventory_officer_cannot_record_money', app_tests.run_as(uInv, format($q$select public.record_shift_money(%L, 'sale_cash', 1000, '{}'::jsonb, 'i-1')::text$q$, h1)), 'ERR: Your role does not allow recording sales, discounts or credit for this station');
  r := app_tests.chk(r, 'h1.viewer_cannot_record_readings', app_tests.run_as(uView, format($q$select public.record_pump_reading(%L, %L, 'checkpoint', 50, %L)::text$q$, h1, M5, t0 - interval '105 minutes')), 'ERR: You do not have access to this station');
  mny := app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_shift_money(%L, 'sale_cash', 200055, '{}'::jsonb, 'h-1')::text$q$, h1)));
  exp := app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_shift_money(%L, 'cash_expense', 1000, '{"note":"Cleaning","authorized_by_name":"Rehema"}'::jsonb, 'h-2')::text$q$, h1)));
  rf := app_tests.must(app_tests.run_as(uA, format($q$select public.record_shift_money(%L, 'cash_refund', 500, '{"note":"Wrong product","authorized_by_name":"Owner A"}'::jsonb, 'h-3')::text$q$, h1)));
  r := app_tests.chk(r, 'h1.attendant_cannot_remove_money_entry', app_tests.exec_as(uAtt, format($q$select public.void_shift_record('money', %L, 'x')$q$, mny)), 'ERR: Your role does not allow removing this kind of entry');
  r := app_tests.chk(r, 'h1.money_entries_hidden_from_attendant_and_inventory_officer', app_tests.run_as(uAtt, format('select count(*)::text from public.shift_money_records where shift_id = %L', h1)) || '/' || app_tests.run_as(uInv, format('select count(*)::text from public.shift_money_records where shift_id = %L', h1))
    || '/' || app_tests.run_as(uMgr2, format('select count(*)::text from public.shift_money_records where shift_id = %L', h1)) || '/' || app_tests.run_as(uView, format('select count(*)::text from public.shift_money_records where shift_id = %L', h1)), '0/0/3/3');
  r := app_tests.chk(r, 'h1.cash_columns_of_a_shift_not_readable_directly', app_tests.run_as(uAtt, format('select counted_cash::text from public.shifts where id = %L', h1)) || ' | ' || app_tests.run_as(uA, format('select opening_float::text from public.shifts where id = %L', h1)),
    'ERR: permission denied for table shifts | ERR: permission denied for table shifts');
  r := app_tests.chk(r, 'h1.shift_view_redacted_for_attendant', app_tests.run_as(uAtt, format($q$select (v->'can'->>'sales') || '/' || (v->'can'->>'cash') || '/' || (v->'money')::text from (select public.shift_view(%L) v) q$q$, h1)), 'false/false/{}');
  r := app_tests.chk(r, 'h1.shift_view_complete_for_manager', app_tests.run_as(uMgr2, format($q$select (v->'can'->>'sales') || '/' || (v->'can'->>'cash') || '/' || (v->'money'->>'opening_float') from (select public.shift_view(%L) v) q$q$, h1)), 'true/true/0.00');
  r := app_tests.chk(r, 'h1.shift_view_of_other_organization_refused', app_tests.run_as(uB, format('select public.shift_view(%L)::text', h1)), 'ERR: You do not have access to this station');
  -- an approval is a decision by a second signed-in person with the approval right; a typed name is a declaration
  r := app_tests.chk(r, 'h1.typed_authoriser_name_is_not_an_approval', (select coalesce(decision, 'undecided') || '/' || authorized_by_name from public.shift_money_records where id = exp), 'undecided/Rehema');
  r := app_tests.chk(r, 'h1.approval.manager_without_approval_right_refused', app_tests.exec_as(uMgr2, format('select public.decide_shift_money(%L, true)', exp)), 'ERR: Your role does not allow approving this kind of entry');
  r := app_tests.chk(r, 'h1.approval.attendant_refused', app_tests.exec_as(uAtt, format('select public.decide_shift_money(%L, true)', exp)), 'ERR: Your role does not allow approving this kind of entry');
  r := app_tests.chk(r, 'h1.approval.own_entry_refused', app_tests.exec_as(uA, format('select public.decide_shift_money(%L, true)', rf)), 'ERR: You cannot approve an entry you recorded');
  r := app_tests.chk(r, 'h1.approval.sale_needs_no_approval', app_tests.exec_as(uSup, format('select public.decide_shift_money(%L, true)', mny)), 'ERR: This kind of entry does not need an approval');
  r := app_tests.chk(r, 'h1.approval.rejection_needs_reason', app_tests.exec_as(uSup, format('select public.decide_shift_money(%L, false)', rf)), 'ERR: Give a reason for rejecting');
  y := app_tests.exec_as(uSup, format('select public.decide_shift_money(%L, true)', exp));
  r := app_tests.chk(r, 'h1.approval.approved_by_second_person', y || '/' || (select decision || '/' || (decided_by = uSup)::text from public.shift_money_records where id = exp), 'OK/approved/true');
  r := app_tests.chk(r, 'h1.approval.second_decision_refused', app_tests.exec_as(uSup, format('select public.decide_shift_money(%L, true)', exp)), 'ERR: This entry has already been decided');
  y := app_tests.exec_as(uSup, format($q$select public.decide_shift_money(%L, false, 'No receipt')$q$, rf));
  r := app_tests.chk(r, 'h1.approval.rejected_with_reason', y || '/' || (select decision from public.shift_money_records where id = rf), 'OK/rejected');
  r := app_tests.chk(r, 'h1.approval.records_hidden_from_attendant', app_tests.run_as(uAtt, $q$select count(*)::text from public.approvals where subject_type = 'money_record'$q$) || '/' || app_tests.run_as(uMgr2, $q$select count(*)::text from public.approvals where subject_type = 'money_record'$q$), '0/2');
  perform app_tests.exec_as(uMgr2, format($q$select public.set_shift_closing(%L, 199055, null, null, 'Tank gap was already present when the shift opened')$q$, h1));
  x := app_tests.run_as(uMgr2, format('select public.shift_preview(%L)::text', h1));
  r := app_tests.chk(r, 'h1.rejected_refund_not_deducted_approved_expense_deducted', (x::jsonb->'money'->>'expected_cash'), '199055.00');
  r := app_tests.chk(r, 'h1.attendant_preview_has_no_money', app_tests.run_as(uAtt, format($q$select (p->'money')::text || '/' || coalesce(p->'totals'->>'expected_sales', 'hidden') || '/' || (p->'totals'->>'gross_litres') || '/' || (select string_agg(distinct e->>'source', ',') from jsonb_array_elements(p->'results') e) from (select public.shift_preview(%L) p) q$q$, h1)), '{}/hidden/100.000/fuel_stock');
  r := app_tests.chk(r, 'h1.attendant_cannot_submit', app_tests.run_as(uAtt, format('select public.shift_submit(%L)::text', h1)), 'ERR: You do not have access to this station');
  perform app_tests.must(app_tests.run_as(uMgr2, format('select public.shift_submit(%L)::text', h1)));
  r := app_tests.chk(r, 'h2.shift_shows_gap_at_opening_and_change_during_shift', (select (t->>'variance') || '/' || (t->>'opening_gap') || '/' || (t->>'change_in_shift') || '/' || (t->>'comparison') from public.reconciliation_runs x, jsonb_array_elements(x.result->'tanks') t where x.shift_id = h1 and x.is_current), '-50.000/-50.000/0.000/valid');
  r := app_tests.chk(r, 'h1.attendant_reads_only_fuel_results', app_tests.run_as(uAtt, format($q$select string_agg(distinct rr.source, ',') from public.reconciliation_results rr join public.reconciliation_runs x on x.id = rr.run_id where x.shift_id = %L$q$, h1))
    || '/' || app_tests.run_as(uMgr2, format($q$select count(distinct rr.source)::text from public.reconciliation_results rr join public.reconciliation_runs x on x.id = rr.run_id where x.shift_id = %L$q$, h1)), 'fuel_stock/5');
  r := app_tests.chk(r, 'h1.reconciliation_figures_not_readable_directly', app_tests.run_as(uAtt, format('select result::text from public.reconciliation_runs where shift_id = %L', h1)) || ' | ' || app_tests.run_as(uA, format('select result::text from public.reconciliation_runs where shift_id = %L', h1)),
    'ERR: permission denied for table reconciliation_runs | ERR: permission denied for table reconciliation_runs');
  r := app_tests.chk(r, 'h1.daily_report_totals_not_readable_directly', app_tests.run_as(uAtt, 'select totals::text from public.daily_station_reports limit 1'), 'ERR: permission denied for table daily_station_reports');
  r := app_tests.chk(r, 'h1.money_cases_hidden_from_attendant_and_inventory_officer', app_tests.run_as(uAtt, format($q$select count(*)::text from public.discrepancy_cases where station_id = %L and case_type in ('cash_variance', 'sales_gap', 'fiscal_mismatch')$q$, s12))
    || '/' || app_tests.run_as(uInv, format($q$select count(*)::text from public.discrepancy_cases where station_id = %L and case_type in ('cash_variance', 'sales_gap', 'fiscal_mismatch')$q$, s12))
    || '/' || (app_tests.run_as(uMgr2, format($q$select count(*)::text from public.discrepancy_cases where station_id = %L and case_type in ('cash_variance', 'sales_gap', 'fiscal_mismatch')$q$, s12))::int > 0)::text
    || '/' || (app_tests.run_as(uAtt, format($q$select count(*)::text from public.discrepancy_cases where station_id = %L and case_type = 'fuel_variance'$q$, s12))::int > 0)::text, '0/0/true/true');
  r := app_tests.chk(r, 'h1.accounting_queue_hidden_from_attendant', app_tests.run_as(uAtt, 'select count(*)::text from public.pending_posting_events'), '0');
  r := app_tests.chk(r, 'h1.dashboard_for_attendant_has_litres_but_no_money', app_tests.run_as(uAtt, format($q$select concat_ws('/', d->'can'->>'sales', d->'can'->>'cash', coalesce(d->'totals'->>'expected_sales', 'hidden'), coalesce(d->'totals'->>'cash_variance', 'hidden'), d->'totals'->>'saleable_litres', (d->'tenders')::text, coalesce(d->'stations'->0->>'declared_sales', 'hidden')) from (select public.ops_dashboard(%L, %L, %L) d) q$q$, orgA, dY, dY)), 'false/false/hidden/hidden/100.000/{}/hidden');
  r := app_tests.chk(r, 'h1.shift_list_for_attendant_has_no_money', app_tests.run_as(uAtt, format($q$select (public.shift_list(%L, %L, %L))::text ~ '(counted_cash|expected_sales|cash_variance|declared_sales|opening_float)'$q$, orgA, dY, dT)), 'false');
  r := app_tests.chk(r, 'h1.internal_helpers_not_callable', app_tests.run_as(uA, format('select public.ops_tank_gaps(array[%L]::uuid[], %L, %L)::text', s12, dY, dT)) || ' | ' || app_tests.run_as(uA, format('select public.user_can(%L, %L, array[%L])::text', uA, s12, 'cash.view'))
    || ' | ' || app_tests.run_as(uA, format($q$select public.ops_redact_calc('{}'::jsonb, true, true)::text$q$)), 'ERR: permission denied for function ops_tank_gaps | ERR: permission denied for function user_can | ERR: permission denied for function ops_redact_calc');
  r := app_tests.chk(r, 'h7.claiming_independent_verification_refused_even_for_database_owner', app_tests.run_owner(format($q$update public.tank_readings set provenance = 'independently_verified' where shift_id = %L returning 1$q$, h1)), 'ERR: %');

  -- ---- finding 2: a stock gap is a balance. Three readings of -50 L are -50 L outstanding ----
  h2 := app_tests.must(app_tests.run_as(uMgr2, format($q$select public.open_shift(%L, %L, 'H2', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Rehema"}]'::jsonb, null, 'h2', %L)::text$q$,
    s12, dT, jsonb_build_array(jsonb_build_object('nozzle_id', M5)), jsonb_build_array(jsonb_build_object('tank_id', T15, 'volume_litres', 4850)), t0 - interval '90 minutes')));
  perform app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_pump_reading(%L, %L, 'closing', 200, %L)::text$q$, h2, M5, t0 - interval '80 minutes')));
  perform app_tests.run_as(uMgr2, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, h2, T15, jsonb_build_object('volume_litres', 4750, 'taken_at', t0 - interval '80 minutes')::text));
  perform app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_shift_money(%L, 'sale_cash', 200055, '{}'::jsonb, 'h-1')::text$q$, h2)));
  perform app_tests.exec_as(uMgr2, format($q$select public.set_shift_closing(%L, 200055, null, null, 'Tank gap carried from the earlier shift')$q$, h2));
  perform app_tests.must(app_tests.run_as(uMgr2, format('select public.shift_submit(%L)::text', h2)));
  gq := $q$select concat_ws('/', t->>'outstanding_gap', coalesce(t->'baseline'->>'gap', 'unknown'), coalesce(t->>'net_change', 'unknown'), t->>'adverse_movement', t->>'recovery', t->'observations'->>'usable', t->>'outstanding_state', t->>'days_without_reading')
            from jsonb_array_elements(public.tank_gap_analysis(%L, %L, %L, null, %L)->'tanks') t where t->>'code' = 'T15'$q$;
  r := app_tests.chk(r, 'h2.same_gap_on_consecutive_readings_is_outstanding_once', app_tests.run_as(uA, format(gq, orgA, dT, dT, s12)), '-50.000/-50.000/0.000/0.000/0.000/2/current/0');
  r := app_tests.chk(r, 'h2.old_method_would_have_added_the_same_gap_twice', (select sum((t->>'variance')::numeric)::text from public.reconciliation_runs x, jsonb_array_elements(x.result->'tanks') t where x.shift_id in (h1, h2) and x.is_current), '-100.000');
  r := app_tests.chk(r, 'h2.without_a_reading_before_the_period_the_change_is_unknown_not_zero', app_tests.run_as(uA, format(gq, orgA, dY, dT, s12)), '-50.000/unknown/unknown/0.000/0.000/4/current/0');
  r := app_tests.chk(r, 'h2.days_without_a_reading_are_counted', app_tests.run_as(uA, format(gq, orgA, dY - 2, dT, s12)), '-50.000/unknown/unknown/0.000/0.000/4/current/2');
  r := app_tests.chk(r, 'h4.persistent_gap_stays_one_case', (select count(*)::text || '/' || max(litres)::text || '/' || max(original_litres)::text from public.discrepancy_cases where case_type = 'fuel_variance' and source_key like '%:tank:' || T15), '1/-50.000/-50.000');
  r := app_tests.chk(r, 'h4.case_history_records_the_gap_as_carried', (select string_agg(ev.event_type, ',' order by ev.event_type) from public.discrepancy_case_events ev join public.discrepancy_cases c on c.id = ev.case_id where c.source_key = h1 || ':tank:' || T15), 'carried,opened');
  h3 := app_tests.must(app_tests.run_as(uMgr2, format($q$select public.open_shift(%L, %L, 'H3', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Rehema"}]'::jsonb, null, 'h3', %L)::text$q$,
    s12, dT, jsonb_build_array(jsonb_build_object('nozzle_id', M5)), jsonb_build_array(jsonb_build_object('tank_id', T15, 'volume_litres', 4750)), t0 - interval '70 minutes')));
  perform app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_pump_reading(%L, %L, 'closing', 300, %L)::text$q$, h3, M5, t0 - interval '60 minutes')));
  perform app_tests.run_as(uMgr2, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, h3, T15, jsonb_build_object('volume_litres', 4630, 'taken_at', t0 - interval '60 minutes')::text));
  perform app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_shift_money(%L, 'sale_cash', 200055, '{}'::jsonb, 'h-1')::text$q$, h3)));
  perform app_tests.exec_as(uMgr2, format($q$select public.set_shift_closing(%L, 200055, null, null, 'Tank gap grew during this shift')$q$, h3));
  perform app_tests.must(app_tests.run_as(uMgr2, format('select public.shift_submit(%L)::text', h3)));
  r := app_tests.chk(r, 'h2.worsening_from_minus_50_to_minus_70_is_a_net_change_of_minus_20', app_tests.run_as(uA, format(gq, orgA, dT, dT, s12)), '-70.000/-50.000/-20.000/-20.000/0.000/4/current/0');
  r := app_tests.chk(r, 'h2.old_method_would_have_reported_minus_170', (select sum((t->>'variance')::numeric)::text from public.reconciliation_runs x, jsonb_array_elements(x.result->'tanks') t where x.shift_id in (h1, h2, h3) and x.is_current), '-170.000');
  r := app_tests.chk(r, 'h2.dashboard_reports_the_balance_per_tank', app_tests.run_as(uA, format($q$select concat_ws('/', d->'stock_gap'->>'outstanding_shortage_litres', d->'stock_gap'->>'net_change_worse_litres', d->'stock_gap'->>'adverse_movement_litres', d->'stock_gap'->>'tanks_short', (d->'totals' ? 'fuel_variance_litres')::text) from (select public.ops_dashboard(%L, %L, %L, null, %L) d) q$q$, orgA, dT, dT, s12)), '-70.000/-20.000/-20.000/1/false');
  r := app_tests.chk(r, 'h2.percentage_uses_litres_dispensed_from_the_tank', app_tests.run_as(uA, format($q$select (t->>'throughput_litres') || '/' || (t->>'net_change_pct_of_throughput') from jsonb_array_elements(public.tank_gap_analysis(%L, %L, %L, null, %L)->'tanks') t where t->>'code' = 'T15'$q$, orgA, dT, dT, s12)), '200.000/-10.000');
  r := app_tests.chk(r, 'h2.gap_analysis_of_sibling_station_refused', app_tests.run_as(uMgr, format('select public.tank_gap_analysis(%L, %L, %L, null, %L)::text', orgA, dT, dT, s12)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'h2.gap_analysis_of_other_organization_refused', app_tests.run_as(uB, format('select public.tank_gap_analysis(%L, %L, %L)::text', orgA, dT, dT)), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'h4.worsening_updates_the_same_case_and_keeps_the_original_figure', (select count(*)::text || '/' || max(litres)::text || '/' || max(original_litres)::text || '/' || max(status) from public.discrepancy_cases where case_type = 'fuel_variance' and source_key like '%:tank:' || T15), '1/-70.000/-50.000/open');
  r := app_tests.chk(r, 'h4.original_figure_cannot_be_changed_even_by_database_owner', app_tests.run_owner(format($q$update public.discrepancy_cases set original_litres = 0 where source_key = %L returning 1$q$, h1 || ':tank:' || T15)), 'ERR: The original figures and source of a case cannot be changed');

  -- shift H4: the tank is back on its book figure (a recovery in the record, not recovered fuel); cash is short by 1,000
  h4 := app_tests.must(app_tests.run_as(uMgr2, format($q$select public.open_shift(%L, %L, 'H4', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Rehema"}]'::jsonb, null, 'h4', %L)::text$q$,
    s12, dT, jsonb_build_array(jsonb_build_object('nozzle_id', M5)), jsonb_build_array(jsonb_build_object('tank_id', T15, 'volume_litres', 4630)), t0 - interval '50 minutes')));
  perform app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_pump_reading(%L, %L, 'closing', 400, %L)::text$q$, h4, M5, t0 - interval '40 minutes')));
  perform app_tests.run_as(uMgr2, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, h4, T15, jsonb_build_object('volume_litres', 4600, 'taken_at', t0 - interval '40 minutes')::text));
  perform app_tests.must(app_tests.run_as(uMgr2, format($q$select public.record_shift_money(%L, 'sale_cash', 200055, '{}'::jsonb, 'h-1')::text$q$, h4)));
  perform app_tests.exec_as(uMgr2, format($q$select public.set_shift_closing(%L, 199055, null, null, 'Cash short at count')$q$, h4));
  perform app_tests.must(app_tests.run_as(uMgr2, format('select public.shift_submit(%L)::text', h4)));
  r := app_tests.chk(r, 'h2.recovery_is_reported_separately_from_the_worsening', app_tests.run_as(uA, format(gq, orgA, dT, dT, s12)), '0.000/-50.000/50.000/-20.000/70.000/6/current/0');
  -- tank T14 of the same station moved 5 L towards a surplus in its own shift: it is added to the surplus side, never netted against T15
  r := app_tests.chk(r, 'h2.shortage_and_surplus_totals_do_not_cancel', app_tests.run_as(uA, format($q$select concat_ws('/', g->'totals'->>'adverse_movement_litres', g->'totals'->>'recovery_litres', g->'totals'->>'net_change_better_litres', g->'totals'->>'net_change_worse_litres') from (select public.tank_gap_analysis(%L, %L, %L, null, %L) g) q$q$, orgA, dT, dT, s12)), '-20.000/75.000/50.000/0.000');
  csf := (select id from public.discrepancy_cases where source_key = h1 || ':tank:' || T15);
  r := app_tests.chk(r, 'h4.gap_back_within_tolerance_waits_for_independent_closure', (select status || '/' || litres::text || '/' || original_litres::text || '/' || current_state || '/' || coalesce(resolution, 'none') from public.discrepancy_cases where id = csf), 'awaiting_closure/0.000/-50.000/within_tolerance/none');
  r := app_tests.chk(r, 'h4.case.manager_cannot_close', app_tests.exec_as(uMgr2, format($q$select public.case_close(%L, 'corrected_at_source', 'x')$q$, csf)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'h4.case.attendant_cannot_comment_on_cash_case', app_tests.exec_as(uAtt, format($q$select public.case_comment(%L, 'x')$q$, (select id from public.discrepancy_cases where source_id = h4 and case_type = 'cash_variance'))), 'ERR: %');
  r := app_tests.chk(r, 'h4.case.assignee_must_be_able_to_review_it', app_tests.exec_as(uSup, format('select public.case_assign(%L, %L)', (select id from public.discrepancy_cases where source_id = h4 and case_type = 'cash_variance'), uAtt)), 'ERR: The reviewer must be someone who may review this kind of case at this station');
  r := app_tests.chk(r, 'h4.case.assignee_of_other_organization_refused', app_tests.exec_as(uSup, format('select public.case_assign(%L, %L)', csf, uB)), 'ERR: The reviewer must be an active member of this organization');
  y := app_tests.exec_as(uSup, format($q$select public.case_close(%L, 'corrected_at_source', 'Readings of H4 agree with the book')$q$, csf));
  r := app_tests.chk(r, 'h4.case.closed_by_independent_reviewer', y || '/' || (select status || '/' || resolution || '/' || original_litres::text from public.discrepancy_cases where id = csf), 'OK/closed/corrected_at_source/-50.000');

  -- ---- finding 4: cash case -1,000 -> corrected to zero -> independent closure -> recurrence ----
  csc := (select id from public.discrepancy_cases where source_id = h4 and case_type = 'cash_variance');
  r := app_tests.chk(r, 'h4.cash_case_opened_with_original_figure', (select status || '/' || amount::text || '/' || original_amount::text || '/' || current_state from public.discrepancy_cases where id = csc), 'open/-1000.00/-1000.00/outstanding');
  y := app_tests.run_as(uSup, format('select (public.shift_rereconcile(%L) is not null)::text', h4));
  r := app_tests.chk(r, 'h4.unchanged_rerun_adds_one_history_line_and_no_case', y || '/' || (select count(*)::text from public.discrepancy_cases where source_id = h4 and case_type = 'cash_variance')
    || '/' || (select string_agg(event_type, ',' order by event_type) from public.discrepancy_case_events where case_id = csc), 'true/1/opened,recalculated');
  r := app_tests.chk(r, 'h4.case_cannot_be_closed_as_corrected_while_the_difference_stands', app_tests.exec_as(uSup, format($q$select public.case_close(%L, 'corrected_at_source', 'x')$q$, csc)), 'ERR: This case still shows a difference beyond tolerance, or its figures are not current; it cannot be closed as corrected');
  perform app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'request_correction', 'Recount the cash')$q$, h4));
  r := app_tests.chk(r, 'h4.case_marked_not_current_while_report_is_corrected', (select current_state || '/' || status || '/' || amount::text from public.discrepancy_cases where id = csc), 'stale/open/-1000.00');
  r := app_tests.chk(r, 'h4.stale_case_cannot_be_closed_as_corrected', app_tests.exec_as(uSup, format($q$select public.case_close(%L, 'corrected_at_source', 'x')$q$, csc)), 'ERR: This case still shows a difference beyond tolerance, or its figures are not current; it cannot be closed as corrected');
  perform app_tests.exec_as(uMgr2, format($q$select public.set_shift_closing(%L, 200055, null, null, 'Recount found the missing notes')$q$, h4));
  perform app_tests.must(app_tests.run_as(uMgr2, format('select public.shift_submit(%L)::text', h4)));
  r := app_tests.chk(r, 'h4.corrected_to_zero_awaits_independent_closure_and_keeps_history', (select status || '/' || amount::text || '/' || original_amount::text || '/' || current_state || '/' || coalesce(resolution, 'none') from public.discrepancy_cases where id = csc), 'awaiting_closure/0.00/-1000.00/within_tolerance/none');
  r := app_tests.chk(r, 'h4.submitter_cannot_close_own_case', app_tests.exec_as(uMgr2, format($q$select public.case_close(%L, 'corrected_at_source', 'x')$q$, csc)), 'ERR: You do not have access to this station');
  perform app_tests.exec_as(uSup, format($q$select public.case_comment(%L, 'Recount witnessed by the supervisor')$q$, csc));
  y := app_tests.exec_as(uSup, format($q$select public.case_close(%L, 'corrected_at_source', 'Corrected count accepted')$q$, csc));
  r := app_tests.chk(r, 'h4.closed_by_independent_reviewer', y || '/' || (select status from public.discrepancy_cases where id = csc), 'OK/closed');
  perform app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'request_correction', 'Count again with the cashier')$q$, h4));
  perform app_tests.exec_as(uMgr2, format($q$select public.set_shift_closing(%L, 198055, null, null, 'Second recount is short')$q$, h4));
  perform app_tests.must(app_tests.run_as(uMgr2, format('select public.shift_submit(%L)::text', h4)));
  r := app_tests.chk(r, 'h4.recurrence_reopens_the_same_case', (select count(*)::text from public.discrepancy_cases where source_id = h4 and case_type = 'cash_variance') || '/' || (select status || '/' || amount::text || '/' || original_amount::text || '/' || reopened_count || '/' || coalesce(resolution, 'none') from public.discrepancy_cases where id = csc), '1/open/-2000.00/-1000.00/1/none');
  r := app_tests.chk(r, 'h4.comments_closure_and_reopening_all_kept_in_history', (select string_agg(event_type, ',' order by event_type) from public.discrepancy_case_events where case_id = csc), 'awaiting_closure,closed,comment,opened,recalculated,reopened,stale');
  r := app_tests.chk(r, 'h4.case_history_cannot_be_deleted_even_by_database_owner', app_tests.run_owner(format('delete from public.discrepancy_case_events where case_id = %L returning 1', csc)), 'ERR: %');
  r := app_tests.chk(r, 'h4.dashboard_counts_cases_awaiting_closure_and_reopened', app_tests.run_as(uA, format($q$select concat_ws('/', (d->'cases'->>'awaiting_closure'), (d->'cases'->>'reopened')) from (select public.ops_dashboard(%L, %L, %L, null, %L) d) q$q$, orgA, dT, dT, s12)), '0/1');

  -- ---- finding 6: approval, reconciliation version and accounting events move together ----
  perform app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'Gap case tracked')$q$, h1));
  perform app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'Gap carried on the case of H1')$q$, h2));
  r := app_tests.chk(r, 'h6.approved', (select string_agg(status, ',' order by opened_at) from public.shifts where id in (h1, h2)), 'approved,approved');
  r := app_tests.chk(r, 'h6.event_reference_names_report_version_and_run_version', (select string_agg(distinct regexp_replace(source_ref, '^shift:[0-9a-f-]+:', ''), ',' order by regexp_replace(source_ref, '^shift:[0-9a-f-]+:', '')) from public.pending_posting_events where source_id = h1), 'v1:r1:cash_custody,v1:r1:fuel_sales');
  r := app_tests.chk(r, 'h6.approved_report_cannot_be_reconciled_again_in_place', app_tests.run_as(uSup, format('select public.shift_rereconcile(%L)::text', h1)), 'ERR: An approved report cannot be reconciled again in place; request a reopening so that it is corrected, reconciled and approved again');
  r := app_tests.chk(r, 'h6.approval_retry_refused_and_queues_nothing_twice', app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'again')$q$, h1)) || '/' || (select count(*)::text from public.pending_posting_events where source_id = h1), 'ERR: Only a submitted report can be reviewed/2');
  perform app_tests.exec_as(uMgr2, format($q$select public.request_shift_reopen(%L, 'Closing tank reading of H1 was misread')$q$, h1));
  r := app_tests.chk(r, 'h6.reopening_by_the_person_who_asked_refused', app_tests.exec_as(uMgr2, format($q$select public.approve_shift_reopen(%L, 'x')$q$, h1)), 'ERR: You do not have access to this station');
  perform app_tests.exec_as(uSup, format($q$select public.approve_shift_reopen(%L, 'Agreed')$q$, h1));
  r := app_tests.chk(r, 'h6.reopening_supersedes_events_and_withdraws_later_approval', (select string_agg(status || ':v' || report_version || ':' || needs_rereconciliation, ',' order by opened_at) from public.shifts where id in (h1, h2, h3))
    || ' | ' || (select string_agg(status || '=' || n, ',' order by status) from (select status, count(*) n from public.pending_posting_events where source_id in (h1, h2) group by 1) q), 'correction_requested:v2:false,submitted:v1:true,submitted:v1:true | superseded=4');
  r := app_tests.chk(r, 'h6.later_report_cannot_be_approved_while_earlier_is_corrected', app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'x')$q$, h3)), 'ERR: An earlier shift was corrected; reconcile this report again before approving it');
  r := app_tests.chk(r, 'h6.later_report_cannot_be_reconciled_while_earlier_is_corrected', app_tests.run_as(uSup, format('select public.shift_rereconcile(%L)::text', h2)), 'ERR: An earlier shift at this station is being corrected; reconcile this report again after that correction is submitted');
  perform app_tests.run_as(uMgr2, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, h1, T15, jsonb_build_object('volume_litres', 4860, 'taken_at', t0 - interval '100 minutes')::text));
  perform app_tests.must(app_tests.run_as(uMgr2, format('select public.shift_submit(%L)::text', h1)));
  r := app_tests.chk(r, 'h6.stale_approval_of_dependent_report_refused', app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'x')$q$, h2)), 'ERR: An earlier shift was corrected; reconcile this report again before approving it');
  perform app_tests.must(app_tests.run_as(uSup, format('select public.shift_rereconcile(%L)::text', h2)));
  perform app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'Corrected reading accepted')$q$, h1));
  perform app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'Reconciled again after the correction of H1')$q$, h2));
  r := app_tests.chk(r, 'h6.new_version_queued_once_and_old_events_kept_as_superseded', (select string_agg(status || '=' || n, ',' order by status) from (select status, count(*) n from public.pending_posting_events where source_id in (h1, h2) group by 1) q)
    || ' | ' || (select string_agg(distinct regexp_replace(source_ref, '^shift:[0-9a-f-]+:(v[0-9]+:r[0-9]+):.*$', '\1'), ',' order by regexp_replace(source_ref, '^shift:[0-9a-f-]+:(v[0-9]+:r[0-9]+):.*$', '\1')) from public.pending_posting_events where source_id in (h1, h2) and status = 'awaiting_accounting'), 'awaiting_accounting=4,superseded=4 | v1:r2,v2:r2');
  r := app_tests.chk(r, 'h6.stock_movements_net_once_per_shift_after_correction', (select sum(quantity)::text || '/' || (select quantity::text from public.tank_book_balances where tank_id = T15) from public.stock_movements where tank_id = T15 and (source_type = 'shift' or movement_type = 'reversal')), '-400.000/4600.000');
  r := app_tests.chk(r, 'h6.no_active_event_points_to_a_superseded_or_unapproved_report', (select count(*)::text from public.pending_posting_events e where e.status = 'awaiting_accounting' and e.source_type = 'shift' and e.organization_id = orgA
      and not exists (select 1 from public.reconciliation_runs x join public.shifts sh on sh.id = x.shift_id where x.id = (e.payload->>'reconciliation_run_id')::uuid and x.is_current and x.report_version = sh.report_version and sh.status in ('approved', 'locked'))), '0');
  r := app_tests.chk(r, 'h6.no_duplicate_event_references', (select count(*)::text from (select 1 from public.pending_posting_events group by legal_entity_id, event_type, source_ref having count(*) > 1) q), '0');
  r := app_tests.chk(r, 'h6.superseded_event_cannot_be_made_active_again_even_by_database_owner', app_tests.run_owner(format($q$update public.pending_posting_events set status = 'awaiting_accounting' where source_id = %L and status = 'superseded' returning 1$q$, h1)), 'ERR: %');

  -- ---- finding 5: an approved day is closed ----
  r := app_tests.chk(r, 'h5.day_cannot_be_approved_while_a_report_needs_reconciliation', app_tests.exec_as(uSup, format('select public.daily_report_approve(%L, %L)', s12, dT)), 'ERR: %');
  r := app_tests.chk(r, 'h5.open_on_approved_day_refused', app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Late', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'late1', %L)::text$q$,
    s11, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 13440)), t0 - interval '1 hour')),
    'ERR: The daily report of ' || bd1::text || ' is approved and locked; a shift cannot be added to it. A late correction needs the controlled correction workflow, which is not available yet');
  r := app_tests.chk(r, 'h5.price_dated_in_approved_day_refused', app_tests.run_as(uA, format($q$select public.set_fuel_price(%L, %L, 3200, %L, 'Late price')::text$q$, s11, pA, t0 - interval '6 hours')), 'ERR: The daily report of ' || bd1::text || ' is approved and locked; nothing can be dated in it.%');
  r := app_tests.chk(r, 'h5.price_dated_inside_a_handed_in_report_refused', app_tests.run_as(uA, format($q$select public.set_fuel_price(%L, %L, 2100, %L, 'Late price')::text$q$, s12, pA, t0 - interval '85 minutes')), 'ERR: A price cannot take effect at or before %');
  adj := app_tests.must(app_tests.run_as(uMgr, format($q$select public.request_stock_adjustment(%L, 'approved_gain', 5, 'Late count', %L, 'late-adj')::text$q$, T1, t0 - interval '3 hours')));
  y := app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', adj));
  r := app_tests.chk(r, 'h5.stock_movement_dated_in_approved_day_refused', y || ' | ' || (select quantity::text from public.tank_book_balances where tank_id = T1),
    'ERR: The daily report of ' || bd1::text || ' is approved and locked; nothing can be dated in it. A late correction needs the controlled correction workflow, which is not available yet | ' || bal_t1);
  r := app_tests.chk(r, 'h5.locked_report_cannot_be_reconciled_again', app_tests.run_as(uSup, format('select public.shift_rereconcile(%L)::text', sh1)), 'ERR: A locked report cannot be reconciled again');
  y := app_tests.exec_as(uSup, format('select public.daily_report_approve(%L, %L)', s11, bd1));
  r := app_tests.chk(r, 'h5.duplicate_approval_request_changes_nothing', y || '/' || (select version::text || '/' || status || '/' || jsonb_array_length(source_runs) from public.daily_station_reports where station_id = s11 and business_date = bd1), 'OK/' || ver_d1 || '/approved/2');
  r := app_tests.chk(r, 'h5.approved_daily_report_cannot_be_changed_even_by_database_owner', app_tests.run_owner(format($q$update public.daily_station_reports set totals = '{}' where station_id = %L and business_date = %L returning 1$q$, s11, bd1)), 'ERR: An approved daily report cannot be changed');
  r := app_tests.chk(r, 'h5.daily_report_carries_the_stock_gap_as_a_balance', (select (totals->'stock_gap'->>'outstanding_shortage_litres') || '/' || (totals ? 'fuel_variance_litres')::text from public.daily_station_reports where station_id = s11 and business_date = bd1), '-19.000/false');
  r := app_tests.chk(r, 'h5.daily_report_list_redacted_for_attendant', app_tests.run_as(uAtt, format($q$select (public.daily_report_list(%L))::text ~ '(expected_sales|cash_variance|cash_deposits|declared_sales)'$q$, s12)), 'false');

  -- ================= catalogue =================
  r := app_tests.chk(r, 'catalog.rls_enabled_on_every_table', (select count(*)::text from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and not c.relrowsecurity), '0');
  r := app_tests.chk(r, 'catalog.all_functions_pin_search_path', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')), '0');
  r := app_tests.chk(r, 'catalog.anonymous_can_call_only_invitation_lookup', (select coalesce(string_agg(p.proname, ',' order by p.proname), '') from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')), 'get_invitation');
  r := app_tests.chk(r, 'catalog.anonymous_has_no_table_access', (select count(*)::text from information_schema.role_table_grants where grantee = 'anon' and table_schema = 'public'), '0');
  r := app_tests.chk(r, 'catalog.phase2_tables_are_read_only_for_signed_in_people', (select coalesce(string_agg(c.relname, ',' order by c.relname), '') from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
      and c.relname not in ('profiles','organizations','legal_entities','stations','station_assignments','subscription_plans','subscriptions','feature_flags')
      and (has_table_privilege('authenticated', c.oid, 'insert') or has_table_privilege('authenticated', c.oid, 'update') or has_table_privilege('authenticated', c.oid, 'delete') or has_table_privilege('authenticated', c.oid, 'truncate'))), '');
  r := app_tests.chk(r, 'catalog.internal_operations_functions_not_callable_by_users', (select coalesce(string_agg(p.proname, ',' order by p.proname), '') from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('authenticated', p.oid, 'execute')
      and (p.proname like 'ops\_%' or p.proname in ('shift_calc','shift_editable','chart_volume','nozzle_current_reading','shift_child_guard','shift_header_guard','pending_posting_guard','reconciliation_run_guard')) and p.proname <> 'ops_dashboard'), '');
  r := app_tests.chk(r, 'catalog.no_floating_point_columns', (select count(*)::text from information_schema.columns where table_schema = 'public' and data_type in ('real', 'double precision')), '0');
  r := app_tests.chk(r, 'catalog.one_active_shift_per_nozzle_enforced_by_index', (select count(*)::text from pg_indexes where schemaname = 'public' and indexname in ('nozzle_in_one_active_shift', 'shifts_one_per_name_and_date', 'fuel_deliveries_note_unique', 'reconciliation_runs_one_current')), '4');

  -- ================= financial baseline untouched =================
  r := app_tests.chk(r, 'baseline.no_journal_created_by_operations', ((select count(*) from public.journal_entries) - j0)::text, '0');
  r := app_tests.chk(r, 'baseline.demo_journals', (select count(*)::text from public.journal_entries where organization_id = demo), '4223');
  r := app_tests.chk(r, 'baseline.demo_journals_balanced', (select count(*)::text from (select journal_entry_id from public.journal_lines where organization_id = demo group by 1 having sum(debit) <> sum(credit)) q), '0');
  r := app_tests.chk(r, 'baseline.demo_november_revenue', (select sum(l.credit - l.debit)::text from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id where l.organization_id = demo and a.account_type = 'revenue' and l.entry_date between '2026-11-01' and '2026-11-30'), '2438382710.00');

  select count(*) filter (where (e->>'ok')::boolean), count(*) filter (where not (e->>'ok')::boolean) into pass, fail from jsonb_array_elements(r) e;
  raise exception 'TEST_RESULTS %', jsonb_build_object(
    'passed', pass, 'failed', fail,
    'failures', coalesce((select jsonb_agg(e) from jsonb_array_elements(r) e where not (e->>'ok')::boolean), '[]'::jsonb),
    'passed_ids', coalesce((select jsonb_agg(e->>'id') from jsonb_array_elements(r) e where (e->>'ok')::boolean), '[]'::jsonb))::text;
end $fn$;

revoke execute on all functions in schema app_tests from public, anon, authenticated;
select app_tests.phase2_operations();
