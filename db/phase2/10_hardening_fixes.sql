-- Phase 2 hardening (4 of 4): corrections found while testing parts 1 to 3.

-- The per-tank gap analysis failed for a tank with no usable reading before the period. Same rules, corrected.
create or replace function public.ops_tank_gaps(_stations uuid[], _from date, _to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare tk record; o record; bj jsonb; pj jsonb; fj jsonb; bgap numeric; pgap numeric; fgap numeric; pdate date; oj jsonb; _end date; out jsonb := '[]'::jsonb; series jsonb;
  _adv numeric; _rec numeric; _n_use int; _n_apx int; _n_bad int; _n_ev int; _d numeric; _usable boolean; _thr numeric; _adj numeric; _miss int; _net numeric; _state text; _basis text;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Choose a valid date range'; end if;
  for tk in select t.id, t.code, t.station_id, s.code as station_code, s.name as station_name, p.id as product_id, p.code as product_code, p.name as product_name
              from public.tanks t join public.stations s on s.id = t.station_id join public.fuel_products p on p.id = t.product_id
             where t.station_id = any(_stations) order by s.code, t.code loop
    _end := least(_to, public.ops_business_date(tk.station_id, now()));
    bj := null; pj := null; fj := null; bgap := null; pgap := null; fgap := null; pdate := null; series := '[]'::jsonb; _adv := 0; _rec := 0; _n_use := 0; _n_apx := 0; _n_bad := 0; _n_ev := 0;
    -- baseline: the last usable comparison before the period starts. Without one the starting gap is unknown, never zero.
    select jsonb_build_object('gap', x.gap::numeric(20,3)::text, 'at', x.taken_at, 'business_date', x.business_date, 'kind', x.kind, 'shift_id', x.shift_id,
             'validity', x.validity, 'verification', x.verification, 'physical', x.physical::numeric(20,3)::text, 'book', x.book::numeric(20,3)::text), x.gap, x.business_date
      into bj, bgap, pdate from public.ops_tank_observations(array[tk.id], _from - 1) x
     where x.validity in ('valid', 'estimated_allocation', 'cutoff_misaligned') order by x.taken_at desc, x.kind limit 1;
    pj := bj; pgap := bgap;
    for o in select x.* from public.ops_tank_observations(array[tk.id], _to) x where x.business_date >= _from
              order by x.taken_at, case x.kind when 'shift_closing' then 0 when 'spot' then 1 else 2 end loop
      _usable := o.validity in ('valid', 'estimated_allocation', 'cutoff_misaligned'); _d := null;
      if _usable then
        oj := jsonb_build_object('gap', o.gap::numeric(20,3)::text, 'at', o.taken_at, 'business_date', o.business_date, 'kind', o.kind, 'shift_id', o.shift_id,
          'validity', o.validity, 'verification', o.verification, 'physical', o.physical::numeric(20,3)::text, 'book', o.book::numeric(20,3)::text);
        if pj is not null then
          _d := o.gap - pgap;
          if _d < 0 then _adv := _adv + _d; else _rec := _rec + _d; end if;
        end if;
        if fj is null then fj := oj; fgap := o.gap; end if;
        pj := oj; pgap := o.gap; pdate := o.business_date; _n_use := _n_use + 1;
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
    _net := case when bj is not null then pgap - bgap end;
    _state := case when pj is null then 'unknown' when pdate >= _end then 'current' else 'stale' end;
    _basis := case when bj is not null then 'reading_before_period' when fj is not null then 'first_reading_in_period' else 'none' end;
    out := out || jsonb_build_object(
      'tank_id', tk.id, 'code', tk.code, 'station_id', tk.station_id, 'station_code', tk.station_code, 'station_name', tk.station_name,
      'product_id', tk.product_id, 'product_code', tk.product_code, 'product_name', tk.product_name,
      'baseline', bj, 'baseline_basis', _basis, 'first_in_period', fj, 'ending', pj,
      'outstanding_gap', pgap::numeric(20,3)::text, 'outstanding_state', _state,
      'days_since_reading', _end - pdate,
      'net_change', _net::numeric(20,3)::text,
      'change_since_first_reading', case when bj is null and fj is not null then (pgap - fgap)::numeric(20,3)::text end,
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


create index shift_nozzle_tanks_nozzle_fk_idx on public.shift_nozzle_tanks (station_id, product_id, nozzle_id);
create index shift_nozzle_tanks_tank_fk_idx on public.shift_nozzle_tanks (station_id, product_id, tank_id);
