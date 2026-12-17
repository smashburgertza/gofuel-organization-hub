-- Phase 2 (5 of 5): private evidence storage rules and a fictional operational scenario for the demonstration organization.

-- ============ EVIDENCE FILES: private bucket "evidence", path <organization>/<station>/<file> ============
create function public.evidence_station(_name text) returns uuid
language sql stable security definer set search_path = public as $$
  select s.id from public.stations s
  where split_part(_name, '/', 2) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    and s.id = split_part(_name, '/', 2)::uuid and s.organization_id::text = split_part(_name, '/', 1)
$$;
revoke execute on function public.evidence_station(text) from public, anon;
grant execute on function public.evidence_station(text) to authenticated, service_role;

create policy "evidence_read_own_stations" on storage.objects for select to authenticated
  using (bucket_id = 'evidence' and public.evidence_station(name) in (select public.perm_any_station_ids(array['operations.view', 'inventory.view', 'assurance.view', 'cash.view', 'sales.view'])));
create policy "evidence_upload_own_stations" on storage.objects for insert to authenticated
  with check (bucket_id = 'evidence' and public.evidence_station(name) in (select public.perm_any_station_ids(array['operations.update', 'inventory.create', 'cash.create', 'pumps.create', 'assurance.update'])));

-- ============ DEMONSTRATION SCENARIO (fictional; operational records only, nothing is posted to the ledger) ============
create function public.seed_demo_operations() returns void
language plpgsql security definer set search_path = public as $$
declare
  _st uuid := 'd0000000-0000-4000-8000-000000000011';   -- Mikocheni
  _pms uuid := 'd0000000-0000-4000-8000-000000000021'; _ago uuid := 'd0000000-0000-4000-8000-000000000022';
  _mgr text := 'd0000000-0000-4000-8000-0000000000a1'; _sup text := 'd0000000-0000-4000-8000-0000000000a2';
  tp uuid; ta uuid; p1 uuid; p2 uuid; n1a uuid; n1b uuid; n2a uuid; n2b uuid; ch uuid; x uuid; sh uuid; tpl uuid; i int;
  nz uuid[]; rd numeric[];
begin
  if exists (select 1 from public.tanks where station_id = _st) then return; end if;
  perform set_config('app.seed_mode', 'demo', true), set_config('app.audit_source', 'demo_seed', true), set_config('app.seed_actor', _sup, true);

  perform public.save_station_settings(_st, '{"standard_float":200000,"fuel_variance_abs_litres":30,"fuel_variance_pct":0.5,"cash_variance_abs":5000,"sales_gap_abs":5000,"delivery_variance_abs_litres":50,"critical_multiplier":5,"case_response_hours":48}'::jsonb);
  tpl := public.save_shift_template(_st, null, 'Day', '06:00', '18:00');
  tp := public.save_tank(_st, null, _pms, 'TK-PMS', 'Petrol tank', 45000, 42000, 3000, 'manual_dip');
  ta := public.save_tank(_st, null, _ago, 'TK-AGO', 'Diesel tank', 40000, 37000, 3000, 'volume_entry');
  p1 := public.save_pump(_st, null, 'P1', 'Pump 1'); p2 := public.save_pump(_st, null, 'P2', 'Pump 2');
  n1a := public.save_nozzle(_st, null, p1, _pms, 'P1-A', 'M-1001', 3, 1000000);
  n1b := public.save_nozzle(_st, null, p1, _ago, 'P1-B', 'M-1002', 3, 1000000);
  n2a := public.save_nozzle(_st, null, p2, _pms, 'P2-A', 'M-2001', 3, 1000000);
  n2b := public.save_nozzle(_st, null, p2, _ago, 'P2-B', 'M-2002', 3, 1000000);
  perform public.set_nozzle_tanks(n1a, jsonb_build_array(jsonb_build_object('tank_id', tp)), '2026-12-01 00:00+03');
  perform public.set_nozzle_tanks(n2a, jsonb_build_array(jsonb_build_object('tank_id', tp)), '2026-12-01 00:00+03');
  perform public.set_nozzle_tanks(n1b, jsonb_build_array(jsonb_build_object('tank_id', ta)), '2026-12-01 00:00+03');
  perform public.set_nozzle_tanks(n2b, jsonb_build_array(jsonb_build_object('tank_id', ta)), '2026-12-01 00:00+03');
  perform public.set_fuel_price(_st, _pms, 2950, '2026-12-01 00:00+03', 'Demonstration price', 'Fictional');
  perform public.set_fuel_price(_st, _ago, 2880, '2026-12-01 00:00+03', 'Demonstration price', 'Fictional');

  -- entered by the demonstration manager, approved by the demonstration supervisor
  perform set_config('app.seed_actor', _mgr, true);
  ch := public.save_calibration_chart(tp, '[{"height_mm":0,"volume_litres":0},{"height_mm":500,"volume_litres":9000},{"height_mm":1000,"volume_litres":20000},{"height_mm":1500,"volume_litres":31000},{"height_mm":2000,"volume_litres":40000},{"height_mm":2300,"volume_litres":45000}]'::jsonb, 'Fictional calibration certificate DEMO-CAL-01');
  perform set_config('app.seed_actor', _sup, true);
  perform public.decide_calibration_chart(ch, true);
  nz := array[n1a, n1b, n2a, n2b]; rd := array[125000.000, 98000.000, 87500.000, 64000.000];
  for i in 1..4 loop
    perform set_config('app.seed_actor', _mgr, true);
    x := public.record_meter_event(nz[i], 'opening', '2026-12-13 20:00+03', null, rd[i], 'Meter reading when operations recording started', 'demo-open-' || i);
    perform set_config('app.seed_actor', _sup, true);
    perform public.decide_meter_event(x, true);
  end loop;
  perform set_config('app.seed_actor', _mgr, true);
  x := public.request_stock_adjustment(tp, 'opening_balance', 24400, 'Opening stock by dip when operations recording started', '2026-12-13 20:00+03', 'demo-ob-pms');
  perform set_config('app.seed_actor', _sup, true); perform public.decide_stock_adjustment(x, true);
  perform set_config('app.seed_actor', _mgr, true);
  x := public.request_stock_adjustment(ta, 'opening_balance', 18000, 'Opening stock when operations recording started', '2026-12-13 20:00+03', 'demo-ob-ago');
  perform set_config('app.seed_actor', _sup, true); perform public.decide_stock_adjustment(x, true);

  -- ---- 14 December: reconciled within tolerance, approved, day locked
  perform set_config('app.seed_actor', _mgr, true);
  sh := public.open_shift(_st, '2026-12-14', 'Day', tpl,
    jsonb_build_array(jsonb_build_object('nozzle_id', n1a), jsonb_build_object('nozzle_id', n1b), jsonb_build_object('nozzle_id', n2a), jsonb_build_object('nozzle_id', n2b)),
    jsonb_build_array(jsonb_build_object('tank_id', tp, 'dip_mm', 1200), jsonb_build_object('tank_id', ta, 'volume_litres', 18000)),
    200000, null, '[{"person_name":"Demo Supervisor","duty":"supervisor"},{"person_name":"Demo Attendant 1"},{"person_name":"Demo Attendant 2"},{"person_name":"Demo Cashier","duty":"cashier"}]'::jsonb,
    null, 'demo-shift-1214', '2026-12-14 06:00+03');
  perform public.record_non_sale(sh, n1a, 'test_returned', 20, 'Routine meter accuracy test', 'Demo Supervisor', tp, '2026-12-14 09:00+03', 'ns-1');
  perform public.record_pump_reading(sh, n1a, 'closing', 127100.000, '2026-12-14 18:00+03');
  perform public.record_pump_reading(sh, n1b, 'closing', 99600.000, '2026-12-14 18:00+03');
  perform public.record_pump_reading(sh, n2a, 'closing', 89250.500, '2026-12-14 18:00+03');
  perform public.record_pump_reading(sh, n2b, 'closing', 65320.250, '2026-12-14 18:00+03');
  perform public.record_shift_tank_reading(sh, tp, '{"dip_mm":1025,"taken_at":"2026-12-14 18:05+03"}'::jsonb);
  perform public.record_shift_tank_reading(sh, ta, '{"volume_litres":15075,"taken_at":"2026-12-14 18:05+03"}'::jsonb);
  perform public.record_shift_money(sh, 'sale_cash', 12500000, '{}'::jsonb, 'm1');
  perform public.record_shift_money(sh, 'sale_mobile_money', 4210295, '{"reference":"Fictional mobile money batch 1214"}'::jsonb, 'm2');
  perform public.record_shift_money(sh, 'sale_card', 1000000, '{"reference":"Fictional card batch 1214"}'::jsonb, 'm3');
  perform public.record_shift_money(sh, 'sale_credit', 2000000, '{"counterparty":"Demo Logistics Ltd","note":"Fictional customer"}'::jsonb, 'm4');
  perform public.record_shift_money(sh, 'debtor_collection_cash', 300000, '{"counterparty":"Demo Logistics Ltd"}'::jsonb, 'm5');
  perform public.record_shift_money(sh, 'cash_expense', 85000, '{"note":"Forecourt cleaning supplies","authorized_by_name":"Demo Supervisor"}'::jsonb, 'm6');
  perform public.record_shift_money(sh, 'cash_deposit', 12000000, '{"reference":"Fictional deposit slip 1214"}'::jsonb, 'm7');
  perform public.set_shift_closing(sh, 913000, null, null, 'Small differences within the station tolerance.');
  perform public.shift_submit(sh);
  perform set_config('app.seed_actor', _sup, true);
  perform public.shift_review(sh, 'approve', 'Within tolerance');
  update public.shifts set submitted_at = '2026-12-14 18:30+03', approved_at = '2026-12-14 20:00+03', reviewed_at = '2026-12-14 20:00+03', is_late = false where id = sh;
  perform public.daily_report_approve(_st, '2026-12-14');

  -- ---- 15 December: a delivery, a diesel variance and a cash shortage; submitted and waiting for review
  perform set_config('app.seed_actor', _mgr, true);
  sh := public.open_shift(_st, '2026-12-15', 'Day', tpl,
    jsonb_build_array(jsonb_build_object('nozzle_id', n1a), jsonb_build_object('nozzle_id', n1b), jsonb_build_object('nozzle_id', n2a), jsonb_build_object('nozzle_id', n2b)),
    jsonb_build_array(jsonb_build_object('tank_id', tp, 'dip_mm', 1025), jsonb_build_object('tank_id', ta, 'volume_litres', 15075)),
    200000, null, '[{"person_name":"Demo Supervisor","duty":"supervisor"},{"person_name":"Demo Attendant 1"},{"person_name":"Demo Attendant 3"},{"person_name":"Demo Cashier","duty":"cashier"}]'::jsonb,
    null, 'demo-shift-1215', '2026-12-15 06:00+03');
  x := public.record_delivery(tp, '{"delivery_note_number":"DEMO-DN-0458","supplier_name":"Fictional Depot Ltd","supplier_reference":"Fictional order 77","declared_litres":15000,"ordered_litres":15000,"tanker_registration":"T 000 DEM","driver_name":"Demo Driver","started_at":"2026-12-15 10:00+03","finished_at":"2026-12-15 10:40+03","before":{"dip_mm":955,"taken_at":"2026-12-15 09:50+03"},"after":{"dip_mm":1650,"taken_at":"2026-12-15 10:55+03"},"dispensed_during_litres":310}'::jsonb, 'demo-del-0458');
  perform public.record_non_sale(sh, n1b, 'internal_use', 15, 'Station generator', 'Demo Supervisor', null, '2026-12-15 13:00+03', 'ns-1');
  perform public.record_pump_reading(sh, n1a, 'closing', 129400.000, '2026-12-15 18:00+03');
  perform public.record_pump_reading(sh, n1b, 'closing', 101100.000, '2026-12-15 18:00+03');
  perform public.record_pump_reading(sh, n2a, 'closing', 91150.500, '2026-12-15 18:00+03');
  perform public.record_pump_reading(sh, n2b, 'closing', 66720.250, '2026-12-15 18:00+03');
  perform public.record_shift_tank_reading(sh, tp, '{"dip_mm":1520,"taken_at":"2026-12-15 18:05+03"}'::jsonb);
  perform public.record_shift_tank_reading(sh, ta, '{"volume_litres":12100,"taken_at":"2026-12-15 18:05+03"}'::jsonb);
  perform public.record_shift_money(sh, 'sale_cash', 13000000, '{}'::jsonb, 'm1');
  perform public.record_shift_money(sh, 'sale_mobile_money', 5198800, '{"reference":"Fictional mobile money batch 1215"}'::jsonb, 'm2');
  perform public.record_shift_money(sh, 'sale_credit', 2500000, '{"counterparty":"Demo Logistics Ltd","note":"Fictional customer"}'::jsonb, 'm3');
  perform public.record_shift_money(sh, 'cash_expense', 60000, '{"note":"Generator service","authorized_by_name":"Demo Supervisor"}'::jsonb, 'm4');
  perform public.record_shift_money(sh, 'cash_deposit', 12900000, '{"reference":"Fictional deposit slip 1215"}'::jsonb, 'm5');
  perform public.set_shift_closing(sh, 215000, 20698800, 'Z-DEMO-0152', 'Cash counted twice and is short. Diesel dip was taken soon after heavy dispensing; a second dip is requested for the morning.');
  perform public.shift_submit(sh);
  update public.shifts set submitted_at = '2026-12-15 18:40+03', is_late = false where id = sh;
  perform set_config('app.seed_actor', _sup, true);
  perform public.decide_delivery(x, true, 'Measured and declared agree');

  -- ---- 16 December: a shift still open
  perform set_config('app.seed_actor', _mgr, true);
  sh := public.open_shift(_st, '2026-12-16', 'Day', tpl,
    jsonb_build_array(jsonb_build_object('nozzle_id', n1a), jsonb_build_object('nozzle_id', n1b), jsonb_build_object('nozzle_id', n2a), jsonb_build_object('nozzle_id', n2b)),
    jsonb_build_array(jsonb_build_object('tank_id', tp, 'dip_mm', 1520), jsonb_build_object('tank_id', ta, 'volume_litres', 12100)),
    200000, null, '[{"person_name":"Demo Supervisor","duty":"supervisor"},{"person_name":"Demo Attendant 2"},{"person_name":"Demo Cashier","duty":"cashier"}]'::jsonb,
    'Fictional demonstration shift left open to show work in progress.', 'demo-shift-1216', '2026-12-16 06:00+03');
  perform public.record_shift_money(sh, 'sale_cash', 4200000, '{"note":"Mid-shift cash collection"}'::jsonb, 'm1');
  perform set_config('app.seed_mode', '', true), set_config('app.seed_actor', '', true), set_config('app.audit_source', '', true);
end $$;
revoke execute on function public.seed_demo_operations() from public, anon, authenticated;

select public.seed_demo_operations();
