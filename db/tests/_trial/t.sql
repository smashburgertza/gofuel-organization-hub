-- Phase 3 test harness: posting of operational records, stock costing and financial statements.
-- Run (database owner):  select app_tests.phase3_accounting();
-- Builds isolated fixtures (two organizations, one legal entity with two stations, people with owner, finance manager,
-- accountant, station manager, regional manager and viewer grants), creates every operational record through the real
-- Phase 2 functions, runs every check as the real `authenticated` role with that person's identity, then ALWAYS raises
-- 'TEST_RESULTS {json}', so everything is rolled back. A check passes only on the exact expected value or message.

create or replace function app_tests.p3_post(_uid uuid, _event uuid, _input jsonb default '{}'::jsonb) returns text language sql as $fn$
  select app_tests.run_as(_uid, format($q$select (public.post_operational_event(%L, %L::jsonb)->>'status') || '/' || (public.post_operational_event(%L, %L::jsonb)->>'already_posted')$q$, _event, _input, _event, _input))
$fn$;
create or replace function app_tests.p3_bal(_entity uuid, _code text) returns text language sql stable as $fn$
  select coalesce(sum(l.debit - l.credit), 0)::numeric(20,2)::text from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id
   where l.legal_entity_id = _entity and a.code = _code
$fn$;
create or replace function app_tests.p3_journal(_event uuid) returns text language sql stable as $fn$
  select string_agg(a.code || case when l.debit > 0 then ' D ' || l.debit else ' C ' || l.credit end, ', ' order by l.line_no)
    from public.pending_posting_events e join public.journal_lines l on l.journal_entry_id = e.journal_entry_id join public.chart_of_accounts a on a.id = l.account_id
   where e.id = _event
$fn$;
create or replace function app_tests.p3_cost(_station uuid, _product uuid) returns text language sql stable as $fn$
  select coalesce((select b.quantity::text || '/' || b.value::text from public.inventory_cost_balances b where b.station_id = _station and b.product_id = _product), 'none')
$fn$;

create or replace function app_tests.phase3_accounting() returns void language plpgsql as $fn$
declare
  r jsonb := '[]'::jsonb;
  uA uuid := 'f3000000-0000-4000-8000-000000000001';   -- owner of organization A
  uFin uuid := 'f3000000-0000-4000-8000-000000000002'; -- finance manager, legal entity A1
  uAcc uuid := 'f3000000-0000-4000-8000-000000000003'; -- accountant, legal entity A1
  uMgr uuid := 'f3000000-0000-4000-8000-000000000004'; -- station manager, station S1
  uSup uuid := 'f3000000-0000-4000-8000-000000000005'; -- regional manager, legal entity A1
  uView uuid := 'f3000000-0000-4000-8000-000000000006';-- viewer, organization A
  uB uuid := 'f3000000-0000-4000-8000-000000000007';   -- owner of organization B
  demo uuid := 'd0000000-0000-4000-8000-000000000001';
  orgA uuid; orgB uuid; ent uuid; entB uuid; s1 uuid; s2 uuid; pA uuid; T1 uuid; T2 uuid; P1 uuid; N1 uuid;
  tok text; x text; y text; pass int; fail int; t0 timestamptz := now(); tz text := 'Africa/Dar_es_Salaam'; bd1 date; today date;
  adj uuid; d1 uuid; sh1 uuid; sh2 uuid; tr uuid; gain uuid; loss uuid;
  eOB uuid; eDel uuid; eSales uuid; eCash uuid; eNs uuid; eTr uuid; eLoss uuid; eGain uuid; eSales2 uuid; eCash2 uuid;
  j0 int; jA int; acc uuid; nostart text := 'ERR: Set the date from which operational records are posted to the ledger';
begin
  bd1 := ((t0 - interval '21 hours') at time zone tz)::date;
  today := (t0 at time zone tz)::date;
  select count(*) into j0 from public.journal_entries;

  -- ================= fixtures =================
  set constraints public.profiles_id_fkey deferred;
  perform set_config('app.audit_source', 'test_fixture', true);
  insert into public.profiles (id, email, full_name, email_verified) values
    (uA, 'owner.a@p3.test', 'Owner A', true), (uFin, 'fin.a@p3.test', 'Finance A', true), (uAcc, 'acc.a@p3.test', 'Accountant A', true),
    (uMgr, 'mgr.s1@p3.test', 'Manager S1', true), (uSup, 'sup.a@p3.test', 'Supervisor A', true), (uView, 'view.a@p3.test', 'Viewer A', true), (uB, 'owner.b@p3.test', 'Owner B', true);
  orgA := app_tests.must(app_tests.run_as(uA, $q$select public.create_organization('P3 Fixture Org A', 'P3 A1 Ltd')::text$q$));
  orgB := app_tests.must(app_tests.run_as(uB, $q$select public.create_organization('P3 Fixture Org B', 'P3 B1 Ltd')::text$q$));
  select id into ent from public.legal_entities where organization_id = orgA;
  select id into entB from public.legal_entities where organization_id = orgB;
  perform app_tests.exec_as(uA, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'S1', 'Fixture S1'), (%L, %L, 'S2', 'Fixture S2')$q$, orgA, ent, orgA, ent));
  select id into s1 from public.stations where organization_id = orgA and code = 'S1';
  select id into s2 from public.stations where organization_id = orgA and code = 'S2';
  insert into public.station_settings (station_id, organization_id, legal_entity_id, business_day_start, is_24_hours) values (s1, orgA, ent, ((t0 - interval '21 hours') at time zone tz)::time, true)
    on conflict (station_id) do update set business_day_start = excluded.business_day_start, is_24_hours = true;
  select id into pA from public.fuel_products where organization_id = orgA and code = 'PMS';
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null), %L)', orgA, 'fin.a@p3.test', 'finance_manager', ent)); perform app_tests.must(app_tests.run_as(uFin, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null), %L)', orgA, 'acc.a@p3.test', 'accountant', ent)); perform app_tests.must(app_tests.run_as(uAcc, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null), null, %L)', orgA, 'mgr.s1@p3.test', 'station_manager', s1)); perform app_tests.must(app_tests.run_as(uMgr, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null), %L)', orgA, 'sup.a@p3.test', 'regional_manager', ent)); perform app_tests.must(app_tests.run_as(uSup, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null))', orgA, 'view.a@p3.test', 'viewer')); perform app_tests.must(app_tests.run_as(uView, format('select public.accept_invitation(%L)::text', tok)));

  -- station set-up and operational records, all through the Phase 2 functions
  T1 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T1', 'Tank 1', 30000, 28000, 0, 'volume_entry')::text$q$, s1, pA)));
  T2 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T2', 'Tank 2', 30000, 28000, 0, 'volume_entry')::text$q$, s2, pA)));
  P1 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_pump(%L, null, 'P1', 'Pump 1')::text$q$, s1)));
  N1 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'N1')::text$q$, s1, P1, pA)));
  perform app_tests.exec_as(uA, format($q$select public.set_nozzle_tanks(%L, %L::jsonb, %L)$q$, N1, jsonb_build_array(jsonb_build_object('tank_id', T1)), t0 - interval '40 hours'));
  perform app_tests.must(app_tests.run_as(uA, format($q$select public.set_fuel_price(%L, %L, 3000, %L, 'Opening price')::text$q$, s1, pA, t0 - interval '40 hours')));
  perform app_tests.exec_as(uSup, format('select public.decide_meter_event(%L, true)', app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_meter_event(%L, 'opening', %L, null, 1000, 'Reading at go-live', 'mo-n1')::text$q$, N1, t0 - interval '30 hours')))));
  adj := app_tests.must(app_tests.run_as(uMgr, format($q$select public.request_stock_adjustment(%L, 'opening_balance', 1000, 'Opening stock count', %L, 'ob-t1')::text$q$, T1, t0 - interval '30 hours')));
  perform app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', adj));
  y := jsonb_build_object('delivery_note_number', 'DN-3001', 'supplier_name', 'Fixture Supplier', 'declared_litres', 500, 'started_at', t0 - interval '26 hours', 'finished_at', t0 - interval '25 hours 30 minutes',
        'before', jsonb_build_object('volume_litres', 1000, 'taken_at', t0 - interval '26 hours 5 minutes'), 'after', jsonb_build_object('volume_litres', 1500, 'taken_at', t0 - interval '25 hours 20 minutes'),
        'dispensed_during_litres', 0)::text;
  d1 := app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_delivery(%L, %L::jsonb, 'del-1')::text$q$, T1, y)));
  perform app_tests.exec_as(uSup, format('select public.decide_delivery(%L, true)', d1));
  sh1 := app_tests.must(app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'sh1', %L)::text$q$,
    s1, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 1500)), t0 - interval '20 hours')));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_non_sale(%L, %L, 'internal_use', 10, 'Generator', 'Supervisor Asha', null, %L, 'ns-1')::text$q$, sh1, N1, t0 - interval '15 hours')));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 1300, %L)::text$q$, sh1, N1, t0 - interval '12 hours')));
  perform app_tests.run_as(uMgr, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, sh1, T1, jsonb_build_object('volume_litres', 1200, 'taken_at', t0 - interval '12 hours')::text));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_cash', 600000, '{}'::jsonb, 'm-1')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_mobile_money', 200000, '{"reference":"MM batch 1"}'::jsonb, 'm-2')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_credit', 60000, '{"counterparty":"Acme Ltd"}'::jsonb, 'm-3')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'debtor_collection_cash', 50000, '{"counterparty":"Acme Ltd"}'::jsonb, 'm-4')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'cash_deposit', 400000, '{"reference":"Slip 1"}'::jsonb, 'm-5')::text$q$, sh1)));
  perform app_tests.exec_as(uMgr, format($q$select public.set_shift_closing(%L, 245000, null, null, 'Cash and sales differences under review')$q$, sh1));
  perform app_tests.must(app_tests.run_as(uMgr, format('select public.shift_submit(%L)::text', sh1)));
  x := app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'Differences are under review')$q$, sh1));
  if x <> 'OK' then raise exception 'FIXTURE STEP FAILED: shift 1 approval: %', x; end if;
  tr := app_tests.must(app_tests.run_as(uMgr, format($q$select public.dispatch_transfer(%L, %L, 200, %L, 'TR-1', 'tr-1')::text$q$, T1, T2, t0 - interval '10 hours')));
  x := app_tests.run_as(uA, format($q$select public.receive_transfer(%L, 190, %L, true, 'rc-1')$q$, tr, t0 - interval '9 hours'));
  if x <> 'received_with_mismatch' then raise exception 'FIXTURE STEP FAILED: transfer receipt: %', x; end if;
  loss := app_tests.must(app_tests.run_as(uMgr, format($q$select public.request_stock_adjustment(%L, 'approved_loss', -20, 'Spillage during maintenance', %L, 'loss-1')::text$q$, T1, t0 - interval '8 hours')));
  perform app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', loss));
  gain := app_tests.must(app_tests.run_as(uA, format($q$select public.request_stock_adjustment(%L, 'approved_gain', 50, 'Recount', %L, 'gain-1')::text$q$, T2, t0 - interval '7 hours')));
  perform app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', gain));
  sh2 := app_tests.must(app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Evening', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'sh2', %L)::text$q$,
    s1, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 980)), t0 - interval '6 hours')));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 1400, %L)::text$q$, sh2, N1, t0 - interval '5 hours')));
  perform app_tests.run_as(uMgr, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, sh2, T1, jsonb_build_object('volume_litres', 880, 'taken_at', t0 - interval '5 hours')::text));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_cash', 300000, '{}'::jsonb, 'n-1')::text$q$, sh2)));
  perform app_tests.exec_as(uMgr, format($q$select public.set_shift_closing(%L, 300000, null, null, null)$q$, sh2));
  perform app_tests.must(app_tests.run_as(uMgr, format('select public.shift_submit(%L)::text', sh2)));
  x := app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'Checked')$q$, sh2));
  if x <> 'OK' then raise exception 'FIXTURE STEP FAILED: shift 2 approval: %', x; end if;

  select id into eOB from public.pending_posting_events where source_id = adj;
  select id into eDel from public.pending_posting_events where source_id = d1;
  select id into eSales from public.pending_posting_events where source_id = sh1 and event_type = 'fuel_sales';
  select id into eCash from public.pending_posting_events where source_id = sh1 and event_type = 'cash_custody';
  select id into eNs from public.pending_posting_events where source_id = sh1 and event_type = 'non_sale_dispensing';
  select id into eTr from public.pending_posting_events where source_id = tr;
  select id into eLoss from public.pending_posting_events where source_id = loss;
  select id into eGain from public.pending_posting_events where source_id = gain;
  select id into eSales2 from public.pending_posting_events where source_id = sh2 and event_type = 'fuel_sales';
  select id into eCash2 from public.pending_posting_events where source_id = sh2 and event_type = 'cash_custody';
  r := app_tests.chk(r, 'fixture.ten_operational_records_queued_and_nothing_posted', (select count(*)::text || '/' || count(*) filter (where status = 'awaiting_accounting')::text from public.pending_posting_events where organization_id = orgA)
    || '/' || (select count(*)::text from public.journal_entries where organization_id = orgA), '10/10/0');
  r := app_tests.chk(r, 'fixture.shift_figures', (select (payload->'totals'->>'saleable_litres') || '/' || (payload->'totals'->>'expected_sales') || '/' || (payload->'totals'->>'sales_gap') || '/' || (payload->'totals'->>'cash_variance') from public.pending_posting_events where id = eSales), '290.000/870000.00/-10000.00/-5000.00');

  -- ================= set-up: defaults, access and confirmation =================
  r := app_tests.chk(r, 'setup.new_entity_gets_settings_and_default_mapping', (select sales_tax_policy || '/' || coalesce(operational_posting_from::text, 'none') || '/' || coalesce(mappings_confirmed_at::text, 'unconfirmed') from public.accounting_settings where legal_entity_id = ent)
    || '/' || (select count(*)::text from public.account_mappings where legal_entity_id = ent), 'not_set/none/unconfirmed/27');
  r := app_tests.chk(r, 'setup.new_accounts_added_to_chart', (select string_agg(code, ',' order by code) from public.chart_of_accounts where legal_entity_id = ent and code in ('1030','1160','1170','1180','1250','3090','4095','4910','6180','6190')), '1030,1160,1170,1180,1250,3090,4095,4910,6180,6190');
  r := app_tests.chk(r, 'post.station_manager_refused', app_tests.p3_post(uMgr, eOB, '{"total_value":"2500000"}'), 'ERR: You are not allowed to post to the ledger of this legal entity');
  r := app_tests.chk(r, 'post.viewer_refused', app_tests.p3_post(uView, eOB, '{"total_value":"2500000"}'), 'ERR: You are not allowed to post to the ledger of this legal entity');
  r := app_tests.chk(r, 'post.other_organization_refused', app_tests.p3_post(uB, eOB, '{"total_value":"2500000"}'), 'ERR: You are not allowed to post to the ledger of this legal entity');
  r := app_tests.chk(r, 'post.unconfirmed_mapping_refused', app_tests.p3_post(uFin, eOB, '{"total_value":"2500000"}'), 'ERR: The account mapping of this legal entity has not been confirmed yet');
  r := app_tests.chk(r, 'setup.accountant_cannot_confirm_mapping', app_tests.exec_as(uAcc, format('select public.confirm_account_mappings(%L)', ent)), 'ERR: You do not have access to this legal entity');
  r := app_tests.chk(r, 'setup.other_organization_cannot_confirm', app_tests.exec_as(uB, format('select public.confirm_account_mappings(%L)', ent)), 'ERR: You do not have access to this legal entity');
  r := app_tests.chk(r, 'setup.direct_table_write_refused', app_tests.exec_as(uFin, format($q$update public.accounting_settings set mappings_confirmed_at = now() where legal_entity_id = %L$q$, ent)), 'ERR: permission denied for table accounting_settings');
  r := app_tests.chk(r, 'setup.mapping_to_account_of_other_entity_refused', app_tests.exec_as(uFin, format($q$select public.set_account_mapping(%L, 'station_cash', null, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '1010'))$q$, ent, entB)), 'ERR: Choose an active account of this legal entity');
  y := app_tests.exec_as(uFin, format('select public.confirm_account_mappings(%L)', ent));
  r := app_tests.chk(r, 'setup.confirmed_by_finance_manager', y || '/' || (select (mappings_confirmed_by = uFin)::text from public.accounting_settings where legal_entity_id = ent), 'OK/true');
  r := app_tests.chk(r, 'post.without_start_date_refused', app_tests.p3_post(uFin, eOB, '{"total_value":"2500000"}'), nostart);
  r := app_tests.chk(r, 'setup.tax_rate_required_when_included', app_tests.exec_as(uFin, format($q$select public.save_accounting_settings(%L, 'inclusive', null, %L)$q$, ent, bd1 - 5)), 'ERR: Enter the tax rate included in prices, between 0 and 100 percent');
  r := app_tests.chk(r, 'setup.start_date_saved', app_tests.exec_as(uFin, format($q$select public.save_accounting_settings(%L, 'not_set', null, %L)$q$, ent, bd1 - 5)), 'OK');
  r := app_tests.chk(r, 'setup.read_by_viewer_and_refused_to_station_manager', app_tests.run_as(uView, format($q$select (public.accounting_setup(%L, %L)->>'can_configure') || '/' || jsonb_array_length(public.accounting_setup(%L, %L)->'mappings')$q$, orgA, ent, orgA, ent))
    || ' | ' || app_tests.run_as(uMgr, format($q$select public.accounting_setup(%L, %L)::text$q$, orgA, ent)), 'false/27 | ERR: You do not have access to this information');

  -- ================= opening value, delivery and the moving average =================
  r := app_tests.chk(r, 'post.opening_value_required', app_tests.p3_post(uFin, eOB), 'ERR: Enter the total value of this stock, greater than zero, with at most two decimals');
  r := app_tests.chk(r, 'post.value_with_three_decimals_refused', app_tests.p3_post(uFin, eOB, '{"total_value":"2500000.005"}'), 'ERR: Enter the total value of this stock, greater than zero, with at most two decimals');
  r := app_tests.chk(r, 'post.later_record_before_earlier_refused', app_tests.p3_post(uFin, eDel, '{"total_value":"1400000"}'), 'ERR: Post the earlier record of % first (stock opening balance)');
  r := app_tests.chk(r, 'post.opening_stock_by_accountant', app_tests.p3_post(uAcc, eOB, '{"total_value":"2500000"}'), 'posted/true');
  r := app_tests.chk(r, 'post.opening_stock_journal', app_tests.p3_journal(eOB) || ' | ' || app_tests.p3_cost(s1, pA), '1310 D 2500000.00, 3090 C 2500000.00 | 1000.000/2500000.00');
  y := app_tests.p3_post(uFin, eOB, '{"total_value":"9999"}');
  r := app_tests.chk(r, 'post.duplicate_source_posts_once', y || '/' || (select count(*)::text from public.journal_entries where organization_id = orgA) || '/' || app_tests.p3_bal(ent, '1310'), 'posted/true/1/2500000.00');
  y := app_tests.p3_post(uAcc, eDel, '{"total_value":"1400000","supplier_document":"INV-77"}');
  r := app_tests.chk(r, 'post.delivery_at_its_entered_value', y || ' | ' || app_tests.p3_journal(eDel), 'posted/true | 1310 D 1400000.00, 2020 C 1400000.00');
  r := app_tests.chk(r, 'cost.weighted_average_after_delivery_1000_at_2500_plus_500_at_2800', app_tests.p3_cost(s1, pA) || '/' || (select round(value / quantity, 4)::text from public.inventory_cost_balances where station_id = s1 and product_id = pA), '1500.000/3900000.00/2600.0000');

  -- ================= sales, cash custody, non-sale dispensing =================
  r := app_tests.chk(r, 'post.sales_refused_until_tax_treatment_chosen', app_tests.p3_post(uFin, eSales), 'ERR: Choose how tax on sales is treated before posting sales');
  perform app_tests.exec_as(uFin, format($q$select public.save_accounting_settings(%L, 'none', null, %L)$q$, ent, bd1 - 5));
  r := app_tests.chk(r, 'post.cash_custody_before_sales_refused', app_tests.p3_post(uFin, eCash), 'ERR: Post the earlier record of % first (fuel sales)');
  y := app_tests.p3_post(uAcc, eSales);
  r := app_tests.chk(r, 'post.sales_revenue_by_meter_and_cost_at_average', y || ' | ' || app_tests.p3_journal(eSales),
    'posted/true | 1010 D 600000.00, 1150 D 200000.00, 1200 D 60000.00, 4010 C 870000.00, 5010 D 754000.00, 1310 C 754000.00, 1250 D 10000.00');
  r := app_tests.chk(r, 'post.sales_litres_on_revenue_line_and_stock_value_reduced', (select l.quantity::text from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id join public.pending_posting_events e on e.journal_entry_id = l.journal_entry_id where e.id = eSales and a.code = '4010')
    || ' | ' || app_tests.p3_cost(s1, pA), '290.000 | 1210.000/3146000.00');
  x := app_tests.p3_bal(ent, '4010');
  y := app_tests.p3_post(uAcc, eCash);
  r := app_tests.chk(r, 'post.cash_custody_journal', y || ' | ' || app_tests.p3_journal(eCash),
    'posted/true | 1010 D 50000.00, 1200 C 50000.00, 1030 D 400000.00, 1010 C 400000.00, 1250 D 5000.00, 1010 C 5000.00');
  r := app_tests.chk(r, 'post.customer_payment_reduces_receivable_without_new_sales', app_tests.p3_bal(ent, '1200') || '/' || (app_tests.p3_bal(ent, '4010') = x)::text, '10000.00/true');
  r := app_tests.chk(r, 'post.bank_deposit_does_not_increase_revenue', app_tests.p3_bal(ent, '1030') || '/' || app_tests.p3_bal(ent, '4010'), '400000.00/-870000.00');
  r := app_tests.chk(r, 'post.ledger_station_cash_equals_counted_cash', app_tests.p3_bal(ent, '1010'), '245000.00');
  r := app_tests.chk(r, 'post.differences_are_held_under_review_not_expensed', app_tests.p3_bal(ent, '1250') || '/' || app_tests.p3_bal(ent, '6150'), '15000.00/0.00');
  y := app_tests.p3_post(uAcc, eNs);
  r := app_tests.chk(r, 'post.internal_use_at_average_cost', y || ' | ' || app_tests.p3_journal(eNs) || ' | ' || app_tests.p3_cost(s1, pA), 'posted/true | 6190 D 26000.00, 1310 C 26000.00 | 1200.000/3120000.00');

  -- ================= transfer, loss, gain =================
  r := app_tests.chk(r, 'post.gain_without_stock_value_refused', app_tests.p3_post(uFin, eGain), 'ERR: There is no stock value on record for this product at Fixture S2, so the adjustment cannot be valued at average cost. Post the opening stock value or a delivery first');
  x := app_tests.p3_bal(ent, '4010');
  y := app_tests.p3_post(uAcc, eTr);
  r := app_tests.chk(r, 'post.transfer_moves_value_between_stations', y || ' | ' || app_tests.p3_journal(eTr) || ' | ' || app_tests.p3_cost(s1, pA) || ' | ' || app_tests.p3_cost(s2, pA),
    'posted/true | 1310 D 494000.00, 1250 D 26000.00, 1310 C 520000.00 | 1000.000/2600000.00 | 190.000/494000.00');
  r := app_tests.chk(r, 'post.transfer_creates_no_revenue', (app_tests.p3_bal(ent, '4010') = x)::text || '/' || (select string_agg(coalesce(s.code, '-') || ':' || (l.debit - l.credit)::text, ',' order by l.line_no) from public.journal_lines l join public.pending_posting_events e on e.journal_entry_id = l.journal_entry_id left join public.stations s on s.id = l.station_id where e.id = eTr),
    'true/S2:494000.00,S2:26000.00,S1:-520000.00');
  y := app_tests.p3_post(uAcc, eLoss);
  r := app_tests.chk(r, 'post.approved_loss_at_average_cost', y || ' | ' || app_tests.p3_journal(eLoss) || ' | ' || app_tests.p3_cost(s1, pA), 'posted/true | 6140 D 52000.00, 1310 C 52000.00 | 980.000/2548000.00');
  y := app_tests.p3_post(uAcc, eGain);
  r := app_tests.chk(r, 'post.approved_gain_at_average_cost', y || ' | ' || app_tests.p3_journal(eGain) || ' | ' || app_tests.p3_cost(s2, pA), 'posted/true | 1310 D 130000.00, 4910 C 130000.00 | 240.000/624000.00');
  r := app_tests.chk(r, 'cost.negative_stock_refused', app_tests.run_owner(format('select public.cost_quote(%L, %L, 100000)::text', s2, pA)), 'ERR: The ledger holds 240.000 L of Petrol at Fixture S2 but this record takes out 100000 L. Post the opening stock value or the missing delivery first');

  -- ================= tax included in prices =================
  perform app_tests.exec_as(uFin, format($q$select public.save_accounting_settings(%L, 'inclusive', 18, %L)$q$, ent, bd1 - 5));
  y := app_tests.p3_post(uAcc, eSales2);
  r := app_tests.chk(r, 'post.sales_with_tax_included_at_18_percent', y || ' | ' || app_tests.p3_journal(eSales2),
    'posted/true | 1010 D 300000.00, 4010 C 254237.29, 5010 D 260000.00, 1310 C 260000.00, 2100 C 45762.71');
  y := app_tests.p3_post(uAcc, eCash2);
  r := app_tests.chk(r, 'post.cash_custody_with_nothing_to_record_is_posted_without_a_journal', y || '/' || (select coalesce(journal_entry_id::text, 'no journal') || '/' || left(posting_note, 32) from public.pending_posting_events where id = eCash2), 'posted/true/no journal/Nothing to record in the ledger.');
  r := app_tests.chk(r, 'setup.start_date_cannot_change_after_posting', app_tests.exec_as(uFin, format($q$select public.save_accounting_settings(%L, 'inclusive', 18, %L)$q$, ent, bd1)), 'ERR: The posting start date cannot be changed after operational records have been posted');
  select count(*) into jA from public.journal_entries where organization_id = orgA;
  r := app_tests.chk(r, 'post.one_journal_per_record_with_ledger_effect', jA::text || '/' || (select count(*)::text from public.pending_posting_events where organization_id = orgA and status = 'posted'), '9/10');
  r := app_tests.chk(r, 'ledger.every_journal_balances', (select count(*)::text from (select journal_entry_id from public.journal_lines where organization_id = orgA group by 1 having sum(debit) <> sum(credit)) q), '0');
  r := app_tests.chk(r, 'ledger.journals_link_to_their_source_record', (select count(*)::text from public.journal_entries je join public.pending_posting_events e on e.journal_entry_id = je.id where je.organization_id = orgA and je.source_type = 'operational_event' and je.source_id = e.id::text || ':1'), '9');

  -- ================= statements =================
  r := app_tests.chk(r, 'statement.trial_balance_balances', app_tests.run_as(uAcc, format($q$select (t->'totals'->>'balanced') || '/' || (t->'totals'->>'debit') || '/' || (t->'totals'->>'credit') || '/' || (t->'totals'->>'closing_debit') || '/' || (t->'totals'->>'closing_credit') from public.trial_balance(%L, %L, %L, %L) t$q$, orgA, bd1 - 5, today, ent)),
    'true/7267000.00/7267000.00/5200000.00/5200000.00');
  r := app_tests.chk(r, 'statement.profit_and_loss', app_tests.run_as(uFin, format($q$select concat_ws('/', p->'sections'->0->>'amount', p->'sections'->1->>'amount', p->'totals'->>'gross_profit', p->'sections'->2->>'amount', p->'totals'->>'operating_profit', p->'sections'->3->>'amount', p->'totals'->>'profit_before_tax', p->>'income_tax_recorded') from public.profit_and_loss(%L, %L, %L, %L) p$q$, orgA, bd1 - 5, today, ent)),
    '1124237.29/1014000.00/110237.29/78000.00/32237.29/130000.00/162237.29/false');
  r := app_tests.chk(r, 'statement.balance_sheet_balances', app_tests.run_as(uFin, format($q$select concat_ws('/', b->'totals'->>'assets', b->'totals'->>'liabilities', b->'totals'->>'equity', b->>'result_to_date', b->'totals'->>'difference', b->'totals'->>'balanced') from public.balance_sheet(%L, %L, %L) b$q$, orgA, today, ent)),
    '4108000.00/1445762.71/2500000.00/162237.29/0.00/true');
  r := app_tests.chk(r, 'statement.station_profit_and_loss_stops_at_station', app_tests.run_as(uFin, format($q$select (p->'sections'->0->>'amount') || '/' || (p->>'whole_books') from public.profit_and_loss(%L, %L, %L, null, %L) p$q$, orgA, bd1 - 5, today, s2)), '0.00/false');
  r := app_tests.chk(r, 'statement.account_statement_running_balance', app_tests.run_as(uAcc, format($q$select concat_ws('/', a->>'opening', a->>'debit', a->>'credit', a->>'closing', a->>'count', a->'rows'->-1->>'balance') from public.account_statement(%L, '1010', %L, %L, %L) a$q$, orgA, bd1 - 5, today, ent)),
    '0.00/950000.00/405000.00/545000.00/5/545000.00');
  r := app_tests.chk(r, 'statement.inventory_valuation_agrees_with_ledger_and_book_stock', app_tests.run_as(uFin, format($q$select concat_ws('/', v->>'total_value', v->>'ledger_inventory', v->'rows'->0->>'quantity', v->'rows'->0->>'average_cost', v->'rows'->0->>'difference_litres', v->'rows'->1->>'difference_litres') from public.inventory_valuation(%L, %L) v$q$, orgA, ent)),
    '2912000.00/2912000.00/880.000/2600.0000/0.000/0.000');
  r := app_tests.chk(r, 'statement.station_manager_refused', app_tests.run_as(uMgr, format($q$select public.trial_balance(%L, %L, %L)::text$q$, orgA, bd1 - 5, today)), 'ERR: You do not have access to this information');
  r := app_tests.chk(r, 'statement.other_organization_refused', app_tests.run_as(uB, format($q$select public.profit_and_loss(%L, %L, %L)::text$q$, orgA, bd1 - 5, today)), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'statement.entity_of_other_organization_refused', app_tests.run_as(uA, format($q$select public.balance_sheet(%L, %L, %L)::text$q$, orgA, today, entB)), 'ERR: Scope mismatch: legal entity does not belong to this organization');
  r := app_tests.chk(r, 'queue.read_by_viewer_counts', app_tests.run_as(uView, format($q$select (q->'counts'->>'posted') || '/' || (q->'counts'->>'awaiting_accounting') || '/' || jsonb_array_length(q->'rows') from public.posting_queue(%L) q$q$, orgA)), '10/0/10');
  r := app_tests.chk(r, 'queue.other_organization_refused', app_tests.run_as(uB, format($q$select public.posting_queue(%L)::text$q$, orgA)), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'journal.detail_names_source_record', app_tests.run_as(uAcc, format($q$select (d->'event'->>'event_type') || '/' || jsonb_array_length(d->'lines') || '/' || (d->>'can_reverse') from public.journal_detail(%L, (select journal_entry_id from public.pending_posting_events where id = %L)) d$q$, orgA, eSales)), 'fuel_sales/7/false');
  r := app_tests.chk(r, 'journal.detail_of_other_organization_refused', app_tests.run_as(uB, format($q$select public.journal_detail(%L, (select id from public.journal_entries where organization_id = %L limit 1))::text$q$, orgB, orgA)), 'ERR: Journal not found');
  r := app_tests.chk(r, 'journal.list_count', app_tests.run_as(uView, format($q$select (j->>'count') || '/' || jsonb_array_length(j->'rows') from public.journal_list(%L, null, null, %L, null, 'operational_event', 5) j$q$, orgA, ent)), '9/5');

  -- ================= posted records are protected =================
  perform app_tests.exec_as(uMgr, format($q$select public.request_shift_reopen(%L, 'Closing reading was misread')$q$, sh1));
  y := app_tests.exec_as(uSup, format($q$select public.approve_shift_reopen(%L, 'Agreed')$q$, sh1));
  r := app_tests.chk(r, 'protect.posted_report_cannot_be_reopened', y || ' | ' || (select string_agg(status, ',' order by opened_at) from public.shifts where id in (sh1, sh2)),
    'ERR: The report % has been posted to the ledger%. Its posting must be reversed in accounting before it can be reopened or its approval withdrawn | approved,approved');
  r := app_tests.chk(r, 'protect.posted_record_cannot_be_superseded_even_by_database_owner', app_tests.run_owner(format($q$update public.pending_posting_events set status = 'superseded', superseded_at = now() where id = %L returning 1$q$, eSales)), 'ERR: This record has been posted to the ledger. Its posting must be reversed in accounting before it can be reopened or replaced');
  r := app_tests.chk(r, 'protect.posted_record_cannot_be_made_awaiting_again', app_tests.run_owner(format($q$update public.pending_posting_events set status = 'awaiting_accounting' where id = %L returning 1$q$, eSales)), 'ERR: A queued accounting event can only be marked as superseded');
  r := app_tests.chk(r, 'protect.stock_value_records_immutable', app_tests.run_owner(format($q$update public.inventory_cost_balances set value = 1 where station_id = %L returning 1$q$, s1)) || ' | ' || app_tests.run_owner(format($q$delete from public.inventory_cost_movements where station_id = %L returning 1$q$, s1)),
    'ERR: Stock value is changed only by posting to the ledger | ERR: Stock value records cannot be deleted');
  r := app_tests.chk(r, 'protect.operational_journal_not_reversed_as_a_plain_journal', app_tests.run_as(uFin, format($q$select public.reverse_journal((select journal_entry_id from public.pending_posting_events where id = %L), 'Wrong')::text$q$, eSales2)), 'ERR: This journal was posted from an operational record. Reverse it from Operational Postings so that its stock value is corrected too');
  r := app_tests.chk(r, 'reverse.accountant_without_the_right_refused', app_tests.run_as(uAcc, format($q$select public.reverse_operational_posting(%L, 'Wrong')::text$q$, eSales2)), 'ERR: You are not allowed to reverse postings of this legal entity');
  r := app_tests.chk(r, 'reverse.reason_required', app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, ' ')::text$q$, eSales2)), 'ERR: A reason is required to reverse a posting');
  r := app_tests.chk(r, 'reverse.earlier_record_before_later_refused', app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, 'Wrong')::text$q$, eSales)), 'ERR: Later records of this station are posted. Reverse them first, latest first, so that stock value stays in date order');

  -- ================= closed periods =================
  r := app_tests.chk(r, 'period.closed_by_finance_manager', app_tests.exec_as(uFin, format($q$select public.set_period_status(p.id, 'closed') from public.accounting_periods p where p.legal_entity_id = %L and (%L between p.start_date and p.end_date or %L between p.start_date and p.end_date)$q$, ent, bd1, today)), 'OK');
  r := app_tests.chk(r, 'period.closed_period_rejects_reversal_posting', app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, 'Wrong tax treatment')::text$q$, eSales2)) || ' | ' || (select status from public.pending_posting_events where id = eSales2), 'ERR: The accounting period % is closed | posted');
  r := app_tests.chk(r, 'period.reopen_refused_to_accountant', app_tests.exec_as(uAcc, format($q$select public.set_period_status(p.id, 'open') from public.accounting_periods p where p.legal_entity_id = %L and p.status = 'closed'$q$, ent)), 'ERR: Not allowed');
  perform app_tests.exec_as(uFin, format($q$select public.set_period_status(p.id, 'open') from public.accounting_periods p where p.legal_entity_id = %L and p.status = 'closed'$q$, ent));

  -- ================= reversal, then correction through operations =================
  y := app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, 'Wrong tax treatment')->>'status'$q$, eSales2));
  r := app_tests.chk(r, 'reverse.posting_reversed_and_stock_value_restored', y || ' | ' || app_tests.p3_cost(s1, pA) || ' | ' || app_tests.p3_bal(ent, '2100') || ' | ' || (select status from public.pending_posting_events where id = eSales2), 'reversed | 980.000/2548000.00 | 0.00 | reversed');
  r := app_tests.chk(r, 'reverse.original_journal_preserved_and_linked', (select (o.reversed_by_entry_id = v.id)::text || '/' || (v.reverses_entry_id = o.id)::text || '/' || (select count(*)::text from public.journal_lines l where l.journal_entry_id = o.id) || '/' || v.reason
      from public.pending_posting_events e join public.journal_entries o on o.id = e.journal_entry_id join public.journal_entries v on v.id = e.reversal_journal_entry_id where e.id = eSales2), 'true/true/5/Wrong tax treatment');
  r := app_tests.chk(r, 'reverse.retry_refused', app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, 'Again')::text$q$, eSales2)), 'ERR: Only a posted record can be reversed');
  r := app_tests.chk(r, 'period.close_refused_while_a_record_is_unposted', app_tests.exec_as(uFin, format($q$select public.set_period_status(p.id, 'closed') from public.accounting_periods p where p.legal_entity_id = %L and %L between p.start_date and p.end_date$q$, ent, bd1)), 'ERR: 1 operational records dated in % are not posted yet. Post them before closing the period');
  perform app_tests.run_owner(format($q$update public.accounting_periods set status = 'closed' where legal_entity_id = %L and %L between start_date and end_date returning 1$q$, ent, bd1));
  r := app_tests.chk(r, 'period.closed_period_rejects_operational_posting', app_tests.p3_post(uFin, eSales2), 'ERR: The accounting period % is closed');
  perform app_tests.run_owner(format($q$update public.accounting_periods set status = 'open' where legal_entity_id = %L and status = 'closed' returning 1$q$, ent));
  perform app_tests.exec_as(uMgr, format($q$select public.request_shift_reopen(%L, 'Cash sale amount was wrong')$q$, sh2));
  r := app_tests.chk(r, 'correct.report_with_a_remaining_posted_record_still_cannot_be_reopened', app_tests.exec_as(uSup, format($q$select public.approve_shift_reopen(%L, 'Agreed')$q$, sh2)), 'ERR: The report Evening of % has been posted to the ledger. Its posting must be reversed in accounting before it can be reopened or its approval withdrawn');
  perform app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, 'Report is being corrected')::text$q$, eCash2));
  y := app_tests.exec_as(uSup, format($q$select public.approve_shift_reopen(%L, 'Agreed')$q$, sh2));
  r := app_tests.chk(r, 'correct.after_reversal_the_report_is_reopened_and_its_records_are_superseded', y || ' | ' || (select status || ':v' || report_version from public.shifts where id = sh2)
    || ' | ' || (select string_agg(event_type || '=' || status, ',' order by event_type) from public.pending_posting_events where source_id = sh2), 'OK | correction_requested:v2 | cash_custody=superseded,fuel_sales=superseded');
  r := app_tests.chk(r, 'correct.superseded_record_cannot_be_posted', app_tests.p3_post(uFin, eSales2), 'ERR: This record was replaced by a newer version and cannot be posted');
  r := app_tests.chk(r, 'correct.earlier_posted_report_untouched', (select status from public.shifts where id = sh1) || '/' || (select count(*)::text from public.pending_posting_events where source_id = sh1 and status = 'posted'), 'approved/3');

  -- ================= remaining posting rules, on a report written directly into the queue =================
  -- (discounts, refunds, cash expenses, prepayments, electronic collections, cash handovers and an over; tax included at 18 percent)
  insert into public.pending_posting_events (organization_id, legal_entity_id, station_id, event_type, source_type, source_id, source_ref, business_date, payload)
  values (orgA, ent, s2, 'fuel_sales', 'shift', gen_random_uuid(), 'fixture:rules:fuel_sales', today, jsonb_build_object(
            'products', jsonb_build_array(jsonb_build_object('product_id', pA, 'saleable_litres', '10.000', 'expected_sales', '30000.00')),
            'tenders', jsonb_build_object('sale_cash', '29000.00', 'discounts', '2000.00', 'sales_gap', '1000.00'), 'declarations', jsonb_build_object('undecided', 0)))
  returning id into eSales2;
  insert into public.pending_posting_events (organization_id, legal_entity_id, station_id, event_type, source_type, source_id, source_ref, business_date, payload)
  values (orgA, ent, s2, 'cash_custody', 'shift', gen_random_uuid(), 'fixture:rules:cash_custody', today, jsonb_build_object('declarations', jsonb_build_object('undecided', 0),
            'money', jsonb_build_object('debtor_collection_electronic', '7000.00', 'prepayment_cash', '5000.00', 'prepayment_electronic', '3000.00', 'cash_transfer_out', '4000.00',
                                        'cash_transfer_in', '6000.00', 'cash_expense', '1500.00', 'cash_refund', '1180.00', 'cash_variance', '250.00')))
  returning id into eCash2;
  y := app_tests.p3_post(uAcc, eSales2);
  r := app_tests.chk(r, 'rules.discount_tax_and_an_over', y || ' | ' || app_tests.p3_journal(eSales2),
    'posted/true | 1010 D 29000.00, 4095 D 1694.92, 4010 C 25423.73, 5010 D 26000.00, 1310 C 26000.00, 2100 C 4271.19, 1250 C 1000.00');
  y := app_tests.p3_post(uAcc, eCash2);
  r := app_tests.chk(r, 'rules.collections_prepayments_handovers_expenses_refunds_and_cash_over', y || ' | ' || app_tests.p3_journal(eCash2),
    'posted/true | 1180 D 7000.00, 1200 C 7000.00, 1010 D 5000.00, 2300 C 5000.00, 1180 D 3000.00, 2300 C 3000.00, 1030 D 4000.00, 1010 C 4000.00, 1010 D 6000.00, 1030 C 6000.00, 6180 D 1500.00, 1010 C 1500.00, 4095 D 1000.00, 2100 D 180.00, 1010 C 1180.00, 1250 C 250.00, 1010 D 250.00');
  insert into public.pending_posting_events (organization_id, legal_entity_id, station_id, event_type, source_type, source_id, source_ref, business_date, payload)
  values (orgA, ent, s2, 'fuel_sales', 'shift', gen_random_uuid(), 'fixture:rules:undecided', today, jsonb_build_object(
            'products', jsonb_build_array(jsonb_build_object('product_id', pA, 'saleable_litres', '1.000', 'expected_sales', '3000.00')),
            'tenders', jsonb_build_object('sale_cash', '3000.00', 'sales_gap', '0.00'), 'declarations', jsonb_build_object('undecided', 1)))
  returning id into eNs;
  r := app_tests.chk(r, 'rules.report_with_undecided_declarations_is_not_posted', app_tests.p3_post(uAcc, eNs), 'ERR: This report contains discounts, expenses or refunds that nobody has approved or rejected. Reopen it, decide them and approve it again');
  r := app_tests.chk(r, 'rules.every_journal_still_balances', (select count(*)::text from (select journal_entry_id from public.journal_lines where organization_id = orgA group by 1 having sum(debit) <> sum(credit)) q), '0');

  -- ================= mapping change and chart of accounts =================
  acc := app_tests.must(app_tests.run_as(uFin, format($q$select public.save_account(%L, null, '6195', 'Fuel used by generators', 'expense', 'operating', 'operating_expense', true)::text$q$, ent)));
  r := app_tests.chk(r, 'chart.duplicate_code_refused', app_tests.run_as(uFin, format($q$select public.save_account(%L, null, '6195', 'Again', 'expense', 'operating', 'operating_expense', true)::text$q$, ent)), 'ERR: An account with this code already exists');
  r := app_tests.chk(r, 'chart.accountant_cannot_change_chart', app_tests.run_as(uAcc, format($q$select public.save_account(%L, null, '6196', 'Other', 'expense', 'operating', 'operating_expense', true)::text$q$, ent)), 'ERR: You do not have access to this legal entity');
  r := app_tests.chk(r, 'chart.section_must_fit_type', app_tests.run_as(uFin, format($q$select public.save_account(%L, null, '1999', 'Odd', 'asset', 'other', 'revenue', true)::text$q$, ent)), 'ERR: Choose the profit and loss section that fits this account type');
  r := app_tests.chk(r, 'chart.account_with_postings_keeps_code_and_type', app_tests.run_as(uFin, format($q$select public.save_account(%L, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '1010'), '1011', 'Cash at station', 'asset', 'cash', null, true)::text$q$, ent, ent)), 'ERR: This account has postings; its code and type can no longer be changed');
  r := app_tests.chk(r, 'chart.mapped_account_cannot_be_deactivated', app_tests.run_as(uFin, format($q$select public.save_account(%L, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '6190'), '6190', 'Internal fuel use and testing', 'expense', 'operating', 'operating_expense', false)::text$q$, ent, ent)), 'ERR: This account is used by the posting rules. Map another account first');
  y := app_tests.exec_as(uFin, format($q$select public.set_account_mapping(%L, 'internal_fuel_use', null, %L)$q$, ent, acc));
  r := app_tests.chk(r, 'setup.changing_a_mapping_withdraws_the_confirmation', y || '/' || (select coalesce(mappings_confirmed_at::text, 'unconfirmed') from public.accounting_settings where legal_entity_id = ent), 'OK/unconfirmed');
  r := app_tests.chk(r, 'chart.list_shows_use_and_balance', app_tests.run_as(uView, format($q$select (a->>'balance') || '/' || (a->>'used_for') || '/' || (c->>'can_configure') from public.chart_list(%L, %L) c, jsonb_array_elements(c->'rows') a where a->>'code' = '6195'$q$, orgA, ent)), '0.00/Internal fuel use and testing/false');
  r := app_tests.chk(r, 'period.list_counts', app_tests.run_as(uAcc, format($q$select string_agg((p->>'status') || ':' || (p->>'journal_count') || ':' || (p->>'unposted'), ',') from public.period_list(%L, %L) l, jsonb_array_elements(l->'rows') p where (p->>'journal_count')::int > 0$q$, orgA, ent)), '%open:%:1%');

  -- ================= manual journals still work and stay separate =================
  x := app_tests.post(uFin, ent, today, 'P3-M1', jsonb_build_array(app_tests.ln(ent, '1100', 400000, 0), app_tests.ln(ent, '1030', 0, 400000)));
  y := app_tests.p3_bal(ent, '1030');
  x := left(x, 4) || '/' || y || '/' || left(app_tests.run_as(uFin, format($q$select public.reverse_journal((select id from public.journal_entries where legal_entity_id = %L and source_type = 'manual' and source_id = 'P3-M1'), 'Deposit not yet on the statement')::text$q$, ent)), 4);
  r := app_tests.chk(r, 'manual.journal_posted_and_reversed_as_before', (x not like '%ERR%')::text || '/' || split_part(x, '/', 2) || '/' || app_tests.p3_bal(ent, '1030'), 'true/-2000.00/398000.00');

  -- ================= catalogue =================
  r := app_tests.chk(r, 'catalog.rls_enabled_on_every_table', (select count(*)::text from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and not c.relrowsecurity), '0');
  r := app_tests.chk(r, 'catalog.table_count', (select count(*)::text from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'), '62');
  r := app_tests.chk(r, 'catalog.all_functions_pin_search_path', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')), '0');
  r := app_tests.chk(r, 'catalog.anonymous_can_call_only_invitation_lookup', (select coalesce(string_agg(p.proname, ',' order by p.proname), '') from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')), 'get_invitation');
  r := app_tests.chk(r, 'catalog.anonymous_has_no_table_access', (select count(*)::text from information_schema.role_table_grants where grantee = 'anon' and table_schema = 'public'), '0');
  r := app_tests.chk(r, 'catalog.phase3_tables_are_read_only_for_signed_in_people', (select coalesce(string_agg(c.relname, ',' order by c.relname), '') from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
      and c.relname in ('accounting_settings', 'account_mappings', 'inventory_cost_balances', 'inventory_cost_movements', 'pending_posting_events', 'chart_of_accounts', 'accounting_periods', 'journal_entries', 'journal_lines', 'posting_events')
      and (has_table_privilege('authenticated', c.oid, 'insert') or has_table_privilege('authenticated', c.oid, 'update') or has_table_privilege('authenticated', c.oid, 'delete') or has_table_privilege('authenticated', c.oid, 'truncate'))), '');
  r := app_tests.chk(r, 'catalog.internal_posting_functions_not_callable_by_users', (select coalesce(string_agg(p.proname, ',' order by p.proname), '') from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('authenticated', p.oid, 'execute')
      and p.proname in ('post_journal', 'cost_apply', 'cost_quote', 'cost_guard', 'posting_account', 'posting_line', 'posting_block', 'posting_roles', 'accounting_settings_ensure', 'accounting_entity', 'seed_chart_phase3', 'shift_posted_guard', 'fuel_product_after_insert', 'finance_scope', 'finance_lines')), '');
  r := app_tests.chk(r, 'catalog.no_floating_point_columns', (select count(*)::text from information_schema.columns where table_schema = 'public' and data_type in ('real', 'double precision')), '0');

  -- ================= other organizations untouched =================
  r := app_tests.chk(r, 'baseline.only_fixture_journals_created', ((select count(*) from public.journal_entries) - j0)::text || '/' || (select count(*)::text from public.journal_entries where organization_id = orgA), '14/14');
  r := app_tests.chk(r, 'baseline.demo_journals', (select count(*)::text from public.journal_entries where organization_id = demo), '4223');
  r := app_tests.chk(r, 'baseline.demo_journals_balanced', (select count(*)::text from (select journal_entry_id from public.journal_lines where organization_id = demo group by 1 having sum(debit) <> sum(credit)) q), '0');
  r := app_tests.chk(r, 'baseline.demo_november_revenue', (select sum(l.credit - l.debit)::text from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id where l.organization_id = demo and a.account_type = 'revenue' and l.entry_date between '2026-11-01' and '2026-11-30'), '2438382710.00');
  r := app_tests.chk(r, 'baseline.demo_records_are_before_the_posting_start_date', (select count(*)::text || '/' || count(*) filter (where e.business_date < st.operational_posting_from)::text from public.pending_posting_events e join public.accounting_settings st on st.legal_entity_id = e.legal_entity_id where e.organization_id = demo and e.status = 'awaiting_accounting'), '6/6');
  r := app_tests.chk(r, 'baseline.demo_records_are_reported_as_before_the_start_date_and_cannot_be_posted', (select string_agg(distinct public.posting_block(e, st)->>'code', ',') from public.pending_posting_events e join public.accounting_settings st on st.legal_entity_id = e.legal_entity_id where e.organization_id = demo and e.status = 'awaiting_accounting'), 'before_start');
  r := app_tests.chk(r, 'baseline.no_stock_value_or_posted_record_in_the_demonstration_organization', (select count(*)::text from public.inventory_cost_movements where organization_id = demo) || '/' || (select count(*)::text from public.pending_posting_events where organization_id = demo and posting_attempt > 0), '0/0');

  select count(*) filter (where (e->>'ok')::boolean), count(*) filter (where not (e->>'ok')::boolean) into pass, fail from jsonb_array_elements(r) e;
  raise exception 'TEST_RESULTS %', jsonb_build_object('passed', pass, 'failed', fail,
    'failures', coalesce((select jsonb_agg(e) from jsonb_array_elements(r) e where not (e->>'ok')::boolean), '[]'::jsonb))::text;
end $fn$;

revoke execute on all functions in schema app_tests from public, anon, authenticated;
select app_tests.phase3_accounting();
