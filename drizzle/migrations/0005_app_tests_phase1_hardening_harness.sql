-- Phase 1 hardening test harness.
-- Run (database owner):  select app_tests.phase1_hardening();
-- The function builds isolated fixtures (two organizations, two legal entities in one of them, four stations,
-- nine people with different grants), runs every check as the real `authenticated` role with that person's identity,
-- then ALWAYS raises 'TEST_RESULTS {json}', so the transaction is rolled back and nothing is kept.
-- The demo organization is only read.

create schema if not exists app_tests;
revoke all on schema app_tests from public, anon, authenticated;

create or replace function app_tests.run_as(_uid uuid, _sql text) returns text language plpgsql as $fn$
declare _out text;
begin
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', _uid, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', _uid::text, true);
    set local role authenticated;
    execute _sql into _out;
    reset role;
    return coalesce(_out, '<null>');
  exception when others then
    reset role;
    return 'ERR: ' || sqlerrm;
  end;
end $fn$;

-- Runs a statement that returns nothing (plain insert, or a call to a function returning void).
create or replace function app_tests.exec_as(_uid uuid, _sql text) returns text language plpgsql as $fn$
begin
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', _uid, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', _uid::text, true);
    set local role authenticated;
    execute _sql;
    reset role;
    return 'OK';
  exception when others then
    reset role;
    return 'ERR: ' || sqlerrm;
  end;
end $fn$;

create or replace function app_tests.run_anon(_sql text) returns text language plpgsql as $fn$
declare _out text;
begin
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    perform set_config('request.jwt.claim.sub', '', true);
    set local role anon;
    execute _sql into _out;
    reset role;
    return coalesce(_out, '<null>');
  exception when others then
    reset role;
    return 'ERR: ' || sqlerrm;
  end;
end $fn$;

create or replace function app_tests.run_owner(_sql text) returns text language plpgsql as $fn$
declare _out text;
begin
  begin
    execute _sql into _out;
    return coalesce(_out, '<null>');
  exception when others then
    return 'ERR: ' || sqlerrm;
  end;
end $fn$;

-- Appends one result. Passes only when the outcome equals, or LIKE-matches, the specific expected value.
create or replace function app_tests.chk(_acc jsonb, _id text, _got text, _want text) returns jsonb language sql immutable as $fn$
  select _acc || jsonb_build_array(jsonb_build_object('id', _id, 'ok', coalesce(_got = _want or _got like _want, false),
                                                      'got', left(_got, 200), 'want', _want))
$fn$;

create or replace function app_tests.ln(_entity uuid, _code text, _dr numeric, _cr numeric,
  _station uuid default null, _product uuid default null, _qty numeric default null) returns jsonb language sql stable as $fn$
  select jsonb_strip_nulls(jsonb_build_object(
    'account_id', (select a.id from public.chart_of_accounts a where a.legal_entity_id = _entity and a.code = _code),
    'debit', nullif(_dr, 0), 'credit', nullif(_cr, 0), 'station_id', _station, 'product_id', _product, 'quantity', _qty))
$fn$;

create or replace function app_tests.post(_uid uuid, _entity uuid, _date date, _key text, _lines jsonb) returns text language sql as $fn$
  select app_tests.run_as(_uid, format('select public.post_manual_journal(%L, %L, %L, %L::jsonb, %L, %L)::text',
                                       _entity, _date, 'Fixture ' || _key, _lines, 'fixture', _key))
$fn$;

create or replace function app_tests.phase1_hardening() returns void language plpgsql as $fn$
declare
  r jsonb := '[]'::jsonb;
  uA uuid := 'f0000000-0000-4000-8000-000000000001';   -- owner of organization A
  uFin uuid := 'f0000000-0000-4000-8000-000000000002'; -- finance manager, legal entity A1 only
  uAcc uuid := 'f0000000-0000-4000-8000-000000000003'; -- accountant, station S11 only
  uMgr uuid := 'f0000000-0000-4000-8000-000000000004'; -- station manager, station S12 only (no finance rights)
  uDir uuid := 'f0000000-0000-4000-8000-000000000005'; -- director of organization A
  uView uuid := 'f0000000-0000-4000-8000-000000000006';-- read-only viewer of organization A
  uB uuid := 'f0000000-0000-4000-8000-000000000007';   -- owner of organization B
  uOut uuid := 'f0000000-0000-4000-8000-000000000008'; -- confirmed account, member of nothing
  uUnv uuid := 'f0000000-0000-4000-8000-000000000009'; -- unconfirmed account
  uAdm uuid := 'f0000000-0000-4000-8000-00000000000a';
  uAdmUnv uuid := 'f0000000-0000-4000-8000-00000000000b';
  uLook1 uuid := 'f0000000-0000-4000-8000-00000000000c';
  uLook2 uuid := 'f0000000-0000-4000-8000-00000000000d';
  uLook3 uuid := 'f0000000-0000-4000-8000-00000000000e';
  demo uuid := 'd0000000-0000-4000-8000-000000000001';
  orgA uuid; orgB uuid; entA1 uuid; entA2 uuid; entB1 uuid; s11 uuid; s12 uuid; s21 uuid; sb1 uuid; pA uuid; pB uuid;
  today date := (now() at time zone 'Africa/Dar_es_Salaam')::date;
  m0 date; m1 date; pm0 date;
  rOwner uuid; rFin uuid; rAcc uuid; rMgr uuid; rDir uuid; rView uuid;
  tFin text; tAcc text; tMgr text; tDir text; tView text; tok text; t text;
  mView uuid; mA uuid; j1 text; j5 text; j6 text; rev5 text;
  dA text; dFin text; dAcc text; x text; pass int; fail int;
begin
  m0 := date_trunc('month', today::timestamp)::date;
  m1 := (m0 + interval '1 month - 1 day')::date;
  pm0 := (m0 - interval '1 month')::date;
  select id into rOwner from public.roles where key = 'organization_owner' and organization_id is null;
  select id into rFin from public.roles where key = 'finance_manager' and organization_id is null;
  select id into rAcc from public.roles where key = 'accountant' and organization_id is null;
  select id into rMgr from public.roles where key = 'station_manager' and organization_id is null;
  select id into rDir from public.roles where key = 'director' and organization_id is null;
  select id into rView from public.roles where key = 'viewer' and organization_id is null;

  -- ---------- fixtures: people (no sign-in accounts are created; the profile link is checked only at commit, which never happens)
  set constraints public.profiles_id_fkey deferred;
  perform set_config('app.audit_source', 'test_fixture', true);
  insert into public.profiles (id, email, full_name, email_verified) values
    (uA, 'owner.a@fixture.test', 'Owner A', true), (uFin, 'fin.a1@fixture.test', 'Finance A1', true),
    (uAcc, 'acc.s11@fixture.test', 'Accountant S11', true), (uMgr, 'mgr.s12@fixture.test', 'Manager S12', true),
    (uDir, 'director.a@fixture.test', 'Director A', true), (uView, 'viewer.a@fixture.test', 'Viewer A', true),
    (uB, 'owner.b@fixture.test', 'Owner B', true), (uOut, 'outsider@fixture.test', 'Outsider', true),
    (uUnv, 'unverified@fixture.test', 'Unverified', false);

  -- ---------- fixtures: organizations, legal entities, stations (created by the owners through the app's own paths)
  r := app_tests.chk(r, 'org.create.unverified_refused', app_tests.run_as(uUnv, $q$select public.create_organization('Nope')::text$q$), 'ERR: Confirm your email address first');
  orgA := app_tests.run_as(uA, $q$select public.create_organization('Fixture Org A', 'Fixture A1 Ltd')::text$q$)::uuid;
  orgB := app_tests.run_as(uB, $q$select public.create_organization('Fixture Org B', 'Fixture B1 Ltd')::text$q$)::uuid;
  select id into entA1 from public.legal_entities where organization_id = orgA;
  select id into entB1 from public.legal_entities where organization_id = orgB;
  r := app_tests.chk(r, 'write.owner.add_legal_entity', app_tests.exec_as(uA, format($q$insert into public.legal_entities (organization_id, name) values (%L, 'Fixture A2 Ltd')$q$, orgA)), 'OK');
  r := app_tests.chk(r, 'write.owner.add_stations', app_tests.exec_as(uA, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'S11', 'Fixture S11'), (%L, %L, 'S12', 'Fixture S12')$q$, orgA, entA1, orgA, entA1)), 'OK');
  select id into entA2 from public.legal_entities where organization_id = orgA and name = 'Fixture A2 Ltd';
  perform app_tests.exec_as(uA, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'S21', 'Fixture S21')$q$, orgA, entA2));
  perform app_tests.exec_as(uB, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'SB1', 'Fixture SB1')$q$, orgB, entB1));
  select id into s11 from public.stations where organization_id = orgA and code = 'S11';
  select id into s12 from public.stations where organization_id = orgA and code = 'S12';
  select id into s21 from public.stations where organization_id = orgA and code = 'S21';
  select id into sb1 from public.stations where organization_id = orgB and code = 'SB1';
  select id into pA from public.fuel_products where organization_id = orgA and code = 'PMS';
  select id into pB from public.fuel_products where organization_id = orgB and code = 'PMS';
  perform public.ensure_periods(e.id, pm0, m1) from public.legal_entities e where e.organization_id in (orgA, orgB);
  select m.id into mA from public.organization_members m where m.organization_id = orgA and m.user_id = uA;

  r := app_tests.chk(r, 'chart.new_accounts_seeded', (select count(*)::text from public.chart_of_accounts where legal_entity_id = entA2 and code in ('4900','6900','7010')), '3');
  r := app_tests.chk(r, 'write.station.cross_org_entity_refused', app_tests.exec_as(uA, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'BAD', 'Bad')$q$, orgA, entB1)), 'ERR: insert or update on table "stations" violates foreign key constraint%');
  r := app_tests.chk(r, 'write.station.other_org_refused', app_tests.exec_as(uA, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'BAD', 'Bad')$q$, orgB, entB1)), 'ERR: new row violates row-level security policy for table "stations"');
  r := app_tests.chk(r, 'write.entity.currency_not_settable', app_tests.exec_as(uA, format($q$insert into public.legal_entities (organization_id, name, currency_code) values (%L, 'USD Ltd', 'USD')$q$, orgA)), 'ERR: permission denied for table legal_entities');

  -- ---------- invitations (accepted ones build the remaining grants)
  tFin := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, %L)', orgA, 'fin.a1@fixture.test', rFin, entA1));
  tAcc := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, null, %L)', orgA, 'ACC.S11@fixture.test', rAcc, s11));
  tMgr := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, null, %L)', orgA, 'mgr.s12@fixture.test', rMgr, s12));
  tDir := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L)', orgA, 'director.a@fixture.test', rDir));
  tView := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L)', orgA, 'viewer.a@fixture.test', rView));
  r := app_tests.chk(r, 'invite.wrong_email_refused', app_tests.run_as(uOut, format('select public.accept_invitation(%L)::text', tFin)), 'ERR: This invitation was sent to a different email address');
  r := app_tests.chk(r, 'invite.accept.entity_scope', app_tests.run_as(uFin, format('select public.accept_invitation(%L)::text', tFin)), orgA::text);
  r := app_tests.chk(r, 'invite.accept.station_scope_case_insensitive_email', app_tests.run_as(uAcc, format('select public.accept_invitation(%L)::text', tAcc)), orgA::text);
  r := app_tests.chk(r, 'invite.accept.manager', app_tests.run_as(uMgr, format('select public.accept_invitation(%L)::text', tMgr)), orgA::text);
  r := app_tests.chk(r, 'invite.accept.director', app_tests.run_as(uDir, format('select public.accept_invitation(%L)::text', tDir)), orgA::text);
  r := app_tests.chk(r, 'invite.accept.viewer', app_tests.run_as(uView, format('select public.accept_invitation(%L)::text', tView)), orgA::text);
  r := app_tests.chk(r, 'invite.reuse_refused', app_tests.run_as(uFin, format('select public.accept_invitation(%L)::text', tFin)), 'ERR: This invitation has already been used');
  r := app_tests.chk(r, 'invite.unknown_token_refused', app_tests.run_as(uOut, $q$select public.accept_invitation('not-a-token')::text$q$), 'ERR: Invitation not found');
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L)', orgA, 'outsider@fixture.test', rView));
  update public.invitations set expires_at = now() - interval '1 minute' where token_hash = encode(sha256(convert_to(tok, 'utf8')), 'hex');
  r := app_tests.chk(r, 'invite.expired_refused', app_tests.run_as(uOut, format('select public.accept_invitation(%L)::text', tok)), 'ERR: This invitation has expired');
  r := app_tests.chk(r, 'invite.expired_status_shown_to_public_lookup', app_tests.run_anon(format('select status from public.get_invitation(%L)', tok)), 'expired');
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L)', orgA, 'outsider@fixture.test', rView));
  r := app_tests.chk(r, 'invite.revoke_by_non_manager_refused', app_tests.exec_as(uView, format('select public.revoke_invitation(%L)', (select id from public.invitations where token_hash = encode(sha256(convert_to(tok, 'utf8')), 'hex')))), 'ERR: Not allowed');
  r := app_tests.chk(r, 'invite.revoke_by_owner', app_tests.exec_as(uA, format('select public.revoke_invitation(%L)', (select id from public.invitations where token_hash = encode(sha256(convert_to(tok, 'utf8')), 'hex')))), 'OK');
  r := app_tests.chk(r, 'invite.revoked_refused', app_tests.run_as(uOut, format('select public.accept_invitation(%L)::text', tok)), 'ERR: This invitation was cancelled');
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L)', orgA, 'unverified@fixture.test', rView));
  r := app_tests.chk(r, 'invite.unconfirmed_email_refused', app_tests.run_as(uUnv, format('select public.accept_invitation(%L)::text', tok)), 'ERR: Confirm your email address before accepting an invitation');
  r := app_tests.chk(r, 'invite.by_viewer_refused', app_tests.run_as(uView, format('select public.create_invitation(%L, %L, %L)', orgA, 'x@fixture.test', rView)), 'ERR: You are not allowed to invite people');
  r := app_tests.chk(r, 'invite.by_other_org_owner_refused', app_tests.run_as(uB, format('select public.create_invitation(%L, %L, %L)', orgA, 'x@fixture.test', rView)), 'ERR: You are not allowed to invite people');
  r := app_tests.chk(r, 'invite.entity_of_other_org_refused', app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, %L)', orgA, 'x@fixture.test', rView, entB1)), 'ERR: Scope mismatch: legal entity does not belong to this organization');
  r := app_tests.chk(r, 'invite.station_of_other_org_refused', app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, null, %L)', orgA, 'x@fixture.test', rView, sb1)), 'ERR: Scope mismatch: station does not belong to this organization');
  r := app_tests.chk(r, 'invite.station_not_in_entity_refused', app_tests.run_as(uA, format('select public.create_invitation(%L, %L, %L, %L, %L)', orgA, 'x@fixture.test', rView, entA1, s21)), 'ERR: Scope mismatch: station does not belong to this legal entity');

  -- ---------- privilege escalation
  select m.id into mView from public.organization_members m where m.organization_id = orgA and m.user_id = uView;
  r := app_tests.chk(r, 'escalate.director_grants_owner_refused', app_tests.run_as(uDir, format('select public.assign_member_role(%L, %L)::text', mView, rOwner)), 'ERR: You cannot grant a role with more access than your own');
  r := app_tests.chk(r, 'escalate.director_invites_owner_refused', app_tests.run_as(uDir, format('select public.create_invitation(%L, %L, %L)', orgA, 'x@fixture.test', rOwner)), 'ERR: You cannot grant a role with more access than your own');
  r := app_tests.chk(r, 'escalate.director_removes_owner_refused', app_tests.exec_as(uDir, format('select public.remove_member_role(mr.id) from (select id from public.member_roles where member_id = %L and role_id = %L) mr', mA, rOwner)), 'ERR: You cannot remove a role with more access than your own');
  r := app_tests.chk(r, 'escalate.self_grant_by_finance_refused', app_tests.run_as(uFin, format('select public.assign_member_role(m.id, %L)::text from public.organization_members m where m.user_id = %L and m.organization_id = %L', rOwner, uFin, orgA)), 'ERR: Not allowed');
  r := app_tests.chk(r, 'escalate.other_org_owner_refused', app_tests.run_as(uB, format('select public.assign_member_role(%L, %L)::text', mView, rView)), 'ERR: Not allowed');
  r := app_tests.chk(r, 'escalate.last_owner_kept', app_tests.exec_as(uA, format('select public.remove_member_role(mr.id) from (select id from public.member_roles where member_id = %L and role_id = %L) mr', mA, rOwner)), 'ERR: An organization must keep at least one owner');
  r := app_tests.chk(r, 'escalate.own_status_change_refused', app_tests.exec_as(uDir, format($q$select public.set_member_status(m.id, 'active') from public.organization_members m where m.user_id = %L and m.organization_id = %L$q$, uDir, orgA)), 'ERR: You cannot change your own access');
  r := app_tests.chk(r, 'escalate.assign_scope_mismatch_refused', app_tests.run_as(uA, format('select public.assign_member_role(%L, %L, %L, %L)::text', mView, rView, entA1, s21)), 'ERR: Scope mismatch: station does not belong to this legal entity');
  r := app_tests.chk(r, 'escalate.direct_role_insert_refused', app_tests.exec_as(uDir, format('insert into public.member_roles (organization_id, member_id, role_id) values (%L, %L, %L)', orgA, mView, rOwner)), 'ERR: permission denied for table member_roles');
  r := app_tests.chk(r, 'escalate.direct_membership_insert_refused', app_tests.exec_as(uOut, format('insert into public.organization_members (organization_id, user_id) values (%L, %L)', orgA, uOut)), 'ERR: permission denied for table organization_members');
  r := app_tests.chk(r, 'escalate.self_verify_email_refused', app_tests.run_as(uUnv, format('with x as (update public.profiles set email_verified = true where id = %L returning id) select count(*)::text from x', uUnv)), 'ERR: permission denied for table profiles');
  r := app_tests.chk(r, 'integrity.owner_level_role_scope_mismatch_blocked_by_constraint', app_tests.run_owner(format('with x as (insert into public.member_roles (organization_id, member_id, role_id, legal_entity_id, station_id) values (%L, %L, %L, %L, %L) returning id) select count(*)::text from x', orgA, mView, rView, entA1, s21)), 'ERR: insert or update on table "member_roles" violates foreign key constraint "member_roles_station_in_entity_fkey"');

  -- ---------- has_permission scope validation (before the fix these mismatches returned true)
  r := app_tests.chk(r, 'perm.before_fix_expression_trusted_entity_from_other_org', app_tests.run_as(uFin, format($q$select (%L::uuid in (select public.perm_entity_ids('ledger.view')))::text$q$, entA1)), 'true');
  r := app_tests.chk(r, 'perm.entity_with_wrong_org_false', app_tests.run_as(uFin, format($q$select public.has_permission(%L, 'ledger.view', %L)::text$q$, orgB, entA1)), 'false');
  r := app_tests.chk(r, 'perm.station_with_wrong_org_false', app_tests.run_as(uAcc, format($q$select public.has_permission(%L, 'ledger.view', null, %L)::text$q$, orgB, s11)), 'false');
  r := app_tests.chk(r, 'perm.station_not_in_entity_false', app_tests.run_as(uFin, format($q$select public.has_permission(%L, 'ledger.view', %L, %L)::text$q$, orgA, entA1, s21)), 'false');
  r := app_tests.chk(r, 'perm.consistent_scope_true', app_tests.run_as(uFin, format($q$select public.has_permission(%L, 'ledger.view', %L, %L)::text$q$, orgA, entA1, s11)), 'true');
  r := app_tests.chk(r, 'perm.other_entity_same_org_false', app_tests.run_as(uFin, format($q$select public.has_permission(%L, 'ledger.view', %L)::text$q$, orgA, entA2)), 'false');
  r := app_tests.chk(r, 'perm.sibling_station_false', app_tests.run_as(uAcc, format($q$select public.has_permission(%L, 'ledger.view', null, %L)::text$q$, orgA, s12)), 'false');

  -- ---------- journals (current month unless stated)
  j1 := app_tests.post(uA, entA1, m0, 'J1', jsonb_build_array(
          app_tests.ln(entA1, '1010', 1000.00, 0, s11), app_tests.ln(entA1, '4010', 0, 1000.00, s11, pA, 10),
          app_tests.ln(entA1, '5010', 900.00, 0, s11, pA, 10), app_tests.ln(entA1, '1310', 0, 900.00, s11, pA, 10)));
  perform app_tests.post(uA, entA1, m0, 'J2', jsonb_build_array(app_tests.ln(entA1, '6010', 30.33, 0, s11), app_tests.ln(entA1, '1100', 0, 30.33, s11)));
  perform app_tests.post(uA, entA1, m0, 'J3', jsonb_build_array(
          app_tests.ln(entA1, '1010', 2000.50, 0, s12), app_tests.ln(entA1, '4020', 0, 2000.50, s12, pA, 20.5),
          app_tests.ln(entA1, '5020', 1800.25, 0, s12), app_tests.ln(entA1, '1320', 0, 1800.25, s12)));
  perform app_tests.post(uA, entA1, m0, 'J4', jsonb_build_array(
          app_tests.ln(entA1, '6160', 10.10, 0), app_tests.ln(entA1, '7010', 5.05, 0), app_tests.ln(entA1, '6900', 2.02, 0),
          app_tests.ln(entA1, '4900', 0, 7.07), app_tests.ln(entA1, '1100', 0, 10.10)));
  j5 := app_tests.post(uA, entA1, m0, 'J5', jsonb_build_array(app_tests.ln(entA1, '6170', 40.00, 0), app_tests.ln(entA1, '1100', 0, 40.00)));
  j6 := app_tests.post(uA, entA2, m0, 'J6', jsonb_build_array(app_tests.ln(entA2, '1010', 4000.00, 0, s21), app_tests.ln(entA2, '4010', 0, 4000.00, s21, pA, 40)));
  perform app_tests.post(uA, entA1, pm0, 'J7', jsonb_build_array(
          app_tests.ln(entA1, '1010', 500.00, 0, s11), app_tests.ln(entA1, '4010', 0, 500.00, s11, pA, 5),
          app_tests.ln(entA1, '5010', 450.00, 0, s11), app_tests.ln(entA1, '1310', 0, 450.00, s11)));
  perform app_tests.post(uB, entB1, m0, 'JB', jsonb_build_array(app_tests.ln(entB1, '1010', 9999.00, 0, sb1), app_tests.ln(entB1, '4010', 0, 9999.00, sb1, pB, 99)));
  r := app_tests.chk(r, 'post.valid_journals_posted', (select count(*)::text from public.journal_entries where organization_id in (orgA, orgB)), '8');
  r := app_tests.chk(r, 'post.by_entity_finance_manager_allowed', (app_tests.post(uFin, entA1, m0, 'JF', jsonb_build_array(app_tests.ln(entA1, '1100', 1.00, 0), app_tests.ln(entA1, '1020', 0, 1.00))) ~ '^[0-9a-f-]{36}$')::text, 'true');
  r := app_tests.chk(r, 'post.cross_entity_account_refused', app_tests.post(uA, entA1, m0, 'X1', jsonb_build_array(app_tests.ln(entA2, '1010', 5, 0), app_tests.ln(entA1, '4010', 0, 5))), 'ERR: A line uses an account that is not an active account of this legal entity');
  r := app_tests.chk(r, 'post.cross_entity_station_refused', app_tests.post(uA, entA1, m0, 'X2', jsonb_build_array(app_tests.ln(entA1, '1010', 5, 0, s21), app_tests.ln(entA1, '4010', 0, 5))), 'ERR: A line uses a station that does not belong to this legal entity');
  r := app_tests.chk(r, 'post.cross_tenant_product_refused', app_tests.post(uA, entA1, m0, 'X3', jsonb_build_array(app_tests.ln(entA1, '1010', 5, 0), app_tests.ln(entA1, '4010', 0, 5, null, pB, 1))), 'ERR: A line uses a product that does not belong to this organization');
  r := app_tests.chk(r, 'post.cross_tenant_refused', app_tests.post(uB, entA1, m0, 'X4', jsonb_build_array(app_tests.ln(entA1, '1010', 5, 0), app_tests.ln(entA1, '4010', 0, 5))), 'ERR: You are not allowed to post journals for this legal entity');
  r := app_tests.chk(r, 'post.other_entity_by_entity_scoped_user_refused', app_tests.post(uFin, entA2, m0, 'X5', jsonb_build_array(app_tests.ln(entA2, '1010', 5, 0), app_tests.ln(entA2, '4010', 0, 5))), 'ERR: You are not allowed to post journals for this legal entity');
  r := app_tests.chk(r, 'post.by_viewer_refused', app_tests.post(uView, entA1, m0, 'X6', jsonb_build_array(app_tests.ln(entA1, '1010', 5, 0), app_tests.ln(entA1, '4010', 0, 5))), 'ERR: You are not allowed to post journals for this legal entity');
  r := app_tests.chk(r, 'post.by_station_scoped_accountant_refused', app_tests.post(uAcc, entA1, m0, 'X7', jsonb_build_array(app_tests.ln(entA1, '1010', 5, 0, s11), app_tests.ln(entA1, '4010', 0, 5, s11))), 'ERR: You are not allowed to post journals for this legal entity');
  r := app_tests.chk(r, 'post.unbalanced_refused', app_tests.post(uA, entA1, m0, 'X8', jsonb_build_array(app_tests.ln(entA1, '1010', 5.01, 0), app_tests.ln(entA1, '4010', 0, 5))), 'ERR: Journal does not balance: debits 5.01 and credits 5');
  r := app_tests.chk(r, 'post.three_decimals_refused', app_tests.post(uA, entA1, m0, 'X9', jsonb_build_array(app_tests.ln(entA1, '1010', 5.001, 0), app_tests.ln(entA1, '4010', 0, 5.001))), 'ERR: Each line needs exactly one positive amount, a debit or a credit');
  r := app_tests.chk(r, 'post.duplicate_event_refused', app_tests.post(uA, entA1, m0, 'J2', jsonb_build_array(app_tests.ln(entA1, '6010', 30.33, 0, s11), app_tests.ln(entA1, '1100', 0, 30.33, s11))), 'ERR: This source event has already been posted');
  r := app_tests.chk(r, 'post.no_period_refused', app_tests.post(uA, entA1, date '1999-01-01', 'X10', jsonb_build_array(app_tests.ln(entA1, '1010', 5, 0), app_tests.ln(entA1, '4010', 0, 5))), 'ERR: No accounting period exists for 1999-01-01');
  r := app_tests.chk(r, 'post.engine_not_callable_by_users', app_tests.run_as(uA, format($q$select public.post_journal(%L, %L, 'x', 'x', 'x', '[]'::jsonb, null)::text$q$, entA1, m0)), 'ERR: permission denied for function post_journal');
  r := app_tests.chk(r, 'post.direct_line_insert_refused', app_tests.run_as(uA, format('with x as (insert into public.journal_lines (organization_id, legal_entity_id, journal_entry_id, line_no, account_id, entry_date, debit) select %L, %L, %L, 99, a.id, %L, 1 from public.chart_of_accounts a where a.legal_entity_id = %L limit 1 returning id) select count(*)::text from x', orgA, entA1, j1, m0, entA1)), 'ERR: permission denied for table journal_lines');
  r := app_tests.chk(r, 'immutable.entry_update_by_user_refused', app_tests.run_as(uA, format($q$with x as (update public.journal_entries set description = 'x' where id = %L returning id) select count(*)::text from x$q$, j1)), 'ERR: permission denied for table journal_entries');
  r := app_tests.chk(r, 'immutable.entry_update_by_database_owner_refused', app_tests.run_owner(format($q$with x as (update public.journal_entries set description = 'x' where id = %L returning id) select count(*)::text from x$q$, j1)), 'ERR: Posted ledger records are created only by the posting engine and are never edited');
  r := app_tests.chk(r, 'immutable.line_update_by_database_owner_refused', app_tests.run_owner(format('with x as (update public.journal_lines set debit = debit + 1 where journal_entry_id = %L and debit > 0 returning id) select count(*)::text from x', j1)), 'ERR: Posted ledger records are created only by the posting engine and are never edited');
  r := app_tests.chk(r, 'immutable.line_delete_by_database_owner_refused', app_tests.run_owner(format('with x as (delete from public.journal_lines where journal_entry_id = %L returning id) select count(*)::text from x', j1)), 'ERR: Posted ledger records cannot be deleted');
  r := app_tests.chk(r, 'immutable.entry_delete_by_database_owner_refused', app_tests.run_owner(format('with x as (delete from public.journal_entries where id = %L returning id) select count(*)::text from x', j1)), 'ERR: Posted ledger records cannot be deleted');
  r := app_tests.chk(r, 'integrity.journal_line_station_of_other_entity_blocked_by_constraint', (select (count(*) = 2)::text from pg_constraint where conname in ('journal_lines_entity_station_fkey', 'journal_lines_org_entity_fkey') and convalidated), 'true');
  r := app_tests.chk(r, 'idempotency.unique_source_reference_constraint_present', (select count(*)::text from pg_constraint where conrelid = 'public.posting_events'::regclass and contype = 'u' and pg_get_constraintdef(oid) like '%(legal_entity_id, source_type, source_id)%'), '1');
  r := app_tests.chk(r, 'audit.fixture_changes_recorded', (select (count(*) > 10)::text from public.audit_logs where organization_id = orgA and source = 'test_fixture'), 'true');
  r := app_tests.chk(r, 'audit.update_by_database_owner_refused', app_tests.run_owner(format($q$with x as (update public.audit_logs set action = 'x' where organization_id = %L returning id) select count(*)::text from x$q$, orgA)), 'ERR: audit_logs is append-only');
  r := app_tests.chk(r, 'audit.delete_by_database_owner_refused', app_tests.run_owner(format('with x as (delete from public.audit_logs where organization_id = %L returning id) select count(*)::text from x', orgA)), 'ERR: audit_logs is append-only');
  r := app_tests.chk(r, 'audit.hidden_from_viewer', app_tests.run_as(uView, format('select count(*)::text from public.audit_logs where organization_id = %L', orgA)), '0');
  r := app_tests.chk(r, 'audit.hidden_from_other_org', app_tests.run_as(uB, format('select count(*)::text from public.audit_logs where organization_id = %L', orgA)), '0');

  -- close the current period of legal entity A2 (owner), so period status differs by scope
  r := app_tests.chk(r, 'period.close_by_owner', app_tests.exec_as(uA, format($q$select public.set_period_status(p.id, 'closed') from public.accounting_periods p where p.legal_entity_id = %L and p.start_date = %L$q$, entA2, m0)), 'OK');
  r := app_tests.chk(r, 'post.closed_period_refused', app_tests.post(uA, entA2, m0, 'X11', jsonb_build_array(app_tests.ln(entA2, '1010', 5, 0), app_tests.ln(entA2, '4010', 0, 5))), 'ERR: The accounting period % is closed');
  r := app_tests.chk(r, 'period.close_by_viewer_refused', app_tests.exec_as(uView, format($q$select public.set_period_status(p.id, 'closed') from public.accounting_periods p where p.legal_entity_id = %L and p.start_date = %L$q$, entA1, m0)), 'ERR: Not allowed');

  -- ---------- financial figures against independently calculated expected values (full current month)
  dA := format('public.dashboard_overview(%L, %L, %L)', orgA, m0, m1);
  dFin := dA; dAcc := dA;
  r := app_tests.chk(r, 'fin.owner.revenue', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'revenue'$q$), '7000.50');
  r := app_tests.chk(r, 'fin.owner.cost_of_sales', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'cost_of_sales'$q$), '2700.25');
  r := app_tests.chk(r, 'fin.owner.gross_profit', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'gross_profit'$q$), '4300.25');
  r := app_tests.chk(r, 'fin.owner.operating_expenses_exclude_financing_and_tax', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'operating_expenses'$q$), '70.33');
  r := app_tests.chk(r, 'fin.owner.operating_profit', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'operating_profit'$q$), '4229.92');
  r := app_tests.chk(r, 'fin.owner.other_income', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'other_income'$q$), '7.07');
  r := app_tests.chk(r, 'fin.owner.other_expenses', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'other_expenses'$q$), '2.02');
  r := app_tests.chk(r, 'fin.owner.financing_expenses', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'financing_expenses'$q$), '10.10');
  r := app_tests.chk(r, 'fin.owner.profit_before_tax', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'profit_before_tax'$q$), '4224.87');
  r := app_tests.chk(r, 'fin.owner.income_tax_expense', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'income_tax_expense'$q$), '5.05');
  r := app_tests.chk(r, 'fin.owner.net_profit_after_tax', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'net_profit_after_tax'$q$), '4219.82');
  r := app_tests.chk(r, 'fin.owner.income_tax_recorded', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'income_tax_recorded'$q$), 'true');
  r := app_tests.chk(r, 'fin.owner.gross_margin_pct', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'gross_margin_pct'$q$), '61.43');
  r := app_tests.chk(r, 'fin.owner.litres_three_decimals', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'litres_sold'$q$), '70.500');
  r := app_tests.chk(r, 'fin.owner.fuel_margin_per_litre', app_tests.run_as(uA, 'select ' || dA || $q$->'pl'->>'fuel_margin_per_litre'$q$), '61.00');
  r := app_tests.chk(r, 'fin.owner.station_total_equals_operating_profit', app_tests.run_as(uA, 'select ' || dA || $q$->'station_total'->>'operating_profit'$q$), '4229.92');
  r := app_tests.chk(r, 'fin.owner.station_rows', app_tests.run_as(uA, 'select (select string_agg(coalesce(s->>$q$code$q$, $q$HQ$q$) || $q$=$q$ || (s->>$q$operating_profit$q$) || $q$@$q$ || coalesce(s->>$q$operating_margin_pct$q$, $q$-$q$), $q$ $q$) from jsonb_array_elements(' || dA || $q$->'stations') s)$q$), 'S11=69.67@6.97 S12=200.25@10.01 S21=4000.00@100.00 HQ=-40.00@-');
  r := app_tests.chk(r, 'fin.owner.journal_count', app_tests.run_as(uA, 'select ' || dA || $q$->'meta'->>'journal_count'$q$), '7');
  r := app_tests.chk(r, 'fin.owner.cash_and_bank', app_tests.run_as(uA, 'select ' || dA || $q$->'balances'->>'cash_and_bank'$q$), '7420.07');
  r := app_tests.chk(r, 'fin.owner.status_provisional_while_any_entity_open', app_tests.run_as(uA, 'select ' || dA || $q$->'meta'->>'status'$q$), 'provisional');
  r := app_tests.chk(r, 'fin.owner.comparison_basis', app_tests.run_as(uA, 'select ' || dA || $q$->'comparison'->>'basis'$q$), 'previous_calendar_month');
  r := app_tests.chk(r, 'fin.owner.comparison_dates', app_tests.run_as(uA, 'select (' || dA || $q$->'comparison'->>'from') || '..' || ($q$ || dA || $q$->'comparison'->>'to')$q$), pm0::text || '..' || (m0 - 1)::text);
  r := app_tests.chk(r, 'fin.owner.previous_revenue', app_tests.run_as(uA, 'select ' || dA || $q$->'previous'->>'revenue'$q$), '500.00');
  r := app_tests.chk(r, 'fin.owner.revenue_change_pct', app_tests.run_as(uA, 'select ' || dA || $q$->'change'->>'revenue_pct'$q$), '1300.1');
  r := app_tests.chk(r, 'fin.owner.profit_before_tax_change_pct', app_tests.run_as(uA, 'select ' || dA || $q$->'change'->>'profit_before_tax_pct'$q$), '8349.7');
  r := app_tests.chk(r, 'fin.owner.values_are_text_not_json_numbers', app_tests.run_as(uA, 'select jsonb_typeof(' || dA || $q$->'pl'->'revenue')$q$), 'string');

  -- same organization, restricted to legal entity A1 (finance manager): head-office entries of A1 included, A2 excluded
  r := app_tests.chk(r, 'scope.entity.revenue', app_tests.run_as(uFin, 'select ' || dFin || $q$->'pl'->>'revenue'$q$), '3000.50');
  r := app_tests.chk(r, 'scope.entity.profit_before_tax_includes_head_office', app_tests.run_as(uFin, 'select ' || dFin || $q$->'pl'->>'profit_before_tax'$q$), '224.87');
  r := app_tests.chk(r, 'scope.entity.net_profit_after_tax', app_tests.run_as(uFin, 'select ' || dFin || $q$->'pl'->>'net_profit_after_tax'$q$), '219.82');
  r := app_tests.chk(r, 'scope.entity.journal_count', app_tests.run_as(uFin, 'select ' || dFin || $q$->'meta'->>'journal_count'$q$), '6');
  r := app_tests.chk(r, 'scope.entity.stations_listed', app_tests.run_as(uFin, 'select (select string_agg(coalesce(s->>$q$code$q$, $q$HQ$q$), $q$,$q$) from jsonb_array_elements(' || dFin || $q$->'stations') s)$q$), 'S11,S12,HQ');
  r := app_tests.chk(r, 'scope.entity.other_entity_refused', app_tests.run_as(uFin, format('select public.dashboard_overview(%L, %L, %L, _entity => %L)::text', orgA, m0, m1, entA2)), 'ERR: You do not have access to this legal entity');
  r := app_tests.chk(r, 'scope.entity.station_of_other_entity_refused', app_tests.run_as(uFin, format('select public.dashboard_overview(%L, %L, %L, _station => %L)::text', orgA, m0, m1, s21)), 'ERR: You do not have access to this station');

  -- restricted to station S11 (accountant): no sibling station, no head office, and metadata limited to the same scope
  r := app_tests.chk(r, 'scope.station.revenue', app_tests.run_as(uAcc, 'select ' || dAcc || $q$->'pl'->>'revenue'$q$), '1000.00');
  r := app_tests.chk(r, 'scope.station.operating_profit', app_tests.run_as(uAcc, 'select ' || dAcc || $q$->'pl'->>'operating_profit'$q$), '69.67');
  r := app_tests.chk(r, 'scope.station.no_financing_or_tax_from_head_office', app_tests.run_as(uAcc, 'select (' || dAcc || $q$->'pl'->>'financing_expenses') || '/' || ($q$ || dAcc || $q$->'pl'->>'income_tax_expense') || '/' || ($q$ || dAcc || $q$->'pl'->>'income_tax_recorded')$q$), '0.00/0.00/false');
  r := app_tests.chk(r, 'scope.station.before_fix_expression_counted_whole_organization', (select count(*)::text from public.journal_entries where organization_id = orgA and entry_date between m0 and m1), '7');
  r := app_tests.chk(r, 'scope.station.journal_count_metadata_scoped', app_tests.run_as(uAcc, 'select ' || dAcc || $q$->'meta'->>'journal_count'$q$), '2');
  r := app_tests.chk(r, 'scope.station.includes_unallocated_false', app_tests.run_as(uAcc, 'select ' || dAcc || $q$->'scope'->>'includes_unallocated'$q$), 'false');
  r := app_tests.chk(r, 'scope.station.stations_listed', app_tests.run_as(uAcc, 'select (select string_agg(coalesce(s->>$q$code$q$, $q$HQ$q$), $q$,$q$) from jsonb_array_elements(' || dAcc || $q$->'stations') s)$q$), 'S11');
  r := app_tests.chk(r, 'scope.station.monthly_chart_scoped', app_tests.run_as(uAcc, 'select (select string_agg(m->>$q$revenue$q$, $q$,$q$ order by m->>$q$month$q$) from jsonb_array_elements(' || dAcc || $q$->'monthly') m where (m->>'revenue')::numeric <> 0)$q$), '500.00,1000.00');
  r := app_tests.chk(r, 'scope.station.previous_month_scoped', app_tests.run_as(uAcc, 'select ' || dAcc || $q$->'previous'->>'revenue'$q$), '500.00');
  r := app_tests.chk(r, 'scope.station.sibling_station_refused', app_tests.run_as(uAcc, format('select public.dashboard_overview(%L, %L, %L, _station => %L)::text', orgA, m0, m1, s12)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'scope.station.period_status_of_own_entity_only', app_tests.run_as(uAcc, 'select ' || dAcc || $q$->'meta'->>'status'$q$), 'provisional');
  r := app_tests.chk(r, 'scope.owner.entity_filter_status_finalized_for_closed_entity', app_tests.run_as(uA, format($q$select public.dashboard_overview(%L, %L, %L, _entity => %L)->'meta'->>'status'$q$, orgA, m0, m1, entA2)), 'finalized');
  r := app_tests.chk(r, 'scope.owner.station_filter_revenue_and_zero_cost_margin', app_tests.run_as(uA, format($q$select (d->'pl'->>'revenue') || '/' || (d->'pl'->>'gross_margin_pct') || '/' || coalesce(d->'change'->>'revenue_pct', 'none') from (select public.dashboard_overview(%L, %L, %L, _station => %L) d) q$q$, orgA, m0, m1, s21)), '4000.00/100.00/none');
  r := app_tests.chk(r, 'fin.zero_denominators_give_no_ratio', app_tests.run_as(uA, format($q$select coalesce(d->'pl'->>'gross_margin_pct', 'none') || '/' || coalesce(d->'pl'->>'fuel_margin_per_litre', 'none') || '/' || coalesce(d->'change'->>'revenue_pct', 'none') || '/' || (d->'meta'->>'journal_count') || '/' || (d->'meta'->>'status') from (select public.dashboard_overview(%L, %L, %L) d) q$q$, orgA, pm0 - 40, pm0 - 35)), 'none/none/none/0/provisional');

  -- unauthorized aggregate and metadata access
  r := app_tests.chk(r, 'scope.outsider_refused', app_tests.run_as(uOut, 'select ' || dA || '::text'), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'scope.other_org_owner_refused', app_tests.run_as(uB, 'select ' || dA || '::text'), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'scope.member_without_finance_rights_refused', app_tests.run_as(uMgr, 'select ' || dA || '::text'), 'ERR: You do not have access to this information');
  r := app_tests.chk(r, 'scope.anonymous_refused', app_tests.run_anon('select ' || dA || '::text'), 'ERR: permission denied for function dashboard_overview');
  r := app_tests.chk(r, 'scope.mismatch.entity_of_other_org', app_tests.run_as(uA, format('select public.dashboard_overview(%L, %L, %L, _entity => %L)::text', orgA, m0, m1, entB1)), 'ERR: Scope mismatch: legal entity does not belong to this organization');
  r := app_tests.chk(r, 'scope.mismatch.station_of_other_org', app_tests.run_as(uA, format('select public.dashboard_overview(%L, %L, %L, _station => %L)::text', orgA, m0, m1, sb1)), 'ERR: Scope mismatch: station does not belong to this organization');
  r := app_tests.chk(r, 'scope.mismatch.station_not_in_entity', app_tests.run_as(uA, format('select public.dashboard_overview(%L, %L, %L, %L, %L)::text', orgA, m0, m1, entA1, s21)), 'ERR: Scope mismatch: station does not belong to this legal entity');
  r := app_tests.chk(r, 'scope.mismatch.own_org_with_foreign_station', app_tests.run_as(uB, format('select public.dashboard_overview(%L, %L, %L, _station => %L)::text', orgB, m0, m1, s11)), 'ERR: Scope mismatch: station does not belong to this organization');
  r := app_tests.chk(r, 'scope.invalid_range_refused', app_tests.run_as(uA, format('select public.dashboard_overview(%L, %L, %L)::text', orgA, m1, m0)), 'ERR: Invalid date range');

  -- ledger drill-down functions
  r := app_tests.chk(r, 'ledger.station.totals', app_tests.run_as(uAcc, format($q$select total_debit || '/' || total_credit || '/' || net_debit || '/' || line_count from public.ledger_totals(%L, _from => %L, _to => %L)$q$, orgA, m0, m1)), '1930.33/1930.33/0.00/6');
  r := app_tests.chk(r, 'ledger.station.revenue_drilldown_equals_dashboard', app_tests.run_as(uAcc, format($q$select total_credit from public.ledger_totals(%L, _sections => array['revenue'], _from => %L, _to => %L)$q$, orgA, m0, m1)), '1000.00');
  r := app_tests.chk(r, 'ledger.station.lines', app_tests.run_as(uAcc, format($q$select count(*)::text || '/' || count(distinct station_name)::text from public.ledger_lines(%L, _limit => 200)$q$, orgA)), '10/1');
  r := app_tests.chk(r, 'ledger.station.sibling_refused', app_tests.run_as(uAcc, format('select total_debit from public.ledger_totals(%L, _station => %L)', orgA, s12)), 'ERR: You do not have access to this station');
  r := app_tests.chk(r, 'ledger.entity.lines', app_tests.run_as(uFin, format('select count(*)::text from public.ledger_lines(%L, _limit => 200)', orgA)), '23');
  r := app_tests.chk(r, 'ledger.entity.other_entity_refused', app_tests.run_as(uFin, format('select count(*)::text from public.ledger_lines(%L, _entity => %L)', orgA, entA2)), 'ERR: You do not have access to this legal entity');
  r := app_tests.chk(r, 'ledger.owner.revenue_drilldown_equals_dashboard', app_tests.run_as(uA, format($q$select total_credit from public.ledger_totals(%L, _sections => array['revenue'], _from => %L, _to => %L)$q$, orgA, m0, m1)), '7000.50');
  r := app_tests.chk(r, 'ledger.outsider_refused', app_tests.run_as(uOut, format('select total_debit from public.ledger_totals(%L)', orgA)), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'ledger.other_org_refused', app_tests.run_as(uB, format('select count(*)::text from public.ledger_lines(%L)', orgA)), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'ledger.manager_without_ledger_rights_refused', app_tests.run_as(uMgr, format('select count(*)::text from public.ledger_lines(%L)', orgA)), 'ERR: You do not have access to this information');

  -- direct table reads under row-level rules
  r := app_tests.chk(r, 'rls.station_user.lines', app_tests.run_as(uAcc, format('select count(*)::text from public.journal_lines where organization_id = %L', orgA)), '10');
  r := app_tests.chk(r, 'rls.station_user.no_journal_headers', app_tests.run_as(uAcc, 'select count(*)::text from public.journal_entries'), '0');
  r := app_tests.chk(r, 'rls.station_user.stations', app_tests.run_as(uAcc, 'select string_agg(code, $q$,$q$ order by code) from public.stations'), 'S11');
  r := app_tests.chk(r, 'rls.station_user.accounts_of_own_entity_only', app_tests.run_as(uAcc, format('select (count(*) filter (where legal_entity_id = %L) > 0)::text || $q$/$q$ || count(*) filter (where legal_entity_id <> %L)::text from public.chart_of_accounts', entA1, entA1)), 'true/0');
  r := app_tests.chk(r, 'rls.entity_user.lines_and_headers', app_tests.run_as(uFin, 'select (select count(*) from public.journal_lines)::text || $q$/$q$ || (select count(*) from public.journal_entries)::text'), '23/7');
  r := app_tests.chk(r, 'rls.entity_user.stations', app_tests.run_as(uFin, 'select string_agg(code, $q$,$q$ order by code) from public.stations'), 'S11,S12');
  r := app_tests.chk(r, 'rls.entity_user.legal_entities', app_tests.run_as(uFin, 'select count(*)::text from public.legal_entities'), '1');
  r := app_tests.chk(r, 'rls.other_org.sees_nothing_of_org_a', app_tests.run_as(uB, format('select (select count(*) from public.journal_lines where organization_id = %L)::text || $q$/$q$ || (select count(*) from public.stations where organization_id = %L)::text || $q$/$q$ || (select count(*) from public.organizations where id = %L)::text || $q$/$q$ || (select count(*) from public.invitations where organization_id = %L)::text', orgA, orgA, orgA, orgA)), '0/0/0/0');
  r := app_tests.chk(r, 'rls.outsider.sees_nothing', app_tests.run_as(uOut, 'select (select count(*) from public.organizations)::text || $q$/$q$ || (select count(*) from public.stations)::text || $q$/$q$ || (select count(*) from public.journal_lines)::text || $q$/$q$ || (select count(*) from public.organization_members)::text || $q$/$q$ || (select count(*) from public.audit_logs)::text'), '0/0/0/0/0');
  r := app_tests.chk(r, 'rls.anonymous.tables_closed', app_tests.run_anon('select count(*)::text from public.stations'), 'ERR: permission denied for table stations');
  r := app_tests.chk(r, 'rls.private.directory_hidden_from_station_user', app_tests.run_as(uAcc, 'select (select count(*) from public.profiles)::text || $q$/$q$ || (select count(*) from public.organization_members)::text || $q$/$q$ || (select count(*) from public.member_roles)::text'), '1/1/1');
  r := app_tests.chk(r, 'rls.private.directory_visible_to_owner', app_tests.run_as(uA, format('select (select count(*) from public.profiles)::text || $q$/$q$ || (select count(*) from public.organization_members where organization_id = %L)::text', orgA)), '6/6');
  r := app_tests.chk(r, 'rls.write.viewer_rename_ignored', app_tests.run_as(uView, format($q$with x as (update public.organizations set name = 'Hacked' where id = %L returning id) select count(*)::text from x$q$, orgA)), '0');
  r := app_tests.chk(r, 'rls.write.other_org_station_update_ignored', app_tests.run_as(uB, format($q$with x as (update public.stations set name = 'Hacked' where id = %L returning id) select count(*)::text from x$q$, s11)), '0');
  r := app_tests.chk(r, 'rls.write.station_user_cannot_edit_sibling', app_tests.run_as(uMgr, format($q$with x as (update public.stations set name = 'Hacked' where id = %L returning id) select count(*)::text from x$q$, s11)), '0');
  r := app_tests.chk(r, 'rls.write.station_cannot_move_entity', app_tests.run_as(uA, format('with x as (update public.stations set legal_entity_id = %L where id = %L returning id) select count(*)::text from x', entA2, s11)), 'ERR: permission denied for table stations');

  -- ---------- reversal (after the expected-value checks above)
  rev5 := app_tests.run_as(uA, format($q$select public.reverse_journal(%L, 'fixture reversal')::text$q$, j5));
  r := app_tests.chk(r, 'reversal.posted', (rev5 ~ '^[0-9a-f-]{36}$')::text, 'true');
  r := app_tests.chk(r, 'reversal.original_preserved_and_linked', (select (count(*) = 2 and bool_and(l.debit + l.credit = 40.00))::text || '/' || (select (reversed_by_entry_id::text = rev5)::text from public.journal_entries where id = j5::uuid) from public.journal_lines l where l.journal_entry_id = j5::uuid), 'true/true');
  r := app_tests.chk(r, 'reversal.nets_out_in_figures', app_tests.run_as(uA, 'select (' || dA || $q$->'pl'->>'operating_expenses') || '/' || ($q$ || dA || $q$->'meta'->>'journal_count')$q$), '30.33/8');
  r := app_tests.chk(r, 'reversal.twice_refused', app_tests.run_as(uA, format($q$select public.reverse_journal(%L, 'again')::text$q$, j5)), 'ERR: This journal has already been reversed');
  r := app_tests.chk(r, 'reversal.of_reversal_refused', app_tests.run_as(uA, format($q$select public.reverse_journal(%L, 'again')::text$q$, rev5)), 'ERR: A reversal cannot itself be reversed');
  r := app_tests.chk(r, 'reversal.without_reason_refused', app_tests.run_as(uA, format($q$select public.reverse_journal(%L, '  ')::text$q$, j1)), 'ERR: A reason is required to reverse a journal');
  r := app_tests.chk(r, 'reversal.by_viewer_refused', app_tests.run_as(uView, format($q$select public.reverse_journal(%L, 'x')::text$q$, j1)), 'ERR: You are not allowed to reverse this journal');
  r := app_tests.chk(r, 'reversal.other_entity_by_entity_scoped_user_refused', app_tests.run_as(uFin, format($q$select public.reverse_journal(%L, 'x')::text$q$, j6)), 'ERR: You are not allowed to reverse this journal');
  r := app_tests.chk(r, 'reversal.other_org_refused', app_tests.run_as(uB, format($q$select public.reverse_journal(%L, 'x')::text$q$, j1)), 'ERR: You are not allowed to reverse this journal');

  -- ---------- large amounts keep every digit (beyond what a JavaScript number can hold)
  perform app_tests.post(uB, entB1, m0, 'JBIG', jsonb_build_array(app_tests.ln(entB1, '1010', 9007199254740993.07, 0, sb1), app_tests.ln(entB1, '4010', 0, 9007199254740993.07, sb1)));
  r := app_tests.chk(r, 'fin.large_amount_exact', app_tests.run_as(uB, format($q$select public.dashboard_overview(%L, %L, %L)->'pl'->>'revenue'$q$, orgB, m0, m1)), '9007199254750992.07');
  r := app_tests.chk(r, 'fin.other_org_isolated_from_org_a_figures', app_tests.run_as(uB, format($q$select public.dashboard_overview(%L, %L, %L)->'meta'->>'journal_count'$q$, orgB, m0, m1)), '2');

  -- ---------- suspension takes effect immediately
  r := app_tests.chk(r, 'session.director_suspends_viewer', app_tests.exec_as(uDir, format($q$select public.set_member_status(%L, 'suspended')$q$, mView)), 'OK');
  r := app_tests.chk(r, 'session.suspended_member_refused', app_tests.run_as(uView, 'select ' || dA || '::text'), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'session.suspended_member_sees_no_rows', app_tests.run_as(uView, 'select (select count(*) from public.stations)::text || $q$/$q$ || (select count(*) from public.journal_lines)::text'), '0/0');

  -- ---------- currencies are never combined
  update public.legal_entities set currency_code = 'USD' where id = entA2;
  r := app_tests.chk(r, 'currency.mixed_totals_refused', app_tests.run_as(uA, 'select ' || dA || '::text'), 'ERR: Totals cannot be combined across currencies (TZS, USD). Select one legal entity.');
  r := app_tests.chk(r, 'currency.mixed_ledger_totals_refused', app_tests.run_as(uA, format('select total_debit from public.ledger_totals(%L)', orgA)), 'ERR: Totals cannot be combined across currencies (TZS, USD). Select one legal entity.');
  r := app_tests.chk(r, 'currency.single_entity_allowed', app_tests.run_as(uA, format($q$select (d->'scope'->>'currency') || '/' || (d->'pl'->>'revenue') from (select public.dashboard_overview(%L, %L, %L, _entity => %L) d) q$q$, orgA, m0, m1, entA1)), 'TZS/3000.50');
  r := app_tests.chk(r, 'currency.journal_takes_entity_currency', (select string_agg(distinct currency_code, ',') from public.journal_entries where legal_entity_id = entA1), 'TZS');

  -- ---------- comparison periods (pure function)
  r := app_tests.chk(r, 'dates.full_month', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2026-11-01', '2026-11-30')), '2026-10-01..2026-10-31 previous_calendar_month');
  r := app_tests.chk(r, 'dates.full_month_after_leap_february', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2024-03-01', '2024-03-31')), '2024-02-01..2024-02-29 previous_calendar_month');
  r := app_tests.chk(r, 'dates.full_month_after_short_february', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2025-03-01', '2025-03-31')), '2025-02-01..2025-02-28 previous_calendar_month');
  r := app_tests.chk(r, 'dates.full_february_leap_year', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2024-02-01', '2024-02-29')), '2024-01-01..2024-01-31 previous_calendar_month');
  r := app_tests.chk(r, 'dates.month_to_date', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2026-12-01', '2026-12-17')), '2026-11-01..2026-11-17 previous_month_to_date');
  r := app_tests.chk(r, 'dates.month_to_date_clamped_to_short_month', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2025-03-01', '2025-03-30')), '2025-02-01..2025-02-28 previous_month_to_date');
  r := app_tests.chk(r, 'dates.month_to_date_clamped_leap', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2024-03-01', '2024-03-30')), '2024-02-01..2024-02-29 previous_month_to_date');
  r := app_tests.chk(r, 'dates.month_to_date_31_vs_30_day_month', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2026-12-01', '2026-12-30')), '2026-11-01..2026-11-30 previous_month_to_date');
  r := app_tests.chk(r, 'dates.full_month_year_boundary', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2027-01-01', '2027-01-31')), '2026-12-01..2026-12-31 previous_calendar_month');
  r := app_tests.chk(r, 'dates.month_to_date_year_boundary', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2027-01-01', '2027-01-10')), '2026-12-01..2026-12-10 previous_month_to_date');
  r := app_tests.chk(r, 'dates.first_day_only', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2026-05-01', '2026-05-01')), '2026-04-01..2026-04-01 previous_month_to_date');
  r := app_tests.chk(r, 'dates.custom_range', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2026-03-05', '2026-03-20')), '2026-02-17..2026-03-04 previous_equal_length');
  r := app_tests.chk(r, 'dates.custom_range_year_boundary', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2027-01-03', '2027-01-09')), '2026-12-27..2027-01-02 previous_equal_length');
  r := app_tests.chk(r, 'dates.custom_range_over_leap_day', (select prev_from || '..' || prev_to || ' ' || basis from public.comparison_period('2024-03-02', '2024-03-04')), '2024-02-28..2024-03-01 previous_equal_length');
  r := app_tests.chk(r, 'dates.business_date_dar_es_salaam_after_midnight', ((timestamptz '2026-12-31 21:30:00+00' at time zone 'Africa/Dar_es_Salaam')::date)::text, '2027-01-01');
  r := app_tests.chk(r, 'dates.business_date_dar_es_salaam_before_midnight', ((timestamptz '2026-12-31 20:59:00+00' at time zone 'Africa/Dar_es_Salaam')::date)::text, '2026-12-31');

  -- ---------- platform administrator provisioning (trusted server-side function; no sign-in accounts involved)
  perform public.sync_profile(uAdm, 'AG@GoFuel.Africa', true, 'Fixture Admin');
  perform public.sync_profile(uAdmUnv, 'ag@gofuel.africa', false, 'Unconfirmed admin email');
  perform public.sync_profile(uLook1, 'ag@gofuel.africa.evil.test', true, 'Lookalike 1');
  perform public.sync_profile(uLook2, 'xag@gofuel.africa', true, 'Lookalike 2');
  perform public.sync_profile(uLook3, 'ag+1@gofuel.africa', true, 'Lookalike 3');
  r := app_tests.chk(r, 'admin.exact_confirmed_email_granted', app_tests.run_as(uAdm, 'select public.is_platform_admin()::text'), 'true');
  r := app_tests.chk(r, 'admin.unconfirmed_email_refused', app_tests.run_as(uAdmUnv, 'select public.is_platform_admin()::text'), 'false');
  r := app_tests.chk(r, 'admin.lookalike_suffix_refused', app_tests.run_as(uLook1, 'select public.is_platform_admin()::text'), 'false');
  r := app_tests.chk(r, 'admin.lookalike_prefix_refused', app_tests.run_as(uLook2, 'select public.is_platform_admin()::text'), 'false');
  r := app_tests.chk(r, 'admin.lookalike_plus_tag_refused', app_tests.run_as(uLook3, 'select public.is_platform_admin()::text'), 'false');
  r := app_tests.chk(r, 'admin.ordinary_owner_refused', app_tests.run_as(uA, 'select public.is_platform_admin()::text'), 'false');
  r := app_tests.chk(r, 'admin.ordinary_user_list_refused', app_tests.run_as(uA, 'select count(*)::text from public.platform_organizations()'), 'ERR: Not allowed');
  r := app_tests.chk(r, 'admin.ordinary_user_plan_price_change_ignored', app_tests.run_as(uA, $q$with x as (update public.subscription_plans set price_per_station_monthly = 1 where key = 'core' returning id) select count(*)::text from x$q$), '0');
  r := app_tests.chk(r, 'admin.ordinary_user_feature_switch_ignored', app_tests.run_as(uA, $q$with x as (update public.feature_flags set enabled = false where key = 'demo_access' returning key) select count(*)::text from x$q$), '0');
  r := app_tests.chk(r, 'admin.self_grant_refused', app_tests.exec_as(uA, format('insert into public.platform_admins (user_id) values (%L)', uA)), 'ERR: permission denied for table platform_admins');
  r := app_tests.chk(r, 'admin.approved_list_not_readable', app_tests.run_as(uA, 'select count(*)::text from public.platform_admin_grants'), 'ERR: permission denied for table platform_admin_grants');
  r := app_tests.chk(r, 'admin.approved_list_not_writable', app_tests.exec_as(uA, $q$insert into public.platform_admin_grants (email) values ('owner.a@fixture.test')$q$), 'ERR: permission denied for table platform_admin_grants');
  r := app_tests.chk(r, 'admin.provisioning_function_not_callable_by_users', app_tests.exec_as(uA, format($q$select public.sync_profile(%L, 'ag@gofuel.africa', true, 'x')$q$, uA)), 'ERR: permission denied for function sync_profile');
  r := app_tests.chk(r, 'admin.authorized_list', app_tests.run_as(uAdm, 'select (count(*) >= 3)::text from public.platform_organizations()'), 'true');
  r := app_tests.chk(r, 'admin.authorized_plan_change', app_tests.run_as(uAdm, $q$with x as (update public.subscription_plans set price_per_station_monthly = price_per_station_monthly where key = 'core' returning id) select count(*)::text from x$q$), '1');
  r := app_tests.chk(r, 'admin.no_customer_business_records', app_tests.run_as(uAdm, 'select (select count(*) from public.stations)::text || $q$/$q$ || (select count(*) from public.journal_lines)::text || $q$/$q$ || (select count(*) from public.profiles)::text'), '0/0/1');
  r := app_tests.chk(r, 'admin.no_customer_dashboard', app_tests.run_as(uAdm, 'select ' || dA || '::text'), 'ERR: You do not have access to this organization');
  update public.profiles set is_suspended = true where id = uAdm;
  r := app_tests.chk(r, 'admin.suspended_account_refused', app_tests.run_as(uAdm, 'select public.is_platform_admin()::text'), 'false');
  update public.profiles set is_suspended = false where id = uAdm;
  perform public.sync_profile(uAdm, 'someone.else@fixture.test', true, 'Fixture Admin');
  r := app_tests.chk(r, 'admin.revoked_when_email_changes', app_tests.run_as(uAdm, 'select public.is_platform_admin()::text') || '/' || (select count(*)::text from public.platform_admins where user_id = uAdm), 'false/0');

  -- ---------- catalogue checks
  r := app_tests.chk(r, 'catalog.rls_enabled_on_every_table', (select count(*)::text from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and not c.relrowsecurity), '0');
  r := app_tests.chk(r, 'catalog.definer_functions_pin_search_path', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')), '0');
  r := app_tests.chk(r, 'catalog.all_functions_pin_search_path', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')), '0');
  r := app_tests.chk(r, 'catalog.anonymous_can_call_only_invitation_lookup', (select coalesce(string_agg(p.proname, ',' order by p.proname), '') from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')), 'get_invitation');
  r := app_tests.chk(r, 'catalog.internal_functions_not_callable_by_users', (select coalesce(string_agg(p.proname, ',' order by p.proname), '') from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('authenticated', p.oid, 'execute') and p.proname in ('post_journal','sync_profile','finance_scope','finance_lines','scope_currency','assert_scope','seed_demo_organization','seed_default_chart','seed_chart_additions','ensure_periods','handle_auth_user','audit_row','ledger_guard','demo_litres')), '');
  r := app_tests.chk(r, 'catalog.test_schema_closed_to_app_roles', (has_schema_privilege('authenticated', 'app_tests', 'usage') or has_schema_privilege('anon', 'app_tests', 'usage'))::text, 'false');
  r := app_tests.chk(r, 'catalog.anonymous_has_no_table_access', (select count(*)::text from information_schema.role_table_grants where grantee = 'anon' and table_schema = 'public'), '0');

  -- ---------- demo baseline (read only, through a temporary viewer membership that is rolled back)
  perform app_tests.run_as(uOut, 'select public.join_demo()::text');
  r := app_tests.chk(r, 'demo.journals', (select count(*)::text from public.journal_entries where organization_id = demo), '4223');
  r := app_tests.chk(r, 'demo.stations', (select count(*)::text from public.stations where organization_id = demo), '5');
  r := app_tests.chk(r, 'demo.november_revenue_independent_sum', (select sum(l.credit - l.debit)::text from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id where l.organization_id = demo and a.account_type = 'revenue' and l.entry_date between '2026-11-01' and '2026-11-30'), '2438382710.00');
  r := app_tests.chk(r, 'demo.november_revenue_dashboard', app_tests.run_as(uOut, format($q$select public.dashboard_overview(%L, '2026-11-01', '2026-11-30')->'pl'->>'revenue'$q$, demo)), '2438382710.00');
  r := app_tests.chk(r, 'demo.november_revenue_ledger_drilldown', app_tests.run_as(uOut, format($q$select total_credit || '/' || net_debit from public.ledger_totals(%L, _sections => array['revenue'], _from => '2026-11-01', _to => '2026-11-30')$q$, demo)), '2438382710.00/-2438382710.00');
  r := app_tests.chk(r, 'demo.november_profit_before_tax', app_tests.run_as(uOut, format($q$select (d->'pl'->>'profit_before_tax') || '/' || (d->'pl'->>'income_tax_recorded') || '/' || (d->'meta'->>'journal_count') || '/' || (d->'meta'->>'status') || '/' || (d->'comparison'->>'from') || '..' || (d->'comparison'->>'to') from (select public.dashboard_overview(%L, '2026-11-01', '2026-11-30') d) q$q$, demo)), '73228916.00/false/654/finalized/2026-10-01..2026-10-31');
  r := app_tests.chk(r, 'ledger.page_size_capped_at_200', app_tests.run_as(uOut, format('select count(*)::text from public.ledger_lines(%L, _limit => 100000)', demo)), '200');
  r := app_tests.chk(r, 'demo.viewer_cannot_post', app_tests.post(uOut, 'd0000000-0000-4000-8000-000000000002', date '2026-12-10', 'DX', jsonb_build_array(app_tests.ln('d0000000-0000-4000-8000-000000000002', '1010', 5, 0), app_tests.ln('d0000000-0000-4000-8000-000000000002', '4010', 0, 5))), 'ERR: You are not allowed to post journals for this legal entity');

  select count(*) filter (where (e->>'ok')::boolean), count(*) filter (where not (e->>'ok')::boolean) into pass, fail from jsonb_array_elements(r) e;
  raise exception 'TEST_RESULTS %', jsonb_build_object(
    'passed', pass, 'failed', fail,
    'failures', coalesce((select jsonb_agg(e) from jsonb_array_elements(r) e where not (e->>'ok')::boolean), '[]'::jsonb),
    'passed_ids', coalesce((select jsonb_agg(e->>'id') from jsonb_array_elements(r) e where (e->>'ok')::boolean), '[]'::jsonb))::text;
end $fn$;

revoke execute on all functions in schema app_tests from public, anon, authenticated;
