
revoke all on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke all on tables from anon, authenticated;

grant select on public.profiles to authenticated;
grant update (full_name, phone, locale) on public.profiles to authenticated;

grant select on public.organizations to authenticated;
grant update (name, default_locale, timezone) on public.organizations to authenticated;

grant select on public.legal_entities to authenticated;
grant insert (organization_id, name, registration_number, tax_identification_number) on public.legal_entities to authenticated;
grant update (name, registration_number, tax_identification_number, status) on public.legal_entities to authenticated;

grant select on public.stations to authenticated;
grant insert (organization_id, legal_entity_id, code, name, region, address, latitude, longitude, phone, operating_hours, status) on public.stations to authenticated;
grant update (code, name, region, address, latitude, longitude, phone, operating_hours, status) on public.stations to authenticated;

grant select on public.organization_members, public.roles, public.permissions, public.role_permissions, public.member_roles,
  public.subscriptions, public.audit_logs, public.platform_admins, public.feature_flags, public.subscription_plans,
  public.fuel_products, public.chart_of_accounts, public.accounting_periods, public.journal_entries, public.journal_lines, public.posting_events
  to authenticated;

-- the invitation token hash is never readable from the app
grant select (id, organization_id, email, role_id, legal_entity_id, station_id, invited_by, expires_at, accepted_at, accepted_by, revoked_at, created_at)
  on public.invitations to authenticated;

grant insert, delete on public.station_assignments to authenticated;
grant select on public.station_assignments to authenticated;

grant insert (key, name, description, price_per_station_monthly, price_is_minimum, currency_code, features, is_active, sort_order) on public.subscription_plans to authenticated;
grant update (name, description, price_per_station_monthly, price_is_minimum, features, is_active, sort_order) on public.subscription_plans to authenticated;
grant update (plan_id, status, trial_ends_at, current_period_end) on public.subscriptions to authenticated;
grant update (enabled) on public.feature_flags to authenticated;
