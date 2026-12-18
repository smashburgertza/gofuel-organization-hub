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
