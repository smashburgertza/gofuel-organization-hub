-- Phase 3 stage 2 test harness: approvals, bank and petty cash, movements of money, bank statements, expenses,
-- customers and suppliers, write-offs, cash flow, tax report, closing, locking and the year-end entry.
-- Run (database owner):  select app_tests.phase3_finance();
-- Builds an isolated organization with its own people, runs every check as the real `authenticated` role with that
-- person's identity, then ALWAYS raises 'TEST_RESULTS {json}', so everything is rolled back.
-- A check passes only on the exact expected value or refusal message.

create or replace function app_tests.f3_lines(_journal uuid) returns text language sql stable as $fn$
  select string_agg(a.code || case when l.debit > 0 then ' D ' || l.debit else ' C ' || l.credit end, ', ' order by l.line_no)
    from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id where l.journal_entry_id = _journal
$fn$;

create or replace function app_tests.phase3_finance() returns void language plpgsql as $fn$
declare
  r jsonb := '[]'::jsonb;
  uA uuid := 'f4000000-0000-4000-8000-000000000001';   -- owner of organization A
  uFin uuid := 'f4000000-0000-4000-8000-000000000002'; -- finance manager, legal entity
  uAcc uuid := 'f4000000-0000-4000-8000-000000000003'; -- accountant, legal entity
  uMgr uuid := 'f4000000-0000-4000-8000-000000000004'; -- station manager, station S1
  uView uuid := 'f4000000-0000-4000-8000-000000000005';-- viewer, organization A
  uB uuid := 'f4000000-0000-4000-8000-000000000006';   -- owner of organization B
  demo uuid := 'd0000000-0000-4000-8000-000000000001';
  orgA uuid; orgB uuid; ent uuid; s1 uuid; s2 uuid; tok text; x text; y text; pass int; fail int; today date; j0 int; mname text; yr int;
  tx uuid; bank uuid; petty uuid; cat uuid; cust uuid; sup uuid; tpl uuid;
  t1 uuid; t2 uuid; t3 uuid; t4 uuid; t5 uuid; own uuid; b1 uuid; b2 uuid;
  e1 uuid; e2 uuid; e3 uuid; e4 uuid; e5 uuid; e6 uuid; inv1 uuid; inv2 uuid; pay1 uuid; sinv uuid; spay uuid; w1 uuid; pjan uuid; pnow uuid; rev0 text;
  noaccess text := 'ERR: You do not have access to this legal entity';
begin
  select (now() at time zone 'Africa/Dar_es_Salaam')::date into today;
  mname := to_char(date_trunc('month', today), 'FMMonth YYYY'); yr := extract(year from today)::int;
  select count(*) into j0 from public.journal_entries where organization_id = demo;

  -- ================= fixtures =================
  set constraints public.profiles_id_fkey deferred;
  perform set_config('app.audit_source', 'test_fixture', true);
  insert into public.profiles (id, email, full_name, email_verified) values
    (uA, 'owner.a@p3b.test', 'Owner A', true), (uFin, 'fin.a@p3b.test', 'Finance A', true), (uAcc, 'acc.a@p3b.test', 'Accountant A', true),
    (uMgr, 'mgr.s1@p3b.test', 'Manager S1', true), (uView, 'view.a@p3b.test', 'Viewer A', true), (uB, 'owner.b@p3b.test', 'Owner B', true);
  orgA := app_tests.must(app_tests.run_as(uA, $q$select public.create_organization('P3B Fixture Org A', 'P3B A1 Ltd')::text$q$));
  orgB := app_tests.must(app_tests.run_as(uB, $q$select public.create_organization('P3B Fixture Org B', 'P3B B1 Ltd')::text$q$));
  select id into ent from public.legal_entities where organization_id = orgA;
  perform app_tests.exec_as(uA, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'S1', 'Fixture S1'), (%L, %L, 'S2', 'Fixture S2')$q$, orgA, ent, orgA, ent));
  select id into s1 from public.stations where organization_id = orgA and code = 'S1';
  select id into s2 from public.stations where organization_id = orgA and code = 'S2';
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null), %L)', orgA, 'fin.a@p3b.test', 'finance_manager', ent)); perform app_tests.must(app_tests.run_as(uFin, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null), %L)', orgA, 'acc.a@p3b.test', 'accountant', ent)); perform app_tests.must(app_tests.run_as(uAcc, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null), null, %L)', orgA, 'mgr.s1@p3b.test', 'station_manager', s1)); perform app_tests.must(app_tests.run_as(uMgr, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null))', orgA, 'view.a@p3b.test', 'viewer')); perform app_tests.must(app_tests.run_as(uView, format('select public.accept_invitation(%L)::text', tok)));
  perform public.ensure_periods(ent, make_date(yr - 1, 1, 1), make_date(yr - 1, 12, 31));
  select id into pjan from public.accounting_periods where legal_entity_id = ent and start_date = make_date(yr - 1, 1, 1);
  select id into pnow from public.accounting_periods where legal_entity_id = ent and today between start_date and end_date;

  -- ================= set-up and its permissions =================
  cust := app_tests.must(app_tests.run_as(uAcc, format($q$select public.save_party(%L, null, 'customer', 'Kilimanjaro Transport', null, null, null, 30, true)::text$q$, ent)));
  sup := app_tests.must(app_tests.run_as(uAcc, format($q$select public.save_party(%L, null, 'supplier', 'Dar Maintenance Ltd', null, null, null, 14, true)::text$q$, ent)));
  r := app_tests.chk(r, 'party.duplicate_name_refused', app_tests.run_as(uAcc, format($q$select public.save_party(%L, null, 'customer', 'kilimanjaro transport', null, null, null, 0, true)::text$q$, ent)), 'ERR: A customer with this name already exists');
  r := app_tests.chk(r, 'party.viewer_cannot_create', app_tests.run_as(uView, format($q$select public.save_party(%L, null, 'customer', 'Other', null, null, null, 0, true)::text$q$, ent)), noaccess);
  r := app_tests.chk(r, 'party.other_organization_cannot_create', app_tests.run_as(uB, format($q$select public.save_party(%L, null, 'customer', 'Other', null, null, null, 0, true)::text$q$, ent)), noaccess);
  r := app_tests.chk(r, 'invoice.refused_before_the_mapping_is_confirmed', app_tests.run_as(uAcc, format($q$select public.record_party_document(%L, 'invoice', %L, null, 'INV-1', 'Diesel supplied', 118000, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '4090'), null, null, 'k0')::text$q$, cust, today - 40, ent)),
    'ERR: The account mapping of this legal entity has not been confirmed yet');
  r := app_tests.chk(r, 'mapping.six_new_roles_are_mapped', (select count(*)::text from public.account_mappings where legal_entity_id = ent and role in ('payable', 'purchase_tax_recoverable', 'cash_loss', 'other_income', 'bank_charges', 'retained_earnings')), '6');
  r := app_tests.chk(r, 'mapping.confirm', app_tests.exec_as(uA, format('select public.confirm_account_mappings(%L)', ent)), 'OK');
  x := app_tests.post(uA, ent, today - 45, 'seed1', jsonb_build_array(app_tests.ln(ent, '1010', 1000000, 0, s1), app_tests.ln(ent, '3010', 0, 1000000)));
  x := app_tests.post(uA, ent, today - 45, 'seed2', jsonb_build_array(app_tests.ln(ent, '1030', 400000, 0, s1), app_tests.ln(ent, '1010', 0, 400000, s1)));
  x := app_tests.post(uA, ent, today - 45, 'seed3', jsonb_build_array(app_tests.ln(ent, '1250', 30000, 0, s1), app_tests.ln(ent, '6180', 20000, 0, s1), app_tests.ln(ent, '1010', 0, 50000, s1)));
  x := app_tests.post(uA, ent, today - 45, 'seed4', jsonb_build_array(app_tests.ln(ent, '1160', 100000, 0, s1), app_tests.ln(ent, '4090', 0, 100000, s1)));
  r := app_tests.chk(r, 'fixture.station_cash_in_ledger', app_tests.p3_bal(ent, '1010'), '550000.00');

  r := app_tests.chk(r, 'tax_code.accountant_cannot_configure', app_tests.run_as(uAcc, format($q$select public.save_tax_code(%L, null, 'VAT18', 'Value added tax', 18, 'both', true)::text$q$, ent)), noaccess);
  r := app_tests.chk(r, 'tax_code.rate_must_be_valid', app_tests.run_as(uFin, format($q$select public.save_tax_code(%L, null, 'VAT18', 'Value added tax', 100, 'both', true)::text$q$, ent)), 'ERR: Enter the rate, from 0 to less than 100 percent');
  tx := app_tests.must(app_tests.run_as(uFin, format($q$select public.save_tax_code(%L, null, 'vat18', 'Value added tax', 18, 'both', true)::text$q$, ent)));
  r := app_tests.chk(r, 'tax_code.saved_in_upper_case_with_its_rate', (select code || '/' || rate_pct::text from public.tax_codes where id = tx), 'VAT18/18.0000');
  r := app_tests.chk(r, 'account.accountant_cannot_add_a_bank_account', app_tests.run_as(uAcc, format($q$select public.save_financial_account(%L, null, 'bank', 'CRDB Main', 'CRDB', '0150', null, true)::text$q$, ent)), noaccess);
  r := app_tests.chk(r, 'account.bank_needs_a_bank_name', app_tests.run_as(uFin, format($q$select public.save_financial_account(%L, null, 'bank', 'CRDB Main', '', '0150', null, true)::text$q$, ent)), 'ERR: Enter the name of the bank');
  bank := app_tests.must(app_tests.run_as(uFin, format($q$select public.save_financial_account(%L, null, 'bank', 'CRDB Main', 'CRDB', '0150', null, true)::text$q$, ent)));
  petty := app_tests.must(app_tests.run_as(uFin, format($q$select public.save_financial_account(%L, null, 'petty_cash', 'Office petty cash', null, null, null, true)::text$q$, ent)));
  r := app_tests.chk(r, 'account.each_gets_its_own_ledger_account', (select string_agg(a.code || ':' || a.subtype, ',' order by a.code) from public.financial_accounts f join public.chart_of_accounts a on a.id = f.account_id where f.legal_entity_id = ent), '1021:cash,1101:bank');
  r := app_tests.chk(r, 'account.duplicate_name_refused', app_tests.run_as(uFin, format($q$select public.save_financial_account(%L, null, 'bank', 'crdb main', 'CRDB', '1', null, true)::text$q$, ent)), 'ERR: An account with this name already exists');

  -- ================= movements of money =================
  t1 := app_tests.must(app_tests.run_as(uAcc, format($q$select public.request_cash_transfer(%L, %L, null, 'cash_in_transit', %L, null, %L, 400000, 0, 'DEP-1', null, 'ct1')::text$q$, ent, today - 10, bank, s1)));
  r := app_tests.chk(r, 'transfer.same_request_returns_the_same_record', app_tests.run_as(uAcc, format($q$select public.request_cash_transfer(%L, %L, null, 'cash_in_transit', %L, null, %L, 400000, 0, 'DEP-1', null, 'ct1')::text$q$, ent, today - 10, bank, s1)), t1::text);
  r := app_tests.chk(r, 'transfer.nothing_posted_before_approval', app_tests.p3_bal(ent, '1101') || '/' || (select status from public.cash_transfers where id = t1), '0.00/pending');
  r := app_tests.chk(r, 'transfer.accountant_cannot_approve', app_tests.run_as(uAcc, format('select public.decide_cash_transfer(%L, true)', t1)), noaccess);
  r := app_tests.chk(r, 'transfer.viewer_cannot_request', app_tests.run_as(uView, format($q$select public.request_cash_transfer(%L, %L, null, 'cash_in_transit', %L, null, %L, 1, 0, null, null, 'ctv')::text$q$, ent, today, bank, s1)), noaccess);
  r := app_tests.chk(r, 'transfer.future_date_refused', app_tests.run_as(uAcc, format($q$select public.request_cash_transfer(%L, %L, null, 'cash_in_transit', %L, null, %L, 1, 0, null, null, 'ctf')::text$q$, ent, today + 1, bank, s1)), 'ERR: The date cannot be in the future');
  r := app_tests.chk(r, 'transfer.same_place_refused', app_tests.run_as(uAcc, format($q$select public.request_cash_transfer(%L, %L, %L, null, %L, null, null, 1, 0, null, null, 'cts')::text$q$, ent, today, bank, bank)), 'ERR: The money must move between two different places');
  r := app_tests.chk(r, 'transfer.station_cash_needs_a_station', app_tests.run_as(uAcc, format($q$select public.request_cash_transfer(%L, %L, null, 'station_cash', %L, null, null, 1, 0, null, null, 'ctn')::text$q$, ent, today, bank)), 'ERR: Choose the station whose cash is moved');
  x := app_tests.run_as(uFin, format('select public.decide_cash_transfer(%L, true)', t1));
  r := app_tests.chk(r, 'transfer.approved_by_another_person_is_posted', x, 'posted');
  r := app_tests.chk(r, 'transfer.deposit_journal', (select app_tests.f3_lines(journal_entry_id) from public.cash_transfers where id = t1), '1101 D 400000.00, 1030 C 400000.00');
  r := app_tests.chk(r, 'transfer.deposit_does_not_touch_revenue', app_tests.p3_bal(ent, '4090'), '-100000.00');
  r := app_tests.chk(r, 'transfer.cannot_be_decided_twice', app_tests.run_as(uA, format('select public.decide_cash_transfer(%L, true)', t1)), 'ERR: This movement has already been decided');
  t2 := app_tests.must(app_tests.run_as(uFin, format($q$select public.request_cash_transfer(%L, %L, %L, null, %L, null, null, 50000, 0, null, 'Petty cash top-up', 'ct2')::text$q$, ent, today - 9, bank, petty)));
  r := app_tests.chk(r, 'transfer.own_request_cannot_be_approved', app_tests.run_as(uFin, format('select public.decide_cash_transfer(%L, true)', t2)), 'ERR: You recorded this yourself. Another person must approve it');
  x := app_tests.run_as(uA, format('select public.decide_cash_transfer(%L, true)', t2));
  r := app_tests.chk(r, 'transfer.petty_cash_top_up', x || '/' || app_tests.p3_bal(ent, '1021') || '/' || app_tests.p3_bal(ent, '1101'), 'posted/50000.00/350000.00');
  t3 := app_tests.must(app_tests.run_as(uAcc, format($q$select public.request_cash_transfer(%L, %L, null, 'cash_in_transit', %L, null, %L, 10000, 0, null, null, 'ct3')::text$q$, ent, today - 8, bank, s1)));
  r := app_tests.chk(r, 'transfer.money_the_ledger_does_not_hold_cannot_move', app_tests.run_as(uFin, format('select public.decide_cash_transfer(%L, true)', t3)),
    'ERR: The ledger holds 0.00 in "Cash deposits and transfers on the way, Fixture S1" and 10000.00 cannot be moved out. Post the station reports first');
  r := app_tests.chk(r, 'transfer.failed_posting_leaves_no_approval', (select count(*)::text || '/' || (select status from public.cash_transfers where id = t3) from public.finance_approvals where subject_id = t3), '0/pending');
  r := app_tests.chk(r, 'transfer.rejection_needs_a_reason', app_tests.run_as(uFin, format('select public.decide_cash_transfer(%L, false)', t3)), 'ERR: A reason is required to reject a movement of money');
  r := app_tests.chk(r, 'transfer.rejected', app_tests.run_as(uFin, format($q$select public.decide_cash_transfer(%L, false, 'No deposit slip')$q$, t3)), 'rejected');
  t4 := app_tests.must(app_tests.run_as(uAcc, format($q$select public.request_cash_transfer(%L, %L, null, 'card_clearing', %L, null, null, 100000, 2500, 'CS1', null, 'ct4')::text$q$, ent, today - 8, bank)));
  x := app_tests.run_as(uFin, format('select public.decide_cash_transfer(%L, true)', t4));
  r := app_tests.chk(r, 'transfer.card_settlement_with_charges', (select app_tests.f3_lines(journal_entry_id) from public.cash_transfers where id = t4), '1101 D 97500.00, 6110 D 2500.00, 1160 C 100000.00');
  r := app_tests.chk(r, 'rule.accountant_cannot_set', app_tests.exec_as(uAcc, format($q$select public.save_approval_rule(%L, 'cash_transfer', 200000)$q$, ent)), noaccess);
  r := app_tests.chk(r, 'rule.set_by_finance_manager', app_tests.exec_as(uFin, format($q$select public.save_approval_rule(%L, 'cash_transfer', 200000)$q$, ent)), 'OK');
  t5 := app_tests.must(app_tests.run_as(uAcc, format($q$select public.request_cash_transfer(%L, %L, null, 'station_cash', %L, null, %L, 300000, 0, 'DEP-2', null, 'ct5')::text$q$, ent, today - 7, bank, s1)));
  x := app_tests.run_as(uFin, format('select public.decide_cash_transfer(%L, true)', t5));
  r := app_tests.chk(r, 'rule.first_of_two_approvals_does_not_post', x || '/' || app_tests.p3_bal(ent, '1010'), 'pending/550000.00');
  r := app_tests.chk(r, 'rule.same_person_cannot_give_both_approvals', app_tests.run_as(uFin, format('select public.decide_cash_transfer(%L, true)', t5)), 'ERR: You have already approved this. A second person must give the other approval');
  x := app_tests.run_as(uA, format('select public.decide_cash_transfer(%L, true)', t5));
  r := app_tests.chk(r, 'rule.second_approval_posts', x || '/' || app_tests.p3_bal(ent, '1010') || '/' || app_tests.p3_bal(ent, '1101'), 'posted/250000.00/747500.00');
  r := app_tests.chk(r, 'transfer.its_journal_cannot_be_reversed_as_a_plain_journal', app_tests.run_as(uFin, format($q$select public.reverse_journal(%L, 'Wrong')::text$q$, (select journal_entry_id from public.cash_transfers where id = t5))),
    'ERR: This journal belongs to a recorded document. Reverse it from the screen of that document so that both stay together');

  -- ================= bank statement and reconciliation =================
  y := jsonb_build_array(jsonb_build_object('date', today - 10, 'description', 'Cash deposit', 'reference', 'DEP-1', 'amount', '400000'),
         jsonb_build_object('date', today - 9, 'description', 'Transfer to petty cash', 'amount', '-50000.00'),
         jsonb_build_object('date', today - 8, 'description', 'Card settlement', 'reference', 'CS1', 'amount', '97500'))::text;
  r := app_tests.chk(r, 'statement.viewer_cannot_import', app_tests.run_as(uView, format($q$select public.import_bank_statement(%L, 'dec.csv', %L::jsonb)::text$q$, bank, y)), noaccess);
  r := app_tests.chk(r, 'statement.petty_cash_has_no_statement', app_tests.run_as(uAcc, format($q$select public.import_bank_statement(%L, 'dec.csv', %L::jsonb)::text$q$, petty, y)), 'ERR: Choose a bank account');
  r := app_tests.chk(r, 'statement.bad_line_refused', app_tests.run_as(uAcc, format($q$select public.import_bank_statement(%L, 'dec.csv', '[{"date":"2026-12-01","description":"x","amount":"0"}]'::jsonb)::text$q$, bank)),
    'ERR: Every line needs a date (YYYY-MM-DD), a description and an amount other than zero with at most two decimals');
  x := app_tests.run_as(uAcc, format($q$select (public.import_bank_statement(%L, 'dec.csv', %L::jsonb) - 'import_id')::text$q$, bank, y));
  r := app_tests.chk(r, 'statement.imported', x, '{"skipped": 0, "imported": 3}');
  x := app_tests.run_as(uAcc, format($q$select (public.import_bank_statement(%L, 'dec.csv', %L::jsonb) - 'import_id')::text$q$, bank, y));
  r := app_tests.chk(r, 'statement.same_file_again_adds_nothing', x || '/' || (select count(*)::text from public.bank_statement_lines where financial_account_id = bank), '{"skipped": 3, "imported": 0}/3');
  r := app_tests.chk(r, 'statement.import_posts_nothing', app_tests.p3_bal(ent, '1101'), '747500.00');
  select id into b1 from public.bank_statement_lines where financial_account_id = bank and reference = 'DEP-1';
  select id into b2 from public.bank_statement_lines where financial_account_id = bank and amount = -50000;
  r := app_tests.chk(r, 'match.amounts_must_agree', app_tests.exec_as(uAcc, format('select public.match_bank_line(%L, array[%L]::uuid[])', b2,
      (select l.id from public.journal_lines l join public.cash_transfers t on t.journal_entry_id = l.journal_entry_id join public.financial_accounts f on f.account_id = l.account_id where t.id = t4 and f.id = bank))),
    'ERR: The ledger lines add up to 97500.00 but the statement line is -50000.00');
  r := app_tests.chk(r, 'match.line_of_another_account_refused', app_tests.exec_as(uAcc, format('select public.match_bank_line(%L, array[%L]::uuid[])', b1,
      (select l.id from public.journal_lines l join public.cash_transfers t on t.journal_entry_id = l.journal_entry_id where t.id = t1 and l.credit > 0))),
    'ERR: A chosen ledger line does not belong to CRDB Main or is already matched');
  r := app_tests.chk(r, 'match.viewer_cannot_match', app_tests.exec_as(uView, format('select public.match_bank_line(%L, array[]::uuid[])', b1)), noaccess);
  r := app_tests.chk(r, 'match.deposit_matched', app_tests.exec_as(uAcc, format('select public.match_bank_line(%L, array[%L]::uuid[])', b1,
      (select l.id from public.journal_lines l join public.cash_transfers t on t.journal_entry_id = l.journal_entry_id where t.id = t1 and l.debit > 0))), 'OK');
  r := app_tests.chk(r, 'match.cannot_be_matched_twice', app_tests.exec_as(uAcc, format('select public.match_bank_line(%L, array[%L]::uuid[])', b1,
      (select l.id from public.journal_lines l join public.cash_transfers t on t.journal_entry_id = l.journal_entry_id where t.id = t1 and l.debit > 0))), 'ERR: This statement line is already matched');
  x := app_tests.run_as(uFin, format($q$select (q->>'ledger_balance') || '/' || (q->>'ledger_unmatched') || '/' || (q->>'statement_unmatched') || '/' || (q->>'expected_bank_balance') || '/' || (q->>'matched_count') from public.bank_reconciliation(%L, %L) q$q$, orgA, bank));
  r := app_tests.chk(r, 'reconciliation.figures', x, '747500.00/347500.00/47500.00/447500.00/1');
  r := app_tests.chk(r, 'reconciliation.matched_movement_cannot_be_reversed', app_tests.run_as(uFin, format($q$select public.reverse_cash_transfer(%L, 'Wrong')::text$q$, t1)), 'ERR: This movement is matched to a bank statement line. Remove the match first');
  r := app_tests.chk(r, 'reconciliation.other_organization_refused', app_tests.run_as(uB, format('select public.bank_reconciliation(%L, %L)::text', orgB, bank)), 'ERR: Account not found');
  r := app_tests.chk(r, 'transfer.accountant_cannot_reverse', app_tests.run_as(uAcc, format($q$select public.reverse_cash_transfer(%L, 'Wrong')::text$q$, t4)), noaccess);
  r := app_tests.chk(r, 'transfer.reversal_needs_a_reason', app_tests.run_as(uFin, format($q$select public.reverse_cash_transfer(%L, ' ')::text$q$, t4)), 'ERR: A reason is required to reverse this');
  perform app_tests.must(app_tests.run_as(uFin, format($q$select public.reverse_cash_transfer(%L, 'Settlement was for another merchant')::text$q$, t4)));
  r := app_tests.chk(r, 'transfer.reversed_restores_both_sides', (select status from public.cash_transfers where id = t4) || '/' || app_tests.p3_bal(ent, '1101') || '/' || app_tests.p3_bal(ent, '1160') || '/' || app_tests.p3_bal(ent, '6110'), 'reversed/650000.00/100000.00/0.00');
  r := app_tests.chk(r, 'transfer.cannot_be_reversed_twice', app_tests.run_as(uFin, format($q$select public.reverse_cash_transfer(%L, 'Again')::text$q$, t4)), 'ERR: Only a posted movement of money can be reversed');

  -- ================= expenses =================
  r := app_tests.chk(r, 'category.accountant_cannot_configure', app_tests.run_as(uAcc, format($q$select public.save_expense_category(%L, null, 'Electricity', (select id from public.chart_of_accounts where legal_entity_id = %L and code = '6040'), true)::text$q$, ent, ent)), noaccess);
  r := app_tests.chk(r, 'category.needs_an_expense_account', app_tests.run_as(uFin, format($q$select public.save_expense_category(%L, null, 'Electricity', (select id from public.chart_of_accounts where legal_entity_id = %L and code = '1010'), true)::text$q$, ent, ent)), 'ERR: Choose an active expense account of this legal entity');
  cat := app_tests.must(app_tests.run_as(uFin, format($q$select public.save_expense_category(%L, null, 'Electricity', (select id from public.chart_of_accounts where legal_entity_id = %L and code = '6040'), true)::text$q$, ent, ent)));
  e1 := (app_tests.run_as(uMgr, format($q$select public.save_expense(%L, null, %L, %L, %L, 118000, %L, 'TANESCO', 'R-77', 'Power bill', 'account', %L, null)->>'id'$q$, ent, s1, cat, today - 5, tx, bank)))::uuid;
  r := app_tests.chk(r, 'expense.tax_inside_the_amount', (select tax_amount::text || '/' || status from public.expenses where id = e1), '18000.00/draft');
  r := app_tests.chk(r, 'expense.station_manager_cannot_record_for_another_station', app_tests.run_as(uMgr, format($q$select public.save_expense(%L, null, %L, %L, %L, 1000, null, 'X', null, 'Y', 'account', %L, null)::text$q$, ent, s2, cat, today, bank)), 'ERR: You are not allowed to record expenses here');
  r := app_tests.chk(r, 'expense.station_manager_cannot_record_for_head_office', app_tests.run_as(uMgr, format($q$select public.save_expense(%L, null, null, %L, %L, 1000, null, 'X', null, 'Y', 'account', %L, null)::text$q$, ent, cat, today, bank)), 'ERR: You are not allowed to record expenses here');
  r := app_tests.chk(r, 'expense.viewer_cannot_record', app_tests.run_as(uView, format($q$select public.save_expense(%L, null, %L, %L, %L, 1000, null, 'X', null, 'Y', 'account', %L, null)::text$q$, ent, s1, cat, today, bank)), 'ERR: You are not allowed to record expenses here');
  r := app_tests.chk(r, 'expense.only_its_author_sends_it', app_tests.exec_as(uAcc, format('select public.submit_expense(%L)', e1)), 'ERR: Only the person who recorded an expense can send it for approval');
  r := app_tests.chk(r, 'expense.draft_cannot_be_decided', app_tests.run_as(uFin, format('select public.decide_expense(%L, true)', e1)), 'ERR: Only an expense waiting for approval can be decided');
  r := app_tests.chk(r, 'expense.sent', app_tests.exec_as(uMgr, format('select public.submit_expense(%L)', e1)), 'OK');
  r := app_tests.chk(r, 'expense.station_manager_cannot_approve', app_tests.run_as(uMgr, format('select public.decide_expense(%L, true)', e1)), 'ERR: You are not allowed to decide this expense');
  x := app_tests.run_as(uFin, format('select public.decide_expense(%L, true)', e1));
  r := app_tests.chk(r, 'expense.approved_and_posted', x, 'posted');
  r := app_tests.chk(r, 'expense.journal_with_tax', (select app_tests.f3_lines(journal_entry_id) from public.expenses where id = e1), '6040 D 100000.00, 1190 D 18000.00, 1101 C 118000.00');
  e2 := (app_tests.run_as(uAcc, format($q$select public.save_expense(%L, null, %L, %L, %L, 118000, %L, 'tanesco', null, 'Power bill again', 'account', %L, null)->>'id'$q$, ent, s1, cat, today - 3, tx, bank)))::uuid;
  r := app_tests.chk(r, 'duplicate.found', (select jsonb_array_length(public.expense_duplicates(ent, e2, 'tanesco', 118000, today - 3, null))::text), '1');
  r := app_tests.chk(r, 'duplicate.needs_an_explanation', app_tests.exec_as(uAcc, format('select public.submit_expense(%L)', e2)), 'ERR: A similar expense is already recorded. Explain why this is not the same expense before sending it');
  r := app_tests.chk(r, 'duplicate.sent_with_an_explanation', app_tests.exec_as(uAcc, format($q$select public.submit_expense(%L, 'Second meter')$q$, e2)), 'OK');
  r := app_tests.chk(r, 'expense.rejection_needs_a_reason', app_tests.run_as(uFin, format('select public.decide_expense(%L, false)', e2)), 'ERR: A reason is required to reject an expense');
  x := app_tests.run_as(uFin, format($q$select public.decide_expense(%L, false, 'Same bill')$q$, e2));
  r := app_tests.chk(r, 'expense.rejected_posts_nothing', x || '/' || app_tests.p3_bal(ent, '1101'), 'rejected/532000.00');
  e3 := (app_tests.run_as(uAcc, format($q$select public.save_expense(%L, null, null, %L, %L, 60000, null, 'Stationery shop', null, 'Paper', 'account', %L, null)->>'id'$q$, ent, cat, today - 2, petty)))::uuid;
  perform app_tests.exec_as(uAcc, format('select public.submit_expense(%L)', e3));
  r := app_tests.chk(r, 'expense.petty_cash_cannot_pay_more_than_it_holds', app_tests.run_as(uFin, format('select public.decide_expense(%L, true)', e3)), 'ERR: Office petty cash holds 50000.00 and cannot pay out 60000.00');
  e4 := (app_tests.run_as(uMgr, format($q$select public.save_expense(%L, null, %L, %L, %L, 20000, null, 'Kiosk', null, 'Bulbs', 'station_cash', null, null)->>'id'$q$, ent, s1, cat, today - 4)))::uuid;
  perform app_tests.exec_as(uMgr, format('select public.submit_expense(%L)', e4));
  x := app_tests.run_as(uFin, format('select public.decide_expense(%L, true)', e4));
  r := app_tests.chk(r, 'expense.station_cash_expense_is_classified_not_paid_again', (select app_tests.f3_lines(journal_entry_id) from public.expenses where id = e4) || ' | cash ' || app_tests.p3_bal(ent, '1010'), '6040 D 20000.00, 6180 C 20000.00 | cash 250000.00');
  e5 := (app_tests.run_as(uMgr, format($q$select public.save_expense(%L, null, %L, %L, %L, 5000, null, 'Kiosk', null, 'Soap', 'station_cash', null, null)->>'id'$q$, ent, s1, cat, today - 1)))::uuid;
  perform app_tests.exec_as(uMgr, format('select public.submit_expense(%L)', e5));
  r := app_tests.chk(r, 'expense.station_cash_expense_needs_a_posted_report', app_tests.run_as(uFin, format('select public.decide_expense(%L, true)', e5)),
    'ERR: Only 0.00 of station cash expenses of this station are awaiting classification. Post the station report that paid for this expense first');
  e6 := (app_tests.run_as(uAcc, format($q$select public.save_expense(%L, null, null, %L, %L, 59000, %L, 'Dar Maintenance Ltd', 'DM-9', 'Pump repair', 'on_credit', null, %L)->>'id'$q$, ent, cat, today - 20, tx, sup)))::uuid;
  perform app_tests.exec_as(uAcc, format('select public.submit_expense(%L)', e6));
  x := app_tests.run_as(uFin, format('select public.decide_expense(%L, true)', e6));
  r := app_tests.chk(r, 'expense.on_credit_raises_the_supplier_debt', (select app_tests.f3_lines(journal_entry_id) from public.expenses where id = e6), '6040 D 50000.00, 1190 D 9000.00, 2010 C 59000.00');
  r := app_tests.chk(r, 'expense.on_credit_creates_one_supplier_invoice', (select count(*)::text || '/' || max(amount)::text || '/' || max(due_date - doc_date)::text from public.party_documents where source_expense_id = e6), '1/59000.00/14');
  r := app_tests.chk(r, 'expense.accountant_cannot_reverse', app_tests.run_as(uAcc, format($q$select public.reverse_expense(%L, 'Wrong')::text$q$, e4)), noaccess);
  perform app_tests.must(app_tests.run_as(uFin, format($q$select public.reverse_expense(%L, 'Wrong station')::text$q$, e4)));
  r := app_tests.chk(r, 'expense.reversed', (select status from public.expenses where id = e4) || '/' || app_tests.p3_bal(ent, '6180') || '/' || app_tests.p3_bal(ent, '6040'), 'reversed/20000.00/150000.00');
  r := app_tests.chk(r, 'expense.posted_expense_cannot_be_changed', app_tests.run_as(uMgr, format($q$select public.save_expense(%L, %L, %L, %L, %L, 1, null, 'TANESCO', null, 'x', 'account', %L, null)::text$q$, ent, e1, s1, cat, today, bank)), 'ERR: Only a draft can be changed');
  tpl := app_tests.must(app_tests.run_as(uFin, format($q$select public.save_expense_template(%L, null, 'Office rent', %L, null, 'Landlord', 500000, 1, true)::text$q$, ent, cat)));
  perform app_tests.must(app_tests.run_as(uAcc, format('select public.expense_from_template(%L, %L)::text', tpl, today)));
  r := app_tests.chk(r, 'recurring.creates_a_draft_not_a_posting', (select status || '/' || amount::text || '/' || expense_date::text from public.expenses where template_id = tpl), 'draft/500000.00/' || date_trunc('month', today)::date::text);
  r := app_tests.chk(r, 'recurring.once_per_month', app_tests.run_as(uAcc, format('select public.expense_from_template(%L, %L)::text', tpl, today)), 'ERR: Office rent has already been recorded for ' || mname);
  r := app_tests.chk(r, 'expense.station_manager_sees_only_station_expenses', app_tests.run_as(uMgr, 'select count(*)::text || ''/'' || count(*) filter (where station_id is null)::text from public.expenses'), '4/0');
  r := app_tests.chk(r, 'expense.list_for_station_manager', app_tests.run_as(uMgr, format($q$select (public.expense_list(%L)->>'count')$q$, orgA)), '4');
  r := app_tests.chk(r, 'expense.other_organization_sees_nothing', app_tests.run_as(uB, 'select count(*)::text from public.expenses'), '0');
  r := app_tests.chk(r, 'expense.direct_write_refused', app_tests.exec_as(uA, format($q$update public.expenses set status = 'posted' where id = %L$q$, e3)), 'ERR: permission denied for table expenses');

  -- ================= customers and suppliers =================
  rev0 := app_tests.p3_bal(ent, '4090');
  r := app_tests.chk(r, 'invoice.stock_account_refused', app_tests.run_as(uAcc, format($q$select public.record_party_document(%L, 'invoice', %L, null, 'X', 'Fuel', 1000, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '1310'), null, null, 'kx')::text$q$, sup, today, ent)),
    'ERR: The account Petrol inventory cannot be used here. Stock value changes only by posting deliveries, and money accounts only by payments');
  inv1 := app_tests.must(app_tests.run_as(uAcc, format($q$select public.record_party_document(%L, 'invoice', %L, null, 'INV-1', 'Diesel supplied', 118000, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '4090'), %L, null, 'k1')::text$q$, cust, today - 40, ent, tx)));
  r := app_tests.chk(r, 'invoice.customer_invoice_journal', (select app_tests.f3_lines(journal_entry_id) || ' | due in ' || (due_date - doc_date)::text from public.party_documents where id = inv1), '1200 D 118000.00, 4090 C 100000.00, 2100 C 18000.00 | due in 30');
  r := app_tests.chk(r, 'invoice.same_number_refused', app_tests.run_as(uAcc, format($q$select public.record_party_document(%L, 'invoice', %L, null, 'inv-1', 'Diesel supplied', 118000, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '4090'), null, null, 'k1b')::text$q$, cust, today - 40, ent)), 'ERR: Invoice inv-1 of Kilimanjaro Transport has already been recorded');
  r := app_tests.chk(r, 'invoice.same_request_posts_once', app_tests.run_as(uAcc, format($q$select public.record_party_document(%L, 'invoice', %L, null, 'INV-1', 'Diesel supplied', 118000, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '4090'), %L, null, 'k1')::text$q$, cust, today - 40, ent, tx)) || '/' || app_tests.p3_bal(ent, '1200'), inv1::text || '/118000.00');
  inv2 := app_tests.must(app_tests.run_as(uAcc, format($q$select public.record_party_document(%L, 'invoice', %L, null, 'INV-2', 'Lubricants', 50000, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '4090'), null, null, 'k2')::text$q$, cust, today - 2, ent)));
  rev0 := app_tests.p3_bal(ent, '4090');
  r := app_tests.chk(r, 'receipt.cannot_set_more_than_the_payment', app_tests.run_as(uAcc, format($q$select public.record_party_payment(%L, %L, 10000, %L, 'R0', 'p0', %L::jsonb)::text$q$, cust, today - 1, bank, jsonb_build_array(jsonb_build_object('document_id', inv1, 'amount', 30000))::text)), 'ERR: The amounts set against invoices are more than the payment');
  pay1 := app_tests.must(app_tests.run_as(uAcc, format($q$select public.record_party_payment(%L, %L, 100000, %L, 'RCPT-1', 'p1', %L::jsonb)::text$q$, cust, today - 1, bank, jsonb_build_array(jsonb_build_object('document_id', inv1, 'amount', 100000))::text)));
  r := app_tests.chk(r, 'receipt.reduces_the_debt_without_new_sales', (select app_tests.f3_lines(journal_entry_id) from public.party_documents where id = pay1) || ' | ' || app_tests.p3_bal(ent, '1200') || ' | sales unchanged ' || (app_tests.p3_bal(ent, '4090') = rev0)::text,
    '1101 D 100000.00, 1200 C 100000.00 | 68000.00 | sales unchanged true');
  r := app_tests.chk(r, 'receipt.cannot_settle_more_than_is_open', app_tests.run_as(uAcc, format($q$select public.record_party_payment(%L, %L, 30000, %L, 'R2', 'p2', %L::jsonb)::text$q$, cust, today - 1, bank, jsonb_build_array(jsonb_build_object('document_id', inv1, 'amount', 30000))::text)), 'ERR: Invoice INV-1 has only 18000.00 open');
  x := app_tests.run_as(uAcc, format($q$select (q->'rows'->0->>'not_due') || '/' || (q->'rows'->0->>'d30') || '/' || (q->'rows'->0->>'d60') || '/' || (q->'totals'->>'balance') || '/' || (q->'totals'->>'ledger') || '/' || (q->'totals'->>'not_assigned') from public.party_aging(%L, %L, 'receivable') q$q$, orgA, ent));
  r := app_tests.chk(r, 'aging.receivables_by_age_and_equal_to_the_ledger', x, '50000.00/18000.00/0.00/68000.00/68000.00/0.00');
  r := app_tests.chk(r, 'aging.station_manager_refused', app_tests.run_as(uMgr, format($q$select public.party_aging(%L, %L, 'receivable')::text$q$, orgA, ent)), 'ERR: Select a legal entity you can view');
  r := app_tests.chk(r, 'aging.other_organization_refused', app_tests.run_as(uB, format($q$select public.party_aging(%L, %L, 'receivable')::text$q$, orgA, ent)), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'invoice.settled_invoice_cannot_be_reversed', app_tests.run_as(uFin, format($q$select public.reverse_party_document(%L, 'Wrong')::text$q$, inv1)), 'ERR: Payments or credits have been set against this invoice. Reverse them first');
  r := app_tests.chk(r, 'receipt.accountant_cannot_reverse', app_tests.run_as(uAcc, format($q$select public.reverse_party_document(%L, 'Wrong')::text$q$, pay1)), noaccess);
  sinv := app_tests.must(app_tests.run_as(uAcc, format($q$select public.record_party_document(%L, 'invoice', %L, null, 'SI-1', 'Fuel delivery invoice', 1000000, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '2020'), null, null, 'k5')::text$q$, sup, today - 30, ent)));
  r := app_tests.chk(r, 'supplier.invoice_clears_goods_received_not_invoiced', (select app_tests.f3_lines(journal_entry_id) from public.party_documents where id = sinv) || ' | ' || app_tests.p3_bal(ent, '2010'), '2020 D 1000000.00, 2010 C 1000000.00 | -1059000.00');
  spay := app_tests.must(app_tests.run_as(uAcc, format($q$select public.record_party_payment(%L, %L, 400000, %L, 'TT-1', 'p5', %L::jsonb)::text$q$, sup, today - 1, bank, jsonb_build_array(jsonb_build_object('document_id', sinv, 'amount', 400000))::text)));
  r := app_tests.chk(r, 'supplier.payment_waits_for_approval', (select status from public.party_documents where id = spay) || '/' || app_tests.p3_bal(ent, '2010') || '/' || app_tests.p3_bal(ent, '1101'), 'pending/-1059000.00/632000.00');
  r := app_tests.chk(r, 'supplier.accountant_cannot_approve_a_payment', app_tests.run_as(uAcc, format('select public.decide_supplier_payment(%L, true)', spay)), noaccess);
  x := app_tests.run_as(uFin, format('select public.decide_supplier_payment(%L, true)', spay));
  r := app_tests.chk(r, 'supplier.payment_reduces_payables', x || ' | ' || (select app_tests.f3_lines(journal_entry_id) from public.party_documents where id = spay) || ' | ' || app_tests.p3_bal(ent, '2010') || ' | open ' || public.party_open(sinv)::text,
    'posted | 2010 D 400000.00, 1101 C 400000.00 | -659000.00 | open 600000.00');
  x := app_tests.run_as(uAcc, format($q$select (q->'rows'->0->>'d30') || '/' || (q->'totals'->>'balance') || '/' || (q->'totals'->>'ledger') || '/' || (q->'totals'->>'not_assigned') from public.party_aging(%L, %L, 'payable') q$q$, orgA, ent));
  r := app_tests.chk(r, 'aging.payables_equal_the_ledger', x, '659000.00/659000.00/659000.00/0.00');
  r := app_tests.chk(r, 'supplier.expense_invoice_is_reversed_from_the_expense', app_tests.run_as(uFin, format($q$select public.reverse_party_document(%L, 'Wrong')::text$q$, (select party_document_id from public.expenses where id = e6))), 'ERR: This invoice came from an expense. Reverse the expense instead');
  perform app_tests.must(app_tests.run_as(uFin, format($q$select public.reverse_party_document(%L, 'Cheque returned unpaid')::text$q$, pay1)));
  r := app_tests.chk(r, 'receipt.reversal_reopens_the_invoice', (select status from public.party_documents where id = pay1) || '/' || public.party_open(inv1)::text || '/' || app_tests.p3_bal(ent, '1200'), 'reversed/118000.00/168000.00');
  x := app_tests.run_as(uAcc, format($q$select (q->>'balance') || '/' || jsonb_array_length(q->'rows') || '/' || (q->'rows'->0->>'doc_type') || '/' || (q->'rows'->0->>'status') || '/' || (select r->>'balance' from jsonb_array_elements(q->'rows') r where r->>'number' = 'INV-2') from public.party_statement(%L, %L) q$q$, orgA, cust));
  r := app_tests.chk(r, 'statement.customer_documents_with_running_balance', x, '168000.00/3/payment/reversed/168000.00');
  r := app_tests.chk(r, 'statement.other_organization_refused', app_tests.run_as(uB, format('select public.party_statement(%L, %L)::text', orgB, cust)), 'ERR: Record not found');
  x := app_tests.run_as(uAcc, format($q$select jsonb_array_length(q)::text || '/' || (select r->>'balance' from jsonb_array_elements(q) r where r->>'name' = 'Kilimanjaro Transport') from public.party_list(%L, %L, 'customer') q$q$, orgA, ent));
  r := app_tests.chk(r, 'party_list.customers_with_balance', x, '1/168000.00');
  x := app_tests.run_as(uAcc, format($q$select jsonb_array_length(public.cash_transfer_list(%L, %L))::text || '/' || jsonb_array_length(public.cash_transfer_list(%L, %L, 'posted'))::text$q$, orgA, ent, orgA, ent));
  r := app_tests.chk(r, 'transfer_list.all_and_posted', x, '5/3');
  x := app_tests.run_as(uAcc, format($q$select (q->>'posted_count') || '/' || (q->>'posted_total') || '/' || (q->>'waiting_approval') || '/' || jsonb_array_length(q->'by_category') from public.expense_summary(%L, %L, %L, %L) q$q$, orgA, today - 60, today, ent));
  r := app_tests.chk(r, 'expense_summary.figures', x, '2/150000.00/2/1');
  x := app_tests.run_as(uMgr, format($q$select jsonb_array_length(q->'stations')::text || '/' || (q->>'can_create_entity') || '/' || (q->'stations'->0->>'can_create') from public.expense_setup(%L, %L) q$q$, orgA, ent));
  r := app_tests.chk(r, 'expense_setup.station_manager_sees_own_station_only', x, '1/false/true');
  x := app_tests.run_as(uFin, format($q$select (select s->>'balance' from jsonb_array_elements(q->'stations') s where s->>'station_name' = 'Fixture S1') || '/' || jsonb_array_length(q->'rows') || '/' || (q->>'can_approve') from public.writeoff_list(%L, %L) q$q$, orgA, ent));
  r := app_tests.chk(r, 'writeoff_list.before_any_write_off', x, '30000.00/0/true');
  x := app_tests.run_as(uFin, format($q$select jsonb_array_length(q->'financial_accounts')::text || '/' || (q->>'mapping_confirmed') || '/' || (q->'can'->>'cash.configure') from public.fin_setup(%L, %L) q$q$, orgA, ent));
  r := app_tests.chk(r, 'fin_setup.finance_manager', x, '2/true/true');
  x := app_tests.run_as(uFin, format($q$select jsonb_array_length(q->'years')::text || '/' || (q->>'can_manage') from public.year_end_status(%L, %L) q$q$, orgA, ent));
  r := app_tests.chk(r, 'year_end_status.two_years_listed', x, '2/true');
  r := app_tests.chk(r, 'party.station_manager_sees_no_customer_documents', app_tests.run_as(uMgr, 'select count(*)::text from public.party_documents'), '0');

  -- ================= write-off of differences under review =================
  r := app_tests.chk(r, 'writeoff.cannot_exceed_what_is_under_review', app_tests.run_as(uAcc, format($q$select public.request_difference_writeoff(%L, 'cash_shortage', %L, 40000, null, 'Shortage confirmed by count')::text$q$, s1, today)), 'ERR: Only 30000.00 of shortages are under review at Fixture S1');
  r := app_tests.chk(r, 'writeoff.no_overs_to_write_back', app_tests.run_as(uAcc, format($q$select public.request_difference_writeoff(%L, 'over', %L, 1000, null, 'Over confirmed by count')::text$q$, s1, today)), 'ERR: Only 0.00 of overs are under review at Fixture S1');
  r := app_tests.chk(r, 'writeoff.needs_an_explanation', app_tests.run_as(uAcc, format($q$select public.request_difference_writeoff(%L, 'cash_shortage', %L, 30000, null, 'short')::text$q$, s1, today)), 'ERR: Explain the write-off in at least 10 characters');
  w1 := app_tests.must(app_tests.run_as(uAcc, format($q$select public.request_difference_writeoff(%L, 'cash_shortage', %L, 30000, null, 'Shortage confirmed by count')::text$q$, s1, today)));
  r := app_tests.chk(r, 'writeoff.nothing_expensed_before_approval', app_tests.p3_bal(ent, '6150') || '/' || app_tests.p3_bal(ent, '1250'), '0.00/30000.00');
  r := app_tests.chk(r, 'writeoff.pending_amount_is_reserved', app_tests.run_as(uAcc, format($q$select public.request_difference_writeoff(%L, 'cash_shortage', %L, 1000, null, 'Shortage confirmed by count')::text$q$, s1, today)), 'ERR: Only 0.00 of shortages are under review at Fixture S1');
  r := app_tests.chk(r, 'writeoff.accountant_cannot_approve', app_tests.run_as(uAcc, format('select public.decide_difference_writeoff(%L, true)', w1)), noaccess);
  x := app_tests.run_as(uFin, format('select public.decide_difference_writeoff(%L, true)', w1));
  r := app_tests.chk(r, 'writeoff.approved_by_another_person_is_posted', x || ' | ' || (select app_tests.f3_lines(journal_entry_id) from public.difference_writeoffs where id = w1), 'posted | 6150 D 30000.00, 1250 C 30000.00');

  -- ================= reports =================
  x := app_tests.run_as(uFin, format($q$select (q->>'opening') || '/' || (q->>'net_change') || '/' || (q->>'closing') || '/' || (q->>'reconciles') from public.cash_flow_statement(%L, %L, %L, %L) q$q$, orgA, today - 60, today, ent));
  r := app_tests.chk(r, 'cash_flow.reconciles_to_money_in_the_ledger', x, '0.00/432000.00/432000.00/true');
  r := app_tests.chk(r, 'cash_flow.equals_cash_and_bank_accounts', (app_tests.p3_bal(ent, '1010')::numeric + app_tests.p3_bal(ent, '1021')::numeric + app_tests.p3_bal(ent, '1030')::numeric + app_tests.p3_bal(ent, '1101')::numeric)::text, '432000.00');
  x := app_tests.run_as(uFin, format($q$select string_agg((l->>'label') || ' ' || (l->>'amount'), ', ' order by l->>'label') from public.cash_flow_statement(%L, %L, %L, %L) q, jsonb_array_elements(q->'activities') a, jsonb_array_elements(a->'lines') l$q$, orgA, today - 60, today, ent));
  r := app_tests.chk(r, 'cash_flow.lines', x, 'Differences under review and other -30000.00, Operating expenses -120000.00, Owners 1000000.00, Stock and suppliers -400000.00, Taxes -18000.00');
  r := app_tests.chk(r, 'cash_flow.station_manager_refused', app_tests.run_as(uMgr, format('select public.cash_flow_statement(%L, %L, %L, %L)::text', orgA, today - 60, today, ent)), 'ERR: You do not have access to this information');
  x := app_tests.run_as(uFin, format($q$select (q->>'tax_on_sales') || '/' || (q->>'tax_on_purchases') || '/' || (q->>'net_for_period') || '/' || jsonb_array_length(q->'by_code') from public.tax_report(%L, %L, %L, %L) q$q$, orgA, ent, today - 60, today));
  r := app_tests.chk(r, 'tax_report.figures', x, '18000.00/27000.00/-9000.00/2');
  x := app_tests.run_as(uFin, format($q$select (q->>'total_money') || '/' || (select s->>'cash' from jsonb_array_elements(q->'stations') s where s->>'station_name' = 'Fixture S1') || '/' || (q->>'pending_transfers') from public.cash_overview(%L, %L) q$q$, orgA, ent));
  r := app_tests.chk(r, 'cash_overview.figures', x, '432000.00/250000.00/0');
  x := app_tests.run_as(uFin, format($q$select count(*)::text || '/' || count(*) filter (where (i->>'can_decide')::boolean)::text from jsonb_array_elements(public.pending_approvals(%L, %L)->'rows') i$q$, orgA, ent));
  r := app_tests.chk(r, 'pending_approvals.finance_manager', x, '2/2');
  x := app_tests.run_as(uAcc, format($q$select count(*)::text || '/' || count(*) filter (where (i->>'can_decide')::boolean)::text from jsonb_array_elements(public.pending_approvals(%L, %L)->'rows') i$q$, orgA, ent));
  r := app_tests.chk(r, 'pending_approvals.accountant_sees_but_cannot_decide', x, '2/0');
  r := app_tests.chk(r, 'pending_approvals.other_organization_refused', app_tests.run_as(uB, format('select public.pending_approvals(%L, %L)::text', orgA, ent)), 'ERR: Select a legal entity you can view');
  x := app_tests.run_as(uA, format($q$select jsonb_array_length(q->'entities')::text || '/' || (q->'total'->>'revenue') from public.consolidated_statements(%L, %L, %L) q$q$, orgA, today - 60, today));
  r := app_tests.chk(r, 'combined.one_entity_total_equals_its_revenue', x, '1/250000.00');

  -- ================= closing, locking, year end =================
  x := app_tests.run_as(uFin, format($q$select (q->>'ready') || '/' || (select i->>'detail' from jsonb_array_elements(q->'items') i where i->>'key' = 'expenses') || '/' || (select i->>'ok' from jsonb_array_elements(q->'items') i where i->>'key' = 'trial_balance') from public.closing_checklist(%L, %L) q$q$, orgA, pnow));
  r := app_tests.chk(r, 'closing.checklist_counts_open_expenses', x, 'false/' || (select count(*) from public.expenses e where e.legal_entity_id = ent and e.status in ('draft', 'submitted', 'approved') and e.expense_date >= date_trunc('month', today)::date) || ' still open/true');
  r := app_tests.chk(r, 'closing.period_with_open_expenses_cannot_be_closed', app_tests.exec_as(uFin, format($q$select public.set_period_status(%L, 'closed')$q$, pnow)), 'ERR: ' || mname || ' cannot be closed yet. Not done: Expenses of the period are decided and posted');
  r := app_tests.chk(r, 'lock.open_period_cannot_be_locked', app_tests.exec_as(uFin, format('select public.lock_period(%L)', pjan)), 'ERR: Close the period before locking it');
  r := app_tests.chk(r, 'lock.closed', app_tests.exec_as(uFin, format($q$select public.set_period_status(%L, 'closed')$q$, pjan)), 'OK');
  r := app_tests.chk(r, 'lock.accountant_cannot_lock', app_tests.exec_as(uAcc, format('select public.lock_period(%L)', pjan)), 'ERR: You are not allowed to lock periods');
  r := app_tests.chk(r, 'lock.locked', app_tests.exec_as(uFin, format('select public.lock_period(%L)', pjan)), 'OK');
  r := app_tests.chk(r, 'lock.locked_period_cannot_be_reopened', app_tests.exec_as(uFin, format($q$select public.set_period_status(%L, 'open')$q$, pjan)), 'ERR: A locked period cannot be changed');
  r := app_tests.chk(r, 'lock.nothing_posts_into_a_locked_period', app_tests.post(uA, ent, make_date(yr - 1, 1, 15), 'locked', jsonb_build_array(app_tests.ln(ent, '1100', 10, 0), app_tests.ln(ent, '3010', 0, 10))), 'ERR: The accounting period January ' || (yr - 1) || ' is closed');
  x := app_tests.post(uA, ent, make_date(yr - 1, 12, 15), 'py1', jsonb_build_array(app_tests.ln(ent, '1100', 100000, 0), app_tests.ln(ent, '4090', 0, 100000)));
  x := app_tests.post(uA, ent, make_date(yr - 1, 12, 16), 'py2', jsonb_build_array(app_tests.ln(ent, '6030', 30000, 0), app_tests.ln(ent, '1100', 0, 30000)));
  r := app_tests.chk(r, 'year_end.year_not_ended_refused', app_tests.run_as(uFin, format('select public.post_year_end_close(%L, %L)::text', ent, yr)), 'ERR: The year ' || yr || ' has not ended yet');
  r := app_tests.chk(r, 'year_end.accountant_refused', app_tests.run_as(uAcc, format('select public.post_year_end_close(%L, %L)::text', ent, yr - 1)), noaccess);
  own := app_tests.must(app_tests.run_as(uFin, format('select public.post_year_end_close(%L, %L)::text', ent, yr - 1)));
  r := app_tests.chk(r, 'year_end.entry_moves_the_result_to_retained_earnings', app_tests.f3_lines(own), '4090 D 100000.00, 6030 C 30000.00, 3020 C 70000.00');
  r := app_tests.chk(r, 'year_end.once_per_year', app_tests.run_as(uFin, format('select public.post_year_end_close(%L, %L)::text', ent, yr - 1)), 'ERR: The year ' || (yr - 1) || ' has already been closed');
  x := app_tests.run_as(uFin, format($q$select (q->'totals'->>'net_profit') from public.profit_and_loss(%L, %L, %L, %L) q$q$, orgA, make_date(yr - 1, 1, 1), make_date(yr - 1, 12, 31), ent));
  r := app_tests.chk(r, 'year_end.profit_and_loss_of_the_closed_year_still_shows_its_result', x, '70000.00');
  x := app_tests.run_as(uFin, format($q$select (q->'totals'->>'balanced') || '/' || (q->>'result_to_date') || '/' || (q->'totals'->>'equity') from public.balance_sheet(%L, %L, %L) q$q$, orgA, make_date(yr - 1, 12, 31), ent));
  r := app_tests.chk(r, 'year_end.balance_sheet_balanced_with_the_result_in_equity', x, 'true/0.00/70000.00');
  r := app_tests.chk(r, 'year_end.entry_cannot_be_reversed_as_a_plain_journal', app_tests.run_as(uFin, format($q$select public.reverse_journal(%L, 'Wrong')::text$q$, own)), 'ERR: A year-end closing entry cannot be reversed here');

  -- ================= baseline and exposure =================
  r := app_tests.chk(r, 'baseline.every_fixture_journal_balances', (select count(*)::text from (select journal_entry_id from public.journal_lines where organization_id = orgA group by 1 having sum(debit) <> sum(credit)) q), '0');
  r := app_tests.chk(r, 'baseline.demo_journals_unchanged', (select (count(*) - j0)::text from public.journal_entries where organization_id = demo), '0');
  r := app_tests.chk(r, 'baseline.demo_november_revenue', (select sum(l.credit - l.debit)::text from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id where l.organization_id = demo and a.account_type = 'revenue' and l.entry_date between '2026-11-01' and '2026-11-30'), '2438382710.00');
  r := app_tests.chk(r, 'baseline.no_new_document_in_the_demonstration_organization', (select ((select count(*) from public.expenses where organization_id = demo) + (select count(*) from public.cash_transfers where organization_id = demo) + (select count(*) from public.party_documents where organization_id = demo))::text), '0');
  r := app_tests.chk(r, 'exposure.anonymous_cannot_call', app_tests.run_anon(format('select public.cash_overview(%L, %L)::text', orgA, ent)), 'ERR: permission denied for function cash_overview');
  r := app_tests.chk(r, 'exposure.internal_posting_function_not_callable', app_tests.run_as(uA, format('select public.fin_post_expense(%L)::text', e3)), 'ERR: permission denied for function fin_post_expense');
  r := app_tests.chk(r, 'exposure.new_tables_have_row_level_security', (select count(*)::text from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity), '0');
  r := app_tests.chk(r, 'exposure.no_write_grant_on_new_tables', (select count(*)::text from information_schema.role_table_grants g where g.table_schema = 'public' and g.grantee in ('anon', 'authenticated') and g.privilege_type <> 'SELECT'
      and g.table_name in ('approval_rules', 'finance_approvals', 'tax_codes', 'financial_accounts', 'parties', 'party_documents', 'party_allocations', 'cash_transfers', 'bank_statement_imports', 'bank_statement_lines', 'bank_line_matches', 'expense_categories', 'expense_templates', 'expenses', 'difference_writeoffs')), '0');

  select count(*) filter (where (e->>'ok')::boolean), count(*) filter (where not (e->>'ok')::boolean) into pass, fail from jsonb_array_elements(r) e;
  raise exception 'TEST_RESULTS %', jsonb_build_object('passed', pass, 'failed', fail,
    'failures', coalesce((select jsonb_agg(e) from jsonb_array_elements(r) e where not (e->>'ok')::boolean), '[]'::jsonb))::text;
end $fn$;

revoke execute on all functions in schema app_tests from public, anon, authenticated;
