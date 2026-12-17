-- Phase 2 corrections found by the acceptance tests.
-- 1. A reopening request is matched by sequence, not by a strictly later timestamp.
-- 2. The latest tank gap is the one from the shift that opened last, not the run calculated last.

create or replace function public.approve_shift_reopen(_shift uuid, _reason text) returns void
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations; a uuid := public.ops_actor(); req public.approvals;
begin
  select * into sh from public.shifts where id = _shift for update;
  s := public.ops_station(sh.station_id, array['operations.approve']);
  if sh.status = 'locked' then raise exception 'A locked report cannot be reopened; record an approved adjustment instead'; end if;
  if sh.status <> 'approved' then raise exception 'Only an approved report can be reopened'; end if;
  select * into req from public.approvals x where x.subject_type = 'shift' and x.subject_id = sh.id and x.action = 'reopen_requested' and x.created_at >= sh.approved_at
     and not exists (select 1 from public.approvals y where y.subject_type = 'shift' and y.subject_id = sh.id and y.action = 'reopened' and y.created_at >= x.created_at)
   order by x.created_at desc limit 1;
  if not found then raise exception 'There is no reopening request for this report'; end if;
  if req.actor_id = a then raise exception 'You cannot approve your own reopening request'; end if;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
  values (sh.organization_id, sh.legal_entity_id, sh.station_id, 'shift', sh.id, 'reopened', a, coalesce(nullif(btrim(_reason), ''), req.reason));
  perform public.ops_reopen(sh, req.reason);
end $$;

create or replace function public.fuel_overview(_org uuid, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ids uuid[];
begin
  ids := public.ops_scope(_org, array['operations.view', 'inventory.view', 'pumps.view'], _entity, _station);
  return jsonb_build_object(
    'tanks', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'station_id', t.station_id, 'station_code', s.code, 'station_name', s.name, 'code', t.code, 'name', t.name,
        'product_id', t.product_id, 'product_code', p.code, 'product_name', p.name, 'capacity_litres', t.capacity_litres::text, 'safe_capacity_litres', t.safe_capacity_litres::text,
        'min_reserve_litres', t.min_reserve_litres::text, 'measurement_method', t.measurement_method, 'status', t.status,
        'book_litres', coalesce(b.quantity, 0)::text, 'has_movements', coalesce(b.movement_count, 0) > 0, 'below_reserve', coalesce(b.quantity, 0) < t.min_reserve_litres,
        'ullage_litres', (t.safe_capacity_litres - coalesce(b.quantity, 0))::text,
        'last_physical', (select jsonb_build_object('volume_litres', r.volume_litres::text, 'taken_at', r.taken_at, 'kind', r.kind, 'provenance', r.provenance, 'method', r.method)
                            from public.tank_readings r where r.tank_id = t.id order by r.taken_at desc limit 1),
        'last_variance', (select jsonb_build_object('variance', rr.variance::numeric(20,3)::text, 'status', rr.status, 'business_date', run.business_date)
                            from public.reconciliation_results rr join public.reconciliation_runs run on run.id = rr.run_id join public.shifts shf on shf.id = run.shift_id
                           where rr.tank_id = t.id and rr.source = 'fuel_stock' and run.is_current order by run.business_date desc, shf.opened_at desc limit 1),
        'chart', (select jsonb_build_object('id', c.id, 'version', c.version, 'points', (select count(*) from public.tank_calibration_points x where x.chart_id = c.id))
                    from public.tank_calibration_charts c where c.tank_id = t.id and c.status = 'approved'),
        'draft_charts', (select count(*) from public.tank_calibration_charts c where c.tank_id = t.id and c.status = 'draft'),
        'nozzles', (select coalesce(jsonb_agg(n.code order by n.code), '[]'::jsonb) from public.nozzle_tank_assignments a join public.nozzles n on n.id = a.nozzle_id where a.tank_id = t.id and a.effective_to is null)
      ) order by s.code, t.code), '[]'::jsonb)
      from public.tanks t join public.stations s on s.id = t.station_id join public.fuel_products p on p.id = t.product_id
      left join public.tank_book_balances b on b.tank_id = t.id where t.station_id = any(ids)),
    'nozzles', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'station_id', n.station_id, 'station_code', s.code, 'pump_id', n.pump_id, 'pump_code', pu.code, 'code', n.code,
        'product_id', n.product_id, 'product_code', p.code, 'product_name', p.name, 'meter_identifier', n.meter_identifier, 'meter_decimals', n.meter_decimals,
        'rollover_modulus', n.rollover_modulus::text, 'status', n.status,
        'current_reading', cr.reading::text, 'reading_source', cr.source, 'reading_at', cr.at,
        'price', (select jsonb_build_object('id', fp.id, 'price_per_litre', fp.price_per_litre::text, 'effective_from', fp.effective_from, 'compliance_status', fp.compliance_status)
                    from public.fuel_prices fp where fp.station_id = n.station_id and fp.product_id = n.product_id and fp.effective_from <= now() and (fp.effective_to is null or fp.effective_to > now())),
        'tanks', (select coalesce(jsonb_agg(jsonb_build_object('tank_id', a.tank_id, 'code', t.code, 'allocation_pct', a.allocation_pct::text) order by t.code), '[]'::jsonb)
                    from public.nozzle_tank_assignments a join public.tanks t on t.id = a.tank_id where a.nozzle_id = n.id and a.effective_to is null),
        'open_shift_id', (select sn.shift_id from public.shift_nozzles sn where sn.nozzle_id = n.id and sn.is_active)
      ) order by s.code, pu.code, n.code), '[]'::jsonb)
      from public.nozzles n join public.stations s on s.id = n.station_id join public.pumps pu on pu.id = n.pump_id join public.fuel_products p on p.id = n.product_id
      left join lateral public.nozzle_current_reading(n.id) cr on true where n.station_id = any(ids)),
    'products', (select coalesce(jsonb_agg(x order by x->>'product_code'), '[]'::jsonb) from (
        select jsonb_build_object('product_id', p.id, 'product_code', p.code, 'product_name', p.name, 'tank_count', count(*), 'book_litres', sum(coalesce(b.quantity, 0))::numeric(20,3)::text,
                 'capacity_litres', sum(t.capacity_litres)::numeric(20,3)::text, 'safe_capacity_litres', sum(t.safe_capacity_litres)::numeric(20,3)::text) x
          from public.tanks t join public.fuel_products p on p.id = t.product_id left join public.tank_book_balances b on b.tank_id = t.id
         where t.station_id = any(ids) and t.status = 'active' group by p.id, p.code, p.name) q),
    'in_transit', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
        select jsonb_build_object('product_code', p.code, 'product_name', p.name, 'litres', sum(x.dispatched_litres - x.received_litres)::numeric(20,3)::text, 'transfers', count(*)) x
          from public.stock_transfers x join public.fuel_products p on p.id = x.product_id
         where x.status = 'in_transit' and (x.station_id = any(ids) or x.to_station_id = any(ids)) group by p.code, p.name) q),
    'valuation', 'Stock value is not shown: costing is part of Phase 3 and no cost is guessed.');
end $$;

create or replace function public.tank_variance_analysis(_org uuid, _as_of date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ids uuid[];
begin
  ids := public.ops_scope(_org, array['inventory.view', 'operations.view'], _entity, _station);
  return (select coalesce(jsonb_agg(x order by x->>'station_code', x->>'code'), '[]'::jsonb) from (
    select jsonb_build_object('tank_id', t.id, 'code', t.code, 'station_code', s.code, 'product_code', p.code,
      'as_of', _as_of, 'gap_now', lv.v0::numeric(20,3)::text, 'gap_date', lv.d0,
      'windows', (select jsonb_agg(jsonb_build_object('days', w.days,
          'change_litres', case when lv.v0 is not null then (lv.v0 - coalesce(w.v_then, 0))::numeric(20,3)::text end,
          'baseline', case when w.v_then is null then 'first reading in the period' else 'gap ' || w.days || ' day(s) earlier' end,
          'throughput_litres', w.thr::numeric(20,3)::text,
          'pct_of_throughput', case when lv.v0 is not null and w.thr > 0 then round((lv.v0 - coalesce(w.v_then, 0)) / w.thr * 100, 3)::text end) order by w.days)
        from (select d.days,
                (select rr.variance from public.reconciliation_results rr join public.reconciliation_runs run on run.id = rr.run_id join public.shifts shf on shf.id = run.shift_id
                  where rr.tank_id = t.id and rr.source = 'fuel_stock' and run.is_current and run.business_date <= _as_of - d.days order by run.business_date desc, shf.opened_at desc limit 1) v_then,
                (select coalesce(-sum(m.quantity), 0) from public.stock_movements m left join public.stock_movements o on o.id = m.reverses_movement_id
                  where m.tank_id = t.id and m.business_date > _as_of - d.days and m.business_date <= _as_of and (m.movement_type = 'dispensing' or o.movement_type = 'dispensing')) thr
              from (values (1), (7), (30)) d(days)) w)) x
      from public.tanks t join public.stations s on s.id = t.station_id join public.fuel_products p on p.id = t.product_id
      left join lateral (select rr.variance v0, run.business_date d0 from public.reconciliation_results rr join public.reconciliation_runs run on run.id = rr.run_id join public.shifts shf on shf.id = run.shift_id
                          where rr.tank_id = t.id and rr.source = 'fuel_stock' and run.is_current and run.business_date <= _as_of order by run.business_date desc, shf.opened_at desc limit 1) lv on true
     where t.station_id = any(ids)) q);
end $$;

