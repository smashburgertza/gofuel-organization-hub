-- Phase 2 hardening (3 of 4): fuel stock gaps as a balance per tank (finding 2), the operations dashboard with
-- the money parts limited to people who may see them (finding 1), and the correction of existing cases (finding 4).
--
-- A stock gap is physical stock minus book stock at one moment. It is a balance that is carried from reading to
-- reading. Three readings of -50 L are one outstanding gap of -50 L, never -150 L. What can be added up over a period
-- is the movement of the gap between consecutive valid readings, and that is reported separately.

-- ============ OBSERVATIONS: every usable comparison of physical and book stock for a tank ============
create function public.ops_tank_observations(_tanks uuid[], _until date)
returns table (tank_id uuid, station_id uuid, taken_at timestamptz, business_date date, kind text, reading_id uuid, shift_id uuid,
               physical numeric, book numeric, gap numeric, validity text, verification text)
language sql stable security definer set search_path = public as $$
  -- closing readings of handed-in shifts: the figures of the shift's current reconciliation run, whose book
  -- expectation includes the litres the shift itself dispensed up to the same cutoff
  select tr.tank_id, tr.station_id, tr.taken_at, sh.business_date, 'shift_closing'::text, tr.id, sh.id, rr.actual, rr.expected, rr.variance,
         case when sh.needs_rereconciliation or r.report_version <> sh.report_version then 'stale_reconciliation'
              else coalesce(tj.v->>'comparison', 'valid') end,
         case when exists (select 1 from public.evidence_files e where e.subject_type = 'tank_reading' and e.subject_id = tr.id) then 'evidence_attached' else 'manager_reported' end
    from public.reconciliation_runs r
    join public.shifts sh on sh.id = r.shift_id and sh.status in ('submitted', 'under_review', 'approved', 'locked')
    join public.reconciliation_results rr on rr.run_id = r.id and rr.source = 'fuel_stock'
    join public.tank_readings tr on tr.shift_id = sh.id and tr.tank_id = rr.tank_id and tr.kind = 'closing'
    left join lateral (select v from jsonb_array_elements(r.result->'tanks') v where v->>'tank_id' = rr.tank_id::text limit 1) tj on true
   where r.is_current and rr.tank_id = any(_tanks) and sh.business_date <= _until
  union all
  -- opening and spot readings: compared with the book at the same instant. Not valid while a shift that draws from
  -- the tank has litres that are not in the book yet, or while a delivery into the tank is waiting for a decision.
  select tr.tank_id, tr.station_id, tr.taken_at, coalesce(so.business_date, public.ops_business_date(tr.station_id, tr.taken_at)),
         case tr.kind when 'opening' then 'shift_opening' else 'spot' end, tr.id, tr.shift_id, tr.volume_litres, b.book, tr.volume_litres - b.book,
         case when not b.has_book then 'no_book_balance'
              when exists (select 1 from public.shift_nozzle_tanks z join public.shifts o on o.id = z.shift_id
                            where z.tank_id = tr.tank_id and o.id is distinct from tr.shift_id and o.opened_at < tr.taken_at
                              and (o.status in ('open', 'closing', 'correction_requested') or o.closed_at > tr.taken_at)) then 'shift_in_progress'
              when exists (select 1 from public.fuel_deliveries d where d.tank_id = tr.tank_id and d.status = 'recorded' and coalesce(d.finished_at, d.recorded_at) <= tr.taken_at) then 'delivery_awaiting_decision'
              else 'valid' end,
         case when exists (select 1 from public.evidence_files e where e.subject_type = 'tank_reading' and e.subject_id = tr.id) then 'evidence_attached' else 'manager_reported' end
    from public.tank_readings tr
    left join public.shifts so on so.id = tr.shift_id
    cross join lateral (select coalesce(sum(m.quantity), 0) as book, count(*) > 0 as has_book from public.stock_movements m where m.tank_id = tr.tank_id and m.occurred_at <= tr.taken_at) b
   where tr.kind in ('opening', 'spot') and tr.tank_id = any(_tanks)
     and coalesce(so.business_date, public.ops_business_date(tr.station_id, tr.taken_at)) <= _until
$$;

-- Totals of a list of per-tank results. Shortages and surpluses are kept apart so that one cannot hide the other.
create function public.ops_gap_totals(_tanks jsonb) returns jsonb
language sql immutable set search_path = public as $$
  select jsonb_build_object(
    'unit', 'L', 'tanks', count(*),
    'outstanding_shortage_litres', coalesce(sum(least((t->>'outstanding_gap')::numeric, 0)), 0)::numeric(20,3)::text,
    'outstanding_surplus_litres', coalesce(sum(greatest((t->>'outstanding_gap')::numeric, 0)), 0)::numeric(20,3)::text,
    'tanks_short', count(*) filter (where (t->>'outstanding_gap')::numeric < 0),
    'tanks_over', count(*) filter (where (t->>'outstanding_gap')::numeric > 0),
    'tanks_unknown', count(*) filter (where t->>'outstanding_state' = 'unknown'),
    'tanks_stale', count(*) filter (where t->>'outstanding_state' = 'stale'),
    'net_change_worse_litres', coalesce(sum(least((t->>'net_change')::numeric, 0)), 0)::numeric(20,3)::text,
    'net_change_better_litres', coalesce(sum(greatest((t->>'net_change')::numeric, 0)), 0)::numeric(20,3)::text,
    'tanks_change_unknown', count(*) filter (where t->>'net_change' is null),
    'adverse_movement_litres', coalesce(sum((t->>'adverse_movement')::numeric), 0)::numeric(20,3)::text,
    'recovery_litres', coalesce(sum((t->>'recovery')::numeric), 0)::numeric(20,3)::text,
    'throughput_litres', coalesce(sum((t->>'throughput_litres')::numeric), 0)::numeric(20,3)::text,
    'readings_usable', coalesce(sum((t->'observations'->>'usable')::int), 0),
    'readings_approximate', coalesce(sum((t->'observations'->>'approximate')::int), 0),
    'readings_not_comparable', coalesce(sum((t->'observations'->>'not_comparable')::int), 0),
    'readings_with_evidence', coalesce(sum((t->'observations'->>'with_evidence')::int), 0),
    'tank_days_without_reading', coalesce(sum((t->>'days_without_reading')::int), 0),
    'last_reading_at', max((t->'ending'->>'at')::timestamptz))
  from jsonb_array_elements(coalesce(_tanks, '[]'::jsonb)) t
$$;

-- The analysis for a set of stations and a range of business dates. Internal: callers resolve the stations first.
create function public.ops_tank_gaps(_stations uuid[], _from date, _to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare tk record; o record; base record; prev record; first_in record; _end date; out jsonb := '[]'::jsonb; series jsonb;
  _adv numeric; _rec numeric; _n_use int; _n_apx int; _n_bad int; _n_ev int; _d numeric; _usable boolean; _thr numeric; _adj numeric; _miss int; _net numeric; _state text; _basis text;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Choose a valid date range'; end if;
  for tk in select t.id, t.code, t.station_id, s.code as station_code, s.name as station_name, p.id as product_id, p.code as product_code, p.name as product_name
              from public.tanks t join public.stations s on s.id = t.station_id join public.fuel_products p on p.id = t.product_id
             where t.station_id = any(_stations) order by s.code, t.code loop
    _end := least(_to, public.ops_business_date(tk.station_id, now()));
    base := null; prev := null; first_in := null; series := '[]'::jsonb; _adv := 0; _rec := 0; _n_use := 0; _n_apx := 0; _n_bad := 0; _n_ev := 0;
    -- baseline: the last usable comparison before the period starts. Without one the starting gap is unknown, never zero.
    select x.* into base from public.ops_tank_observations(array[tk.id], _from - 1) x
     where x.validity in ('valid', 'estimated_allocation', 'cutoff_misaligned') order by x.taken_at desc, x.kind limit 1;
    if base.taken_at is not null then prev := base; end if;
    for o in select x.* from public.ops_tank_observations(array[tk.id], _to) x where x.business_date >= _from
              order by x.taken_at, case x.kind when 'shift_closing' then 0 when 'spot' then 1 else 2 end loop
      _usable := o.validity in ('valid', 'estimated_allocation', 'cutoff_misaligned'); _d := null;
      if _usable then
        if prev.taken_at is not null then
          _d := o.gap - prev.gap;
          if _d < 0 then _adv := _adv + _d; else _rec := _rec + _d; end if;
        end if;
        if first_in.taken_at is null then first_in := o; end if;
        prev := o; _n_use := _n_use + 1;
        if o.validity <> 'valid' then _n_apx := _n_apx + 1; end if;
        if o.verification = 'evidence_attached' then _n_ev := _n_ev + 1; end if;
      else
        _n_bad := _n_bad + 1;
      end if;
      series := series || jsonb_build_object('at', o.taken_at, 'business_date', o.business_date, 'kind', o.kind, 'reading_id', o.reading_id, 'shift_id', o.shift_id,
        'physical', o.physical::numeric(20,3)::text, 'book', o.book::numeric(20,3)::text, 'gap', o.gap::numeric(20,3)::text,
        'change', _d::numeric(20,3)::text, 'validity', o.validity, 'usable', _usable, 'verification', o.verification);
    end loop;
    select coalesce(-sum(m.quantity) filter (where m.movement_type = 'dispensing' or r.movement_type = 'dispensing'), 0),
           coalesce(sum(m.quantity) filter (where m.movement_type = 'adjustment' or r.movement_type = 'adjustment'), 0)
      into _thr, _adj from public.stock_movements m left join public.stock_movements r on r.id = m.reverses_movement_id
     where m.tank_id = tk.id and m.business_date between _from and _to;
    select count(*) into _miss from generate_series(_from, _end, interval '1 day') g
     where not exists (select 1 from jsonb_array_elements(series) e where (e->>'usable')::boolean and (e->>'business_date')::date = g::date);
    _net := case when base.taken_at is not null and prev.taken_at is not null then prev.gap - base.gap end;
    _state := case when prev.taken_at is null then 'unknown' when prev.business_date >= _end then 'current' else 'stale' end;
    _basis := case when base.taken_at is not null then 'reading_before_period' when first_in.taken_at is not null then 'first_reading_in_period' else 'none' end;
    out := out || jsonb_build_object(
      'tank_id', tk.id, 'code', tk.code, 'station_id', tk.station_id, 'station_code', tk.station_code, 'station_name', tk.station_name,
      'product_id', tk.product_id, 'product_code', tk.product_code, 'product_name', tk.product_name,
      'baseline', case when base.taken_at is not null then jsonb_build_object('gap', base.gap::numeric(20,3)::text, 'at', base.taken_at, 'business_date', base.business_date,
                    'kind', base.kind, 'shift_id', base.shift_id, 'validity', base.validity, 'verification', base.verification) end,
      'baseline_basis', _basis,
      'first_in_period', case when first_in.taken_at is not null then jsonb_build_object('gap', first_in.gap::numeric(20,3)::text, 'at', first_in.taken_at, 'business_date', first_in.business_date) end,
      'ending', case when prev.taken_at is not null then jsonb_build_object('gap', prev.gap::numeric(20,3)::text, 'at', prev.taken_at, 'business_date', prev.business_date,
                    'kind', prev.kind, 'shift_id', prev.shift_id, 'validity', prev.validity, 'verification', prev.verification,
                    'physical', prev.physical::numeric(20,3)::text, 'book', prev.book::numeric(20,3)::text) end,
      'outstanding_gap', prev.gap::numeric(20,3)::text, 'outstanding_state', _state,
      'days_since_reading', case when prev.taken_at is not null then _end - prev.business_date end,
      'net_change', _net::numeric(20,3)::text,
      'change_since_first_reading', case when base.taken_at is null and first_in.taken_at is not null then (prev.gap - first_in.gap)::numeric(20,3)::text end,
      'adverse_movement', _adv::numeric(20,3)::text, 'recovery', _rec::numeric(20,3)::text,
      'throughput_litres', _thr::numeric(20,3)::text,
      'net_change_pct_of_throughput', case when _net is not null and _thr > 0 then round(_net / _thr * 100, 3)::text end,
      'book_adjustments_litres', _adj::numeric(20,3)::text,
      'observations', jsonb_build_object('usable', _n_use, 'approximate', _n_apx, 'not_comparable', _n_bad, 'with_evidence', _n_ev),
      'days_without_reading', _miss,
      'series', series);
  end loop;
  return jsonb_build_object(
    'scope', jsonb_build_object('from', _from, 'to', _to, 'unit', 'L'),
    'tanks', out,
    'totals', public.ops_gap_totals(out),
    'by_station', (select coalesce(jsonb_agg(public.ops_gap_totals(q.ts) || jsonb_build_object('station_id', q.sid, 'station_code', q.code) order by q.code), '[]'::jsonb)
                     from (select t->>'station_id' sid, t->>'station_code' code, jsonb_agg(t) ts from jsonb_array_elements(out) t group by 1, 2) q),
    'by_product', (select coalesce(jsonb_agg(public.ops_gap_totals(q.ts) || jsonb_build_object('product_id', q.pid, 'product_code', q.code, 'product_name', q.name) order by q.code), '[]'::jsonb)
                     from (select t->>'product_id' pid, t->>'product_code' code, t->>'product_name' name, jsonb_agg(t) ts from jsonb_array_elements(out) t group by 1, 2, 3) q),
    'basis', 'Gap = physical stock minus book stock at the same moment, per tank, in litres. Outstanding gap is the gap at the last usable reading on or before the end date; it is a balance, so it is never added up across readings or shifts. Net change is the outstanding gap minus the gap at the last usable reading before the start date; when there is no such reading the change is unknown. Adverse movement and recovery add the steps between consecutive usable readings. Percentages divide the net change by the litres dispensed from the tank in the period. Readings are entered by station staff unless marked otherwise. A gap is a difference to explain (readings, calibration, deliveries, timing, temperature); it is not a finding of loss or theft.');
end $$;

create function public.tank_gap_analysis(_org uuid, _from date, _to date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ids uuid[];
begin
  ids := public.ops_scope(_org, array['inventory.view', 'operations.view', 'assurance.view'], _entity, _station);
  return public.ops_tank_gaps(ids, _from, _to);
end $$;

-- The earlier window analysis treated a missing starting gap as zero. A missing start is unknown.
create or replace function public.tank_variance_analysis(_org uuid, _as_of date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ids uuid[];
begin
  ids := public.ops_scope(_org, array['inventory.view', 'operations.view', 'assurance.view'], _entity, _station);
  return (select coalesce(jsonb_agg(jsonb_build_object('tank_id', t->>'tank_id', 'code', t->>'code', 'station_code', t->>'station_code', 'product_code', t->>'product_code',
            'as_of', _as_of, 'gap_now', t->>'outstanding_gap', 'gap_date', t->'ending'->>'business_date', 'state', t->>'outstanding_state',
            'windows', (select jsonb_agg(jsonb_build_object('days', d.days, 'change_litres', w.t->>'net_change',
                          'baseline', case when w.t->>'net_change' is null then 'unknown: no usable reading before the window' else 'gap at the last usable reading before the window' end,
                          'throughput_litres', w.t->>'throughput_litres', 'pct_of_throughput', w.t->>'net_change_pct_of_throughput') order by d.days)
                          from (values (1), (7), (30)) d(days)
                          cross join lateral (select x as t from jsonb_array_elements(public.ops_tank_gaps(array[(t->>'station_id')::uuid], _as_of - d.days + 1, _as_of)->'tanks') x where x->>'tank_id' = t->>'tank_id') w))
            order by t->>'station_code', t->>'code'), '[]'::jsonb)
          from jsonb_array_elements(public.ops_tank_gaps(ids, _as_of, _as_of)->'tanks') t);
end $$;

-- ============ OPERATIONS DASHBOARD ============
-- Litres come from stations where the caller may see operations; sales figures only from stations where the caller
-- may see sales; cash figures only from stations where the caller may see cash. Fuel stock is reported as a balance.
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
          'gross_litres', coalesce(sum((result->'totals'->>'gross_litres')::numeric) filter (where p_ok), 0)::numeric(20,3)::text,
          'non_sale_litres', coalesce(sum((result->'totals'->>'non_sale_litres')::numeric) filter (where p_ok), 0)::numeric(20,3)::text,
          'saleable_litres', coalesce(sum((result->'totals'->>'saleable_litres')::numeric) filter (where p_ok), 0)::numeric(20,3)::text,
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

-- ============ EXISTING CASES: keep the original figure, bring the current figure in line (finding 4) ============
-- Deterministic and auditable: every existing case keeps the figure it was opened with as its original figure; every
-- case raised by a shift comparison is compared with that shift's current reconciliation run and gets one history
-- entry saying what was found. Nothing is deleted and nothing is closed.
alter table public.discrepancy_cases disable trigger discrepancy_cases_guard;
update public.discrepancy_cases set original_amount = amount, original_litres = litres, original_severity = severity, current_checked_at = opened_at where original_severity is null;
alter table public.discrepancy_cases enable trigger discrepancy_cases_guard;
do $$
declare c public.discrepancy_cases; sh public.shifts; s public.stations; run public.reconciliation_runs; rr public.reconciliation_results; _src text; _tank uuid; _state text;
begin
  for c in select * from public.discrepancy_cases x where x.source_type = 'shift' and x.case_type in ('cash_variance', 'sales_gap', 'fiscal_mismatch', 'fuel_variance') and x.current_run_id is null order by x.opened_at loop
    select * into sh from public.shifts where id = c.source_id;
    continue when not found;
    select * into s from public.stations where id = c.station_id;
    select * into run from public.reconciliation_runs r where r.shift_id = sh.id and r.is_current;
    continue when not found;
    _src := case c.case_type when 'cash_variance' then 'cash' when 'sales_gap' then 'tender_allocation' when 'fiscal_mismatch' then 'fiscal' else 'fuel_stock' end;
    _tank := case when c.case_type = 'fuel_variance' then nullif(split_part(c.source_key, ':tank:', 2), '')::uuid end;
    select * into rr from public.reconciliation_results x where x.run_id = run.id and x.source = _src and x.tank_id is not distinct from _tank;
    _state := case when rr.id is null or rr.status in ('unavailable', 'pending_verification') then 'unavailable'
                   when rr.status in ('unresolved_discrepancy', 'critical_exception') then 'discrepancy' else 'within' end;
    if sh.status = 'correction_requested' or run.report_version <> sh.report_version then
      perform public.ops_cases_stale(sh.id, 'Recorded by the Phase 2 hardening correction: the report this case comes from is being corrected, so its figures are not current.');
    else
      perform public.ops_case_sync(s, sh, c.case_type, c.source_key, c.title, c.summary, _state, case when rr.status = 'critical_exception' then 'critical' else c.severity end,
        case when c.case_type = 'fuel_variance' then null else rr.variance end, case when c.case_type = 'fuel_variance' then rr.variance end, run.id, run.run_version, coalesce(rr.verification, 'unavailable'));
    end if;
  end loop;
end $$;

-- ============ PRIVILEGES ============
revoke execute on function public.ops_tank_observations(uuid[], date), public.ops_gap_totals(jsonb), public.ops_tank_gaps(uuid[], date, date),
  public.tank_gap_analysis(uuid, date, date, uuid, uuid) from public, anon, authenticated;
grant execute on function public.tank_gap_analysis(uuid, date, date, uuid, uuid) to authenticated, service_role;
