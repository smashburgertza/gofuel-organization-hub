-- Super Admin test harness. Run (database owner):  select app_tests.platform_admin();
-- Builds its own Super Admin, customer owner and outsider, runs every check as the real `authenticated` role with that
-- person's identity, then ALWAYS raises 'TEST_RESULTS {json}', so everything is rolled back.
-- A check passes only on the exact expected value or refusal message.

create or replace function app_tests.platform_admin() returns void language plpgsql as $fn$
declare
  r jsonb := '[]'::jsonb;
  uAdm uuid := 'f5000000-0000-4000-8000-000000000001';  -- Super Admin
  uCust uuid := 'f5000000-0000-4000-8000-000000000002'; -- invited owner of the new organization
  uOut uuid := 'f5000000-0000-4000-8000-000000000003';  -- signed-in person with no role anywhere
  demo uuid := 'd0000000-0000-4000-8000-000000000001';
  org uuid; ent uuid; s1 uuid; inv uuid; tk uuid; c1 uuid; c2 uuid; tok text; x text; m0 text; m1 text; pass int; fail int; today date; fn text;
  na text := 'ERR: Not allowed';
  t0 jsonb; t1 jsonb;
begin
  select (now() at time zone 'Africa/Dar_es_Salaam')::date into today;
  set constraints public.profiles_id_fkey deferred;
  perform set_config('app.audit_source', 'test_fixture', true);
  insert into public.platform_admin_grants (email) values ('admin@pf.test');
  perform public.sync_profile(uAdm, 'admin@pf.test', true, 'PF Admin');
  insert into public.profiles (id, email, full_name, email_verified) values (uCust, 'owner@pf.test', 'PF Owner', true), (uOut, 'new.admin@pf.test', 'PF Outsider', true);

  -- ================= who may call =================
  r := app_tests.chk(r, 'access.fixture_admin_is_recognised', app_tests.run_as(uAdm, 'select public.is_platform_admin()::text'), 'true');
  foreach fn in array array['platform_overview()', 'platform_org_list()', 'platform_invoices_list()', 'platform_usage()', 'platform_tickets()',
                            'platform_price_caps_list()', 'platform_health()', 'platform_admin_list()', 'platform_trends()', $q$platform_users('pf')$q$] loop
    r := app_tests.chk(r, 'access.outsider_refused.' || split_part(fn, '(', 1), app_tests.run_as(uOut, 'select public.' || fn || '::text'), na);
  end loop;
  r := app_tests.chk(r, 'access.outsider_cannot_create_organization', app_tests.run_as(uOut, $q$select public.platform_create_organization('PF X', null, 'core', 0, null, 'a@pf.test')::text$q$), na);
  r := app_tests.chk(r, 'access.outsider_cannot_join_the_team', app_tests.exec_as(uOut, $q$select public.platform_grant_admin('new.admin@pf.test')$q$), na);
  r := app_tests.chk(r, 'access.anonymous_cannot_call', app_tests.run_anon('select public.platform_overview()::text'), 'ERR: permission denied for function platform_overview');
  r := app_tests.chk(r, 'access.internal_helper_not_callable', app_tests.run_as(uAdm, format($q$select public.platform_new_invitation(%L, 'a@pf.test')$q$, demo)), 'ERR: permission denied for function platform_new_invitation');

  -- ================= new customer organization =================
  t0 := app_tests.run_as(uAdm, 'select public.platform_trends()::text')::jsonb;
  r := app_tests.chk(r, 'org.owner_email_must_be_valid', app_tests.run_as(uAdm, $q$select public.platform_create_organization('PF Fixture Client', 'PF Client Ltd', 'pro', 30, 2, 'not-an-email')::text$q$), 'ERR: Enter a valid email address for the owner');
  r := app_tests.chk(r, 'org.plan_must_exist', app_tests.run_as(uAdm, $q$select public.platform_create_organization('PF Fixture Client', 'PF Client Ltd', 'nope', 30, 2, 'owner@pf.test')::text$q$), 'ERR: Unknown plan');
  r := app_tests.chk(r, 'org.trial_length_checked', app_tests.run_as(uAdm, $q$select public.platform_create_organization('PF Fixture Client', 'PF Client Ltd', 'pro', 400, 2, 'owner@pf.test')::text$q$), 'ERR: The trial can last from 0 to 365 days');
  x := app_tests.run_as(uAdm, $q$select public.platform_create_organization('PF Fixture Client', 'PF Client Ltd', 'pro', 30, 2, 'Owner@PF.test')::text$q$);
  if x like 'ERR:%' then raise exception 'FIXTURE STEP FAILED: %', x; end if;
  org := (x::jsonb->>'organization_id')::uuid; tok := x::jsonb->>'invite_token';
  select id into ent from public.legal_entities where organization_id = org;
  r := app_tests.chk(r, 'org.created_on_trial_with_plan_and_limit', (select p.key || '/' || s.status || '/' || o.station_limit::text || '/' || (s.trial_ends_at > now() + interval '29 days')::text
        from public.organizations o join public.subscriptions s on s.organization_id = o.id join public.subscription_plans p on p.id = s.plan_id where o.id = org), 'pro/trial/2/true');
  r := app_tests.chk(r, 'org.legal_entity_chart_and_products_seeded', (select (count(*) > 20)::text from public.chart_of_accounts where legal_entity_id = ent) || '/' || (select count(*)::text from public.fuel_products where organization_id = org), 'true/3');
  r := app_tests.chk(r, 'org.super_admin_is_not_a_member', (select count(*)::text from public.organization_members where organization_id = org), '0');
  r := app_tests.chk(r, 'org.duplicate_name_refused', app_tests.run_as(uAdm, $q$select public.platform_create_organization('pf fixture client', null, 'pro', 0, null, 'other@pf.test')::text$q$), 'ERR: An organization with this name already exists');
  r := app_tests.chk(r, 'org.invitation_token_is_long', length(tok)::text, '64');
  r := app_tests.chk(r, 'org.owner_accepts_the_invitation', (app_tests.run_as(uCust, format('select public.accept_invitation(%L)::text', tok)) not like 'ERR:%')::text, 'true');
  r := app_tests.chk(r, 'org.invited_person_is_the_owner', (select string_agg(r2.key, ',') from public.member_roles mr join public.roles r2 on r2.id = mr.role_id join public.organization_members m on m.id = mr.member_id where m.organization_id = org and m.user_id = uCust), 'organization_owner');
  r := app_tests.chk(r, 'org.invitation_cannot_be_used_twice', app_tests.run_as(uCust, format('select public.accept_invitation(%L)::text', tok)), 'ERR: This invitation has already been used');
  r := app_tests.chk(r, 'org.owner_cannot_be_invited_again', app_tests.run_as(uAdm, format($q$select public.platform_invite_owner(%L, 'owner@pf.test')$q$, org)), 'ERR: This person is already a member');
  x := app_tests.run_as(uAdm, format($q$select length(public.platform_invite_owner(%L, 'second@pf.test'))::text$q$, org));
  r := app_tests.chk(r, 'org.second_owner_invited', x, '64');
  r := app_tests.chk(r, 'org.detail_lists_owner_and_pending_invitation', app_tests.run_as(uAdm, format($q$select (q->'people'->0->>'email') || '/' || (q->'people'->0->>'roles') || '/' || (q->'invitations'->0->>'email') || '/' || jsonb_array_length(q->'entities')::text from public.platform_org_detail(%L) q$q$, org)),
        'owner@pf.test/Organization Owner/second@pf.test/1');
  r := app_tests.chk(r, 'org.invitation_revoked', app_tests.exec_as(uAdm, format('select public.platform_revoke_invitation(%L)', (select id from public.invitations where organization_id = org and email = 'second@pf.test'))), 'OK');
  r := app_tests.chk(r, 'org.revoked_invitation_cannot_be_revoked_again', app_tests.exec_as(uAdm, format('select public.platform_revoke_invitation(%L)', (select id from public.invitations where organization_id = org and email = 'second@pf.test'))), 'ERR: This invitation is no longer pending');

  -- ================= stations and the station limit =================
  r := app_tests.chk(r, 'station.name_required', app_tests.run_as(uAdm, format($q$select public.platform_add_station(%L, null, 'A1', ' ', null)::text$q$, org)), 'ERR: Enter a station name between 2 and 120 characters');
  s1 := app_tests.must(app_tests.run_as(uAdm, format($q$select public.platform_add_station(%L, null, 'a1', 'Fixture A1', 'Dar es Salaam')::text$q$, org)));
  r := app_tests.chk(r, 'station.created_in_the_only_legal_entity_code_upper_case', (select code || '/' || (legal_entity_id = ent)::text || '/' || region from public.stations where id = s1), 'A1/true/Dar es Salaam');
  r := app_tests.chk(r, 'station.duplicate_code_refused', app_tests.run_as(uAdm, format($q$select public.platform_add_station(%L, null, 'A1', 'Again', null)::text$q$, org)), 'ERR: A station with this code already exists');
  r := app_tests.chk(r, 'station.demo_organization_refused', app_tests.run_as(uAdm, format($q$select public.platform_add_station(%L, null, 'ZZ9', 'Not here', null)::text$q$, demo)), 'ERR: The demonstration organization cannot be changed here');
  r := app_tests.chk(r, 'station.owner_adds_the_second_one', app_tests.exec_as(uCust, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'B2', 'Fixture B2')$q$, org, ent)), 'OK');
  r := app_tests.chk(r, 'station.limit_refuses_the_third_for_the_owner', app_tests.exec_as(uCust, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'C3', 'Fixture C3')$q$, org, ent)), 'ERR: This organization has reached its limit of 2 stations');
  r := app_tests.chk(r, 'station.limit_refuses_the_third_for_the_super_admin', app_tests.run_as(uAdm, format($q$select public.platform_add_station(%L, null, 'C3', 'Fixture C3', null)::text$q$, org)), 'ERR: This organization has reached its limit of 2 stations');
  r := app_tests.chk(r, 'privacy.super_admin_reads_no_customer_accounts', app_tests.run_as(uAdm, format('select count(*)::text from public.chart_of_accounts where legal_entity_id = %L', ent)), '0');
  r := app_tests.chk(r, 'privacy.super_admin_reads_no_customer_journals', app_tests.run_as(uAdm, 'select count(*)::text from public.journal_entries'), '0');

  -- ================= suspension is read-only =================
  r := app_tests.chk(r, 'suspend.reason_required', app_tests.exec_as(uAdm, format($q$select public.platform_set_org_status(%L, 'suspended', ' ')$q$, org)), 'ERR: Give the reason for suspending this organization');
  r := app_tests.chk(r, 'suspend.demo_organization_refused', app_tests.exec_as(uAdm, format($q$select public.platform_set_org_status(%L, 'suspended', 'Fixture check')$q$, demo)), 'ERR: The demonstration organization cannot be changed here');
  r := app_tests.chk(r, 'suspend.owner_cannot_suspend', app_tests.exec_as(uCust, format($q$select public.platform_set_org_status(%L, 'suspended', 'Fixture check')$q$, org)), na);
  r := app_tests.chk(r, 'suspend.done', app_tests.exec_as(uAdm, format($q$select public.platform_set_org_status(%L, 'suspended', 'Invoice unpaid')$q$, org)), 'OK');
  r := app_tests.chk(r, 'suspend.recorded_with_reason', (select status || '/' || suspended_reason || '/' || (suspended_at is not null)::text from public.organizations where id = org), 'suspended/Invoice unpaid/true');
  r := app_tests.chk(r, 'suspend.owner_still_reads_stations', app_tests.run_as(uCust, format('select count(*)::text from public.stations where organization_id = %L', org)), '2');
  r := app_tests.chk(r, 'suspend.owner_cannot_invite', app_tests.run_as(uCust, format($q$select length(public.create_invitation(%L, 'x@pf.test', (select id from public.roles where key = 'viewer' and organization_id is null)))::text$q$, org)), 'ERR: You are not allowed to invite people');
  r := app_tests.chk(r, 'suspend.owner_cannot_rename_a_station', app_tests.run_as(uCust, format($q$with u as (update public.stations set name = 'Changed' where id = %L returning id) select count(*)::text from u$q$, s1)), '0');
  r := app_tests.chk(r, 'suspend.owner_keeps_view_permission', app_tests.run_as(uCust, format($q$select public.has_permission(%L, 'stations.view')::text || '/' || public.has_permission(%L, 'users.manage')::text$q$, org, org)), 'true/false');
  r := app_tests.chk(r, 'suspend.reactivated', app_tests.exec_as(uAdm, format($q$select public.platform_set_org_status(%L, 'active', null)$q$, org)), 'OK');
  r := app_tests.chk(r, 'suspend.owner_can_invite_again', app_tests.run_as(uCust, format($q$select length(public.create_invitation(%L, 'x@pf.test', (select id from public.roles where key = 'viewer' and organization_id is null)))::text$q$, org)), '64');
  r := app_tests.chk(r, 'suspend.reason_cleared', (select status || '/' || coalesce(suspended_reason, 'none') from public.organizations where id = org), 'active/none');

  -- ================= subscription and recurring revenue =================
  m0 := app_tests.run_as(uAdm, $q$select public.platform_overview()->>'mrr'$q$);
  r := app_tests.chk(r, 'subscription.limit_below_stations_refused', app_tests.exec_as(uAdm, format($q$select public.platform_set_subscription(%L, 'core', 'active', null, null, 1)$q$, org)), 'ERR: This organization already has 2 stations');
  r := app_tests.chk(r, 'subscription.trial_needs_an_end_date', app_tests.exec_as(uAdm, format($q$select public.platform_set_subscription(%L, 'core', 'trial', null, null, 5)$q$, org)), 'ERR: Enter the date the trial ends');
  r := app_tests.chk(r, 'subscription.owner_cannot_change_it', app_tests.exec_as(uCust, format($q$select public.platform_set_subscription(%L, 'core', 'active', null, null, 5)$q$, org)), na);
  r := app_tests.chk(r, 'subscription.changed', app_tests.exec_as(uAdm, format($q$select public.platform_set_subscription(%L, 'core', 'active', null, %L, 5)$q$, org, today + 30)), 'OK');
  r := app_tests.chk(r, 'subscription.plan_status_and_limit_saved', (select p.key || '/' || s.status || '/' || o.station_limit::text || '/' || coalesce(s.trial_ends_at::text, 'none')
        from public.organizations o join public.subscriptions s on s.organization_id = o.id join public.subscription_plans p on p.id = s.plan_id where o.id = org), 'core/active/5/none');
  m1 := app_tests.run_as(uAdm, $q$select public.platform_overview()->>'mrr'$q$);
  r := app_tests.chk(r, 'revenue.monthly_figure_rises_by_two_stations_at_the_plan_price', (m1::numeric - m0::numeric)::text, (select round(2 * price_per_station_monthly, 2)::text from public.subscription_plans where key = 'core'));
  r := app_tests.chk(r, 'revenue.list_shows_plan_price_and_owner', app_tests.run_as(uAdm, format($q$select (e->>'plan_key') || '/' || (e->>'active_stations') || '/' || (e->>'owners') || '/' || (e->>'outstanding') from jsonb_array_elements(public.platform_org_list()) e where e->>'id' = %L$q$, org)), 'core/2/owner@pf.test/0.00');

  -- ================= invoices and payments =================
  r := app_tests.chk(r, 'invoice.stations_required', app_tests.run_as(uAdm, format($q$select public.platform_issue_invoice(%L, '2090-01-01', '2090-01-31', 0, 50000, '2090-01-15')::text$q$, org)), 'ERR: Enter the number of stations billed');
  r := app_tests.chk(r, 'invoice.owner_cannot_issue', app_tests.run_as(uCust, format($q$select public.platform_issue_invoice(%L, '2090-01-01', '2090-01-31', 2, 50000, '2090-01-15')::text$q$, org)), na);
  inv := app_tests.must(app_tests.run_as(uAdm, format($q$select public.platform_issue_invoice(%L, '2090-01-01', '2090-01-31', 2, 50000, '2090-01-15', 'January')::text$q$, org)));
  r := app_tests.chk(r, 'invoice.amount_is_stations_times_price', (select amount::text || '/' || status || '/' || plan_name || '/' || (invoice_no like 'GF-%')::text from public.platform_invoices where id = inv), '100000.00/issued/GoFuel Core/true');
  r := app_tests.chk(r, 'invoice.overlapping_period_refused', app_tests.run_as(uAdm, format($q$select public.platform_issue_invoice(%L, '2090-01-20', '2090-02-19', 2, 50000, '2090-02-01')::text$q$, org)), 'ERR: An invoice already covers part of this period');
  r := app_tests.chk(r, 'payment.more_than_owed_refused', app_tests.run_as(uAdm, format($q$select public.platform_record_payment(%L, 100000.01, %L, 'bank_transfer', 'TT-1')::text$q$, inv, today)), 'ERR: This is more than the amount still owed (100000.00)');
  r := app_tests.chk(r, 'payment.future_date_refused', app_tests.run_as(uAdm, format($q$select public.platform_record_payment(%L, 40000, %L, 'bank_transfer', 'TT-1')::text$q$, inv, today + 1)), 'ERR: The payment date cannot be in the future');
  r := app_tests.chk(r, 'payment.reference_required', app_tests.run_as(uAdm, format($q$select public.platform_record_payment(%L, 40000, %L, 'bank_transfer', ' ')::text$q$, inv, today)), 'ERR: Enter the payment reference');
  perform app_tests.must(app_tests.run_as(uAdm, format($q$select public.platform_record_payment(%L, 40000, %L, 'bank_transfer', 'TT-1')::text$q$, inv, today)));
  r := app_tests.chk(r, 'payment.part_payment_leaves_the_rest_owed', app_tests.run_as(uAdm, format($q$select (e->>'paid') || '/' || (e->>'outstanding') || '/' || (e->>'status') || '/' || jsonb_array_length(e->'payments')::text from jsonb_array_elements(public.platform_invoices_list()) e where e->>'id' = %L$q$, inv)), '40000.00/60000.00/issued/1');
  r := app_tests.chk(r, 'payment.same_reference_refused', app_tests.run_as(uAdm, format($q$select public.platform_record_payment(%L, 10000, %L, 'bank_transfer', 'tt-1')::text$q$, inv, today)), 'ERR: A payment with this reference is already recorded on this invoice');
  r := app_tests.chk(r, 'invoice.cannot_be_cancelled_with_payments', app_tests.exec_as(uAdm, format($q$select public.platform_void_invoice(%L, 'Wrong period')$q$, inv)), 'ERR: This invoice has payments recorded and cannot be cancelled');
  r := app_tests.chk(r, 'revenue.amount_owed_shown_on_the_overview', ((app_tests.run_as(uAdm, $q$select public.platform_overview()->>'outstanding'$q$))::numeric >= 60000)::text, 'true');
  perform app_tests.must(app_tests.run_as(uAdm, format($q$select public.platform_record_payment(%L, 60000, %L, 'mobile_money', 'MP-2')::text$q$, inv, today)));
  r := app_tests.chk(r, 'payment.full_payment_marks_the_invoice_paid', (select status from public.platform_invoices where id = inv), 'paid');
  r := app_tests.chk(r, 'payment.paid_invoice_takes_no_more', app_tests.run_as(uAdm, format($q$select public.platform_record_payment(%L, 1, %L, 'cash', 'C-3')::text$q$, inv, today)), 'ERR: This invoice is already paid in full');
  x := app_tests.run_as(uAdm, format($q$select public.platform_issue_invoice(%L, '2090-02-01', '2090-02-28', 2, 50000, '2090-02-15')::text$q$, org));
  r := app_tests.chk(r, 'invoice.unpaid_one_cancelled_with_a_reason', app_tests.exec_as(uAdm, format($q$select public.platform_void_invoice(%L, 'Raised twice')$q$, x)), 'OK');
  r := app_tests.chk(r, 'invoice.cancelled_period_can_be_invoiced_again', (app_tests.run_as(uAdm, format($q$select public.platform_issue_invoice(%L, '2090-02-01', '2090-02-28', 2, 50000, '2090-02-15')::text$q$, org)) not like 'ERR:%')::text, 'true');
  r := app_tests.chk(r, 'privacy.customer_sees_no_audit_trail_of_gofuel_invoices', app_tests.run_as(uCust, $q$select count(*)::text from public.audit_logs where table_name in ('platform_invoices', 'platform_payments')$q$), '0');
  r := app_tests.chk(r, 'audit.super_admin_sees_invoice_and_payment_entries', app_tests.run_as(uAdm, format($q$select (count(*) filter (where table_name = 'platform_invoices') >= 3)::text || '/' || (count(*) filter (where table_name = 'platform_payments'))::text from public.audit_logs where organization_id = %L and source = 'platform'$q$, org)), 'true/2');
  r := app_tests.chk(r, 'privacy.customer_cannot_read_invoice_table', app_tests.run_as(uCust, 'select count(*)::text from public.platform_invoices'), 'ERR: permission denied for table platform_invoices');

  -- ================= support =================
  r := app_tests.chk(r, 'support.outsider_cannot_raise_for_an_organization', app_tests.run_as(uOut, format($q$select public.raise_support_ticket(%L, 'Cannot sign in', 'Help')$q$, org)), 'ERR: You are not a member of this organization');
  r := app_tests.chk(r, 'support.subject_required', app_tests.run_as(uCust, format($q$select public.raise_support_ticket(%L, 'a', 'Help')$q$, org)), 'ERR: Enter a subject of 3 to 160 characters');
  x := app_tests.run_as(uCust, format($q$select public.raise_support_ticket(%L, 'Pump 2 readings', 'The closing reading will not save.')$q$, org));
  r := app_tests.chk(r, 'support.customer_request_gets_a_number', x, 'ST-%');
  select id into tk from public.support_tickets where ticket_no = x;
  r := app_tests.chk(r, 'support.super_admin_sees_it_with_the_contact', app_tests.run_as(uAdm, format($q$select (e->>'organization') || '/' || (e->>'contact_email') || '/' || (e->>'status') || '/' || (e->>'source') from jsonb_array_elements(public.platform_tickets()) e where e->>'id' = %L$q$, tk)), 'PF Fixture Client/owner@pf.test/open/customer');
  perform app_tests.must(app_tests.run_as(uAdm, format($q$select public.platform_add_ticket_note(%L, 'Internal: check nozzle mapping', false)::text$q$, tk)));
  perform app_tests.must(app_tests.run_as(uAdm, format($q$select public.platform_add_ticket_note(%L, 'Please try again now.', true)::text$q$, tk)));
  r := app_tests.chk(r, 'support.owner_cannot_add_notes', app_tests.run_as(uCust, format($q$select public.platform_add_ticket_note(%L, 'x', true)::text$q$, tk)), na);
  r := app_tests.chk(r, 'support.status_updated_and_assigned', app_tests.exec_as(uAdm, format($q$select public.platform_update_ticket(%L, 'resolved', 'high', true)$q$, tk)), 'OK');
  r := app_tests.chk(r, 'support.resolved_time_and_assignee_recorded', (select status || '/' || priority || '/' || (resolved_at is not null)::text || '/' || (assigned_to = uAdm)::text from public.support_tickets where id = tk), 'resolved/high/true/true');
  r := app_tests.chk(r, 'support.customer_sees_status_and_only_the_reply_meant_for_them', app_tests.run_as(uCust, format($q$select (q->0->>'status') || '/' || jsonb_array_length(q->0->'replies')::text || '/' || (q->0->'replies'->0->>'body') from public.my_support_tickets(%L) q$q$, org)), 'resolved/1/Please try again now.');
  r := app_tests.chk(r, 'support.outsider_sees_no_requests', app_tests.run_as(uOut, format('select jsonb_array_length(public.my_support_tickets(%L))::text', org)), '0');
  tk := app_tests.must(app_tests.run_as(uAdm, $q$select public.platform_create_ticket(null, 'Caller', 'caller@pf.test', 'Asked for a demo', 'Phone call', 'low')::text$q$));
  r := app_tests.chk(r, 'support.request_logged_by_the_team', (select source || '/' || priority || '/' || (assigned_to = uAdm)::text from public.support_tickets where id = tk), 'platform/low/true');
  r := app_tests.chk(r, 'support.demo_organization_cannot_send_requests', app_tests.run_as(uCust, format($q$select public.raise_support_ticket(%L, 'Hello there', 'Help')$q$, demo)), 'ERR: You are not a member of this organization');

  -- ================= people =================
  r := app_tests.chk(r, 'people.search_needs_two_characters', app_tests.run_as(uAdm, $q$select public.platform_users('p')::text$q$), 'ERR: Type at least 2 characters to search');
  r := app_tests.chk(r, 'people.search_finds_the_owner_with_membership', app_tests.run_as(uAdm, $q$select (e->>'full_name') || '/' || (e->'memberships'->0->>'organization') || '/' || (e->'memberships'->0->>'roles') from jsonb_array_elements(public.platform_users('OWNER@pf')) e$q$), 'PF Owner/PF Fixture Client/Organization Owner');
  r := app_tests.chk(r, 'people.percent_sign_is_not_a_wildcard', app_tests.run_as(uAdm, $q$select jsonb_array_length(public.platform_users('%%'))::text$q$), '0');
  r := app_tests.chk(r, 'people.cannot_suspend_yourself', app_tests.exec_as(uAdm, format($q$select public.platform_set_user_suspended(%L, true, 'Fixture check')$q$, uAdm)), 'ERR: You cannot suspend your own account');
  r := app_tests.chk(r, 'people.owner_cannot_suspend', app_tests.exec_as(uCust, format($q$select public.platform_set_user_suspended(%L, true, 'Fixture check')$q$, uOut)), na);
  r := app_tests.chk(r, 'people.suspended', app_tests.exec_as(uAdm, format($q$select public.platform_set_user_suspended(%L, true, 'Left the company')$q$, uCust)), 'OK');
  r := app_tests.chk(r, 'people.suspended_person_reads_nothing', app_tests.run_as(uCust, format('select count(*)::text from public.stations where organization_id = %L', org)), '0');
  r := app_tests.chk(r, 'people.suspension_is_in_the_audit_trail', app_tests.run_as(uAdm, format($q$select (new_value->>'is_suspended') || '/' || reason from public.audit_logs where table_name = 'platform_people' and record_id = %L$q$, uCust)), 'true/Left the company');
  r := app_tests.chk(r, 'people.listed_in_system_figures', app_tests.run_as(uAdm, format($q$select count(*)::text from jsonb_array_elements(public.platform_health()->'suspended_people') e where e->>'id' = %L$q$, uCust)), '1');
  r := app_tests.chk(r, 'people.restored', app_tests.exec_as(uAdm, format($q$select public.platform_set_user_suspended(%L, false, 'Back at work')$q$, uCust)), 'OK');
  r := app_tests.chk(r, 'people.restored_person_reads_again', app_tests.run_as(uCust, format('select count(*)::text from public.stations where organization_id = %L', org)), '2');

  -- ================= published price caps =================
  r := app_tests.chk(r, 'cap.source_required', app_tests.run_as(uAdm, $q$select public.platform_save_price_cap('PF Fixture Region', 'PMS', 3000, '2090-01-01', ' ')::text$q$), 'ERR: Enter where this price was published');
  r := app_tests.chk(r, 'cap.owner_cannot_publish', app_tests.run_as(uCust, $q$select public.platform_save_price_cap('PF Fixture Region', 'PMS', 3000, '2090-01-01', 'Notice 1')::text$q$), na);
  c1 := app_tests.must(app_tests.run_as(uAdm, $q$select public.platform_save_price_cap('PF Fixture Region', 'PMS', 3000, '2090-01-01', 'Notice 1')::text$q$));
  r := app_tests.chk(r, 'cap.same_date_refused', app_tests.run_as(uAdm, $q$select public.platform_save_price_cap('pf fixture region', 'PMS', 3100, '2090-01-01', 'Notice 1b')::text$q$), 'ERR: A cap from the same or a later date already exists for this region and product');
  c2 := app_tests.must(app_tests.run_as(uAdm, $q$select public.platform_save_price_cap('PF Fixture Region', 'PMS', 3150.5, '2090-02-01', 'Notice 2')::text$q$));
  r := app_tests.chk(r, 'cap.later_price_closes_the_earlier_one', (select effective_to::text from public.platform_price_caps where id = c1) || '/' || (select cap_price::text || '/' || coalesce(effective_to::text, 'open') from public.platform_price_caps where id = c2), '2090-01-31/3150.50/open');
  r := app_tests.chk(r, 'cap.withdraw_needs_a_reason', app_tests.exec_as(uAdm, format($q$select public.platform_withdraw_price_cap(%L, '')$q$, c2)), 'ERR: Give the reason for withdrawing this price');
  r := app_tests.chk(r, 'cap.withdrawn', app_tests.exec_as(uAdm, format($q$select public.platform_withdraw_price_cap(%L, 'Typed wrongly')$q$, c2)), 'OK');
  r := app_tests.chk(r, 'cap.list_shows_both_with_the_withdrawn_flag', app_tests.run_as(uAdm, $q$select string_agg((e->>'effective_from') || ':' || (e->>'withdrawn'), ',' order by e->>'effective_from') from jsonb_array_elements(public.platform_price_caps_list()) e where e->>'region' = 'PF Fixture Region'$q$), '2090-01-01:false,2090-02-01:true');

  -- ================= usage and system figures =================
  r := app_tests.chk(r, 'usage.row_for_the_organization', app_tests.run_as(uAdm, format($q$select (e->>'stations') || '/' || (e->>'people') || '/' || (e->>'journals') || '/' || ((e->>'changes_30d')::int > 0)::text from jsonb_array_elements(public.platform_usage()) e where e->>'id' = %L$q$, org)), '2/1/0/true');
  r := app_tests.chk(r, 'usage.demo_organization_left_out', app_tests.run_as(uAdm, format($q$select count(*)::text from jsonb_array_elements(public.platform_usage()) e where e->>'id' = %L$q$, demo)), '0');
  r := app_tests.chk(r, 'health.figures_returned', app_tests.run_as(uAdm, $q$select ((q->>'tables')::int >= 82)::text || '/' || ((q->>'database_bytes')::bigint > 0)::text || '/' || ((q->>'people')::int >= 3)::text || '/' || jsonb_typeof(q->'posting_queue') from public.platform_health() q$q$), 'true/true/true/object');

  -- ================= dashboard charts =================
  t1 := app_tests.run_as(uAdm, 'select public.platform_trends()::text')::jsonb;
  r := app_tests.chk(r, 'trends.twelve_months_and_thirty_days_ending_today', jsonb_array_length(t1->'months')::text || '/' || jsonb_array_length(t1->'days')::text || '/' || (t1->'months'->11->>'month') || '/' || (t1->'days'->29->>'day')
        || '/' || (t1->'months'->0->>'month') || '/' || (t1->'days'->0->>'day'),
        '12/30/' || to_char(today, 'YYYY-MM') || '/' || today::text || '/' || to_char(date_trunc('month', today::timestamp) - interval '11 months', 'YYYY-MM') || '/' || (today - 29)::text);
  r := app_tests.chk(r, 'trends.this_month_counts_the_new_organization_and_its_two_stations',
        ((t1->'months'->11->>'new_organizations')::int - (t0->'months'->11->>'new_organizations')::int)::text || '/' || ((t1->'months'->11->>'organizations')::int - (t0->'months'->11->>'organizations')::int)::text
        || '/' || ((t1->'months'->11->>'stations')::int - (t0->'months'->11->>'stations')::int)::text, '1/1/2');
  r := app_tests.chk(r, 'trends.earlier_months_unchanged', ((t1->'months'->10) = (t0->'months'->10))::text, 'true');
  r := app_tests.chk(r, 'trends.invoiced_leaves_out_the_cancelled_invoice_and_received_is_what_was_paid',
        ((t1->'months'->11->>'invoiced')::numeric - (t0->'months'->11->>'invoiced')::numeric)::text || '/' || ((t1->'months'->11->>'received')::numeric - (t0->'months'->11->>'received')::numeric)::text, '200000.00/100000.00');
  r := app_tests.chk(r, 'trends.today_shows_activity_and_the_support_requests',
        (((t1->'days'->29->>'changes')::int - (t0->'days'->29->>'changes')::int) > 0)::text || '/' || (((t1->'days'->29->>'requests')::int - (t0->'days'->29->>'requests')::int) >= 1)::text
        || '/' || ((t1->'days'->29->>'shifts')::int - (t0->'days'->29->>'shifts')::int)::text, 'true/true/0');
  r := app_tests.chk(r, 'trends.statuses_add_up_to_the_overview_count', (select sum((e->>'organizations')::int)::text from jsonb_array_elements(t1->'statuses') e), app_tests.run_as(uAdm, $q$select public.platform_overview()->>'organizations'$q$));
  r := app_tests.chk(r, 'trends.plan_row_gains_the_organization_and_its_stations',
        (select ((e->>'organizations')::int - coalesce((select (b->>'organizations')::int from jsonb_array_elements(t0->'plans') b where b->>'plan' = 'GoFuel Core'), 0))::text || '/'
              || ((e->>'stations')::int - coalesce((select (b->>'stations')::int from jsonb_array_elements(t0->'plans') b where b->>'plan' = 'GoFuel Core'), 0))::text
           from jsonb_array_elements(t1->'plans') e where e->>'plan' = 'GoFuel Core'), '1/2');
  r := app_tests.chk(r, 'trends.regions_count_active_stations_and_name_the_missing_ones',
        (select string_agg(((e->>'stations')::int - coalesce((select (b->>'stations')::int from jsonb_array_elements(t0->'regions') b where b->>'region' = e->>'region'), 0))::text, '/' order by e->>'region')
           from jsonb_array_elements(t1->'regions') e where e->>'region' in ('Dar es Salaam', 'Not set')), '1/1');
  r := app_tests.chk(r, 'trends.anonymous_cannot_call', app_tests.run_anon('select public.platform_trends()::text'), 'ERR: permission denied for function platform_trends');

  -- ================= the Super Admin team =================
  r := app_tests.chk(r, 'team.outsider_is_not_an_admin_before', app_tests.run_as(uOut, 'select public.is_platform_admin()::text'), 'false');
  r := app_tests.chk(r, 'team.email_must_be_valid', app_tests.exec_as(uAdm, $q$select public.platform_grant_admin('nobody')$q$), 'ERR: Enter a valid email address');
  r := app_tests.chk(r, 'team.added', app_tests.exec_as(uAdm, $q$select public.platform_grant_admin(' New.Admin@pf.test ')$q$), 'OK');
  r := app_tests.chk(r, 'team.already_on_the_team', app_tests.exec_as(uAdm, $q$select public.platform_grant_admin('new.admin@pf.test')$q$), 'ERR: This address is already on the team');
  r := app_tests.chk(r, 'team.new_member_is_an_admin_at_once', app_tests.run_as(uOut, 'select public.is_platform_admin()::text'), 'true');
  r := app_tests.chk(r, 'team.list_shows_who_is_active', app_tests.run_as(uAdm, $q$select string_agg((e->>'email') || ':' || (e->>'active') || ':' || (e->>'is_self'), ',' order by e->>'email') from jsonb_array_elements(public.platform_admin_list()) e where e->>'email' like '%@pf.test'$q$), 'admin@pf.test:true:true,new.admin@pf.test:true:false');
  r := app_tests.chk(r, 'team.cannot_suspend_a_team_member', app_tests.exec_as(uAdm, format($q$select public.platform_set_user_suspended(%L, true, 'Fixture check')$q$, uOut)), 'ERR: Remove this person from the Super Admin team first');
  r := app_tests.chk(r, 'team.cannot_remove_yourself', app_tests.exec_as(uAdm, $q$select public.platform_revoke_admin('admin@pf.test', 'Fixture check')$q$), 'ERR: You cannot remove yourself from the team');
  r := app_tests.chk(r, 'team.removal_needs_a_reason', app_tests.exec_as(uAdm, $q$select public.platform_revoke_admin('new.admin@pf.test', '')$q$), 'ERR: Give the reason for removing this person');
  r := app_tests.chk(r, 'team.removed', app_tests.exec_as(uAdm, $q$select public.platform_revoke_admin('new.admin@pf.test', 'Left GoFuel')$q$), 'OK');
  r := app_tests.chk(r, 'team.removed_member_is_refused_at_once', app_tests.run_as(uOut, 'select public.is_platform_admin()::text') || '/' || app_tests.run_as(uOut, 'select public.platform_overview()::text'), 'false/' || na);
  r := app_tests.chk(r, 'team.grant_list_still_not_writable_directly', app_tests.exec_as(uAdm, $q$insert into public.platform_admin_grants (email) values ('x@pf.test')$q$), 'ERR: permission denied for table platform_admin_grants');
  r := app_tests.chk(r, 'team.changes_are_in_the_audit_trail', app_tests.run_as(uAdm, $q$select string_agg(action, ',' order by action) from public.audit_logs where table_name = 'platform_admin_grants' and coalesce(new_value, old_value)->>'email' = 'new.admin@pf.test'$q$), 'delete,insert');

  -- ================= exposure =================
  r := app_tests.chk(r, 'exposure.every_table_has_row_level_security', (select count(*)::text from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and not c.relrowsecurity), '0');
  r := app_tests.chk(r, 'exposure.no_grant_on_the_new_tables', (select count(*)::text from information_schema.role_table_grants g where g.table_schema = 'public' and g.grantee in ('anon', 'authenticated', 'PUBLIC')
      and g.table_name in ('platform_invoices', 'platform_payments', 'support_tickets', 'support_ticket_notes', 'platform_price_caps')), '0');
  r := app_tests.chk(r, 'exposure.no_platform_function_for_anonymous', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace
      and (p.proname like 'platform\_%' or p.proname in ('raise_support_ticket', 'my_support_tickets', 'station_limit_guard')) and has_function_privilege('anon', p.oid, 'execute')), '0');
  r := app_tests.chk(r, 'exposure.every_new_function_pins_its_search_path', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace
      and (p.proname like 'platform\_%' or p.proname in ('raise_support_ticket', 'my_support_tickets', 'station_limit_guard')) and (p.proconfig is null or not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%'))), '0');
  r := app_tests.chk(r, 'baseline.demo_organization_untouched', (select status || '/' || coalesce(station_limit::text, 'none') from public.organizations where id = demo), 'active/none');

  select count(*) filter (where (e->>'ok')::boolean), count(*) filter (where not (e->>'ok')::boolean) into pass, fail from jsonb_array_elements(r) e;
  raise exception 'TEST_RESULTS %', jsonb_build_object('passed', pass, 'failed', fail,
    'failures', coalesce((select jsonb_agg(e) from jsonb_array_elements(r) e where not (e->>'ok')::boolean), '[]'::jsonb))::text;
end $fn$;

revoke execute on all functions in schema app_tests from public, anon, authenticated;
