-- Phase 1 hardening: scope-consistent authorization, tenant/entity/station integrity,
-- server-side NUMERIC finance figures, calendar comparison periods, platform admin provisioning.

-- ============ 1. INTEGRITY CONSTRAINTS ============
alter table public.stations add constraint stations_entity_id_key unique (legal_entity_id, id);
alter table public.stations add constraint stations_org_entity_id_key unique (organization_id, legal_entity_id, id);
alter table public.accounting_periods add constraint accounting_periods_entity_id_key unique (legal_entity_id, id);

alter table public.member_roles add constraint member_roles_station_in_entity_fkey
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict;
alter table public.invitations add constraint invitations_station_in_entity_fkey
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict;
alter table public.journal_lines add constraint journal_lines_org_entity_fkey
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict;
alter table public.journal_lines add constraint journal_lines_entity_station_fkey
  foreign key (legal_entity_id, station_id) references public.stations (legal_entity_id, id) on delete restrict;
alter table public.journal_entries add constraint journal_entries_entity_period_fkey
  foreign key (legal_entity_id, period_id) references public.accounting_periods (legal_entity_id, id) on delete restrict;
alter table public.journal_entries add constraint journal_entries_entity_reverses_fkey
  foreign key (legal_entity_id, reverses_entry_id) references public.journal_entries (legal_entity_id, id) on delete restrict;
alter table public.posting_events add constraint posting_events_entity_entry_fkey
  foreign key (legal_entity_id, journal_entry_id) references public.journal_entries (legal_entity_id, id) on delete restrict;

create index member_roles_scope_idx on public.member_roles (organization_id, legal_entity_id, station_id);
create index invitations_scope_idx on public.invitations (organization_id, legal_entity_id, station_id);
create index journal_lines_org_entity_idx on public.journal_lines (organization_id, legal_entity_id, entry_date);
create index journal_lines_entity_station_idx on public.journal_lines (legal_entity_id, station_id);
create index journal_entries_entity_period_idx on public.journal_entries (legal_entity_id, period_id);
create index journal_entries_entity_reverses_idx on public.journal_entries (legal_entity_id, reverses_entry_id);
create index posting_events_entity_entry_idx on public.posting_events (legal_entity_id, journal_entry_id);

-- Still enforced at commit; lets a rolled-back test transaction create fixture profiles without touching sign-in accounts.
alter table public.profiles alter constraint profiles_id_fkey deferrable initially immediate;

create function public.check_role_scope() returns trigger language plpgsql set search_path = public as $$
begin
  if not exists (select 1 from public.roles r where r.id = new.role_id and (r.organization_id is null or r.organization_id = new.organization_id)) then
    raise exception 'Role does not belong to this organization';
  end if;
  return new;
end $$;
create trigger member_roles_role_scope before insert or update on public.member_roles for each row execute function public.check_role_scope();
create trigger invitations_role_scope before insert or update on public.invitations for each row execute function public.check_role_scope();

-- Narrow direct inserts to business fields (status, currency and ids are not settable from the app).
revoke insert on public.legal_entities from authenticated;
grant insert (organization_id, name, registration_number, tax_identification_number) on public.legal_entities to authenticated;
revoke insert on public.stations from authenticated;
grant insert (organization_id, legal_entity_id, code, name, region, address, latitude, longitude, phone, operating_hours, status) on public.stations to authenticated;

-- ============ 2. VERIFIED EMAIL ON PROFILE + PLATFORM ADMIN PROVISIONING ============
alter table public.profiles add column email_verified boolean not null default false;
update public.profiles p set email_verified = (u.email_confirmed_at is not null), email = coalesce(u.email, p.email)
  from auth.users u where u.id = p.id;

create function public.sync_profile(_id uuid, _email text, _verified boolean, _full_name text) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, full_name, email_verified)
  values (_id, coalesce(_email, ''), coalesce(_full_name, ''), coalesce(_verified, false))
  on conflict (id) do update set email = excluded.email, email_verified = excluded.email_verified;
  if coalesce(_verified, false)
     and exists (select 1 from public.platform_admin_grants g where lower(g.email) = lower(_email)) then
    insert into public.platform_admins (user_id) values (_id) on conflict do nothing;
  else
    delete from public.platform_admins where user_id = _id;
  end if;
end $$;

create or replace function public.handle_auth_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.sync_profile(new.id, new.email, new.email_confirmed_at is not null, new.raw_user_meta_data->>'full_name');
  return new;
end $$;
create trigger on_auth_user_email_changed after update of email on auth.users for each row execute function public.handle_auth_user();

-- Admin only while the account is active and its verified email is exactly an approved address.
create or replace function public.is_platform_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.platform_admins pa
    join public.profiles p on p.id = pa.user_id
    join public.platform_admin_grants g on lower(g.email) = lower(p.email)
    where pa.user_id = auth.uid() and p.email_verified and not p.is_suspended)
$$;

-- ============ 3. SCOPE VALIDATION ============
create function public.assert_scope(_org uuid, _entity uuid, _station uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if _entity is not null and not exists (select 1 from public.legal_entities e where e.id = _entity and e.organization_id = _org) then
    raise exception 'Scope mismatch: legal entity does not belong to this organization';
  end if;
  if _station is not null and not exists (select 1 from public.stations s where s.id = _station and s.organization_id = _org) then
    raise exception 'Scope mismatch: station does not belong to this organization';
  end if;
  if _entity is not null and _station is not null
     and not exists (select 1 from public.stations s where s.id = _station and s.legal_entity_id = _entity) then
    raise exception 'Scope mismatch: station does not belong to this legal entity';
  end if;
end $$;

-- Returns false for any scope that is not internally consistent, instead of trusting the caller's ids.
create or replace function public.has_permission(_org uuid, _perm text, _entity uuid default null, _station uuid default null) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when _org is null or _perm is null then false
    when _entity is not null and not exists (select 1 from public.legal_entities e where e.id = _entity and e.organization_id = _org) then false
    when _station is not null and not exists (
           select 1 from public.stations s
           where s.id = _station and s.organization_id = _org and (_entity is null or s.legal_entity_id = _entity)) then false
    else coalesce(
      _org in (select public.perm_org_ids(_perm))
      or (_entity is not null and _entity in (select public.perm_entity_ids(_perm)))
      or (_station is not null and (
            _station in (select public.perm_station_ids(_perm))
            or exists (select 1 from public.stations s
                       where s.id = _station and s.legal_entity_id in (select public.perm_entity_ids(_perm))))),
      false)
  end
$$;

create or replace function public.create_invitation(_org uuid, _email text, _role uuid, _entity uuid default null, _station uuid default null) returns text
language plpgsql security definer set search_path = public as $$
declare _token text; _clean text := lower(btrim(_email));
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if not public.has_permission(_org, 'users.manage') then raise exception 'You are not allowed to invite people'; end if;
  perform public.assert_scope(_org, _entity, _station);
  if _clean is null or _clean !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(_clean) > 255 then raise exception 'Enter a valid email address'; end if;
  if not exists (select 1 from public.roles r where r.id = _role and (r.organization_id is null or r.organization_id = _org)) then raise exception 'Unknown role'; end if;
  if not public.role_grantable(_org, _role) then raise exception 'You cannot grant a role with more access than your own'; end if;
  if exists (select 1 from public.organization_members m join public.profiles p on p.id = m.user_id where m.organization_id = _org and lower(p.email) = _clean) then
    raise exception 'This person is already a member';
  end if;
  update public.invitations set revoked_at = now()
   where organization_id = _org and lower(email) = _clean and accepted_at is null and revoked_at is null;
  _token := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  insert into public.invitations (organization_id, email, role_id, legal_entity_id, station_id, token_hash, invited_by, expires_at)
  values (_org, _clean, _role, _entity, _station, encode(sha256(convert_to(_token, 'utf8')), 'hex'), auth.uid(), now() + interval '7 days');
  return _token;
end $$;

create or replace function public.accept_invitation(_token text) returns uuid
language plpgsql security definer set search_path = public as $$
declare _inv public.invitations; _email text; _member uuid;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into _inv from public.invitations
   where token_hash = encode(sha256(convert_to(coalesce(_token, ''), 'utf8')), 'hex') for update;
  if not found then raise exception 'Invitation not found'; end if;
  if _inv.accepted_at is not null then raise exception 'This invitation has already been used'; end if;
  if _inv.revoked_at is not null then raise exception 'This invitation was cancelled'; end if;
  if _inv.expires_at < now() then raise exception 'This invitation has expired'; end if;
  select lower(p.email) into _email from public.profiles p
   where p.id = auth.uid() and p.email_verified and not p.is_suspended;
  if _email is null then raise exception 'Confirm your email address before accepting an invitation'; end if;
  if _email <> lower(_inv.email) then raise exception 'This invitation was sent to a different email address'; end if;
  insert into public.organization_members (organization_id, user_id) values (_inv.organization_id, auth.uid())
  on conflict (organization_id, user_id) do update set status = public.organization_members.status
  returning id into _member;
  insert into public.member_roles (organization_id, member_id, role_id, legal_entity_id, station_id, granted_by)
  values (_inv.organization_id, _member, _inv.role_id, _inv.legal_entity_id, _inv.station_id, _inv.invited_by)
  on conflict do nothing;
  if _inv.station_id is not null then
    insert into public.station_assignments (organization_id, member_id, station_id)
    values (_inv.organization_id, _member, _inv.station_id) on conflict do nothing;
  end if;
  update public.invitations set accepted_at = now(), accepted_by = auth.uid() where id = _inv.id;
  return _inv.organization_id;
end $$;

create or replace function public.assign_member_role(_member uuid, _role uuid, _entity uuid default null, _station uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare _org uuid; _id uuid;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select organization_id into _org from public.organization_members where id = _member;
  if _org is null or not public.has_permission(_org, 'users.manage') then raise exception 'Not allowed'; end if;
  perform public.assert_scope(_org, _entity, _station);
  if not exists (select 1 from public.roles r where r.id = _role and (r.organization_id is null or r.organization_id = _org)) then raise exception 'Unknown role'; end if;
  if not public.role_grantable(_org, _role) then raise exception 'You cannot grant a role with more access than your own'; end if;
  insert into public.member_roles (organization_id, member_id, role_id, legal_entity_id, station_id, granted_by)
  values (_org, _member, _role, _entity, _station, auth.uid())
  on conflict do nothing returning id into _id;
  return _id;
end $$;

create or replace function public.create_organization(_name text, _legal_entity_name text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare _org uuid; _member uuid; _clean text := btrim(coalesce(_name, ''));
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if not exists (select 1 from public.profiles p where p.id = auth.uid() and p.email_verified and not p.is_suspended) then
    raise exception 'Confirm your email address first';
  end if;
  if not coalesce((select enabled from public.feature_flags where key = 'self_signup_organizations'), false) and not public.is_platform_admin() then
    raise exception 'Creating new organizations is currently switched off';
  end if;
  if length(_clean) < 2 or length(_clean) > 120 then raise exception 'Enter an organization name between 2 and 120 characters'; end if;
  if (select count(*) from public.organizations where created_by = auth.uid()) >= 5 then raise exception 'You have reached the limit of organizations you can create'; end if;
  insert into public.organizations (name, created_by) values (_clean, auth.uid()) returning id into _org;
  insert into public.legal_entities (organization_id, name) values (_org, coalesce(nullif(btrim(_legal_entity_name), ''), _clean));
  insert into public.organization_members (organization_id, user_id) values (_org, auth.uid()) returning id into _member;
  insert into public.member_roles (organization_id, member_id, role_id, granted_by)
  select _org, _member, r.id, auth.uid() from public.roles r where r.organization_id is null and r.key = 'organization_owner';
  insert into public.fuel_products (organization_id, code, name) values
    (_org, 'PMS', 'Petrol'), (_org, 'AGO', 'Diesel'), (_org, 'IK', 'Kerosene');
  insert into public.subscriptions (organization_id, plan_id, status, trial_ends_at)
  select _org, p.id, 'trial', now() + interval '14 days' from public.subscription_plans p where p.key = 'core';
  return _org;
end $$;

-- ============ 4. ROW-LEVEL RULES ============
-- People directory: only yourself, or people with user viewing rights in the organization.
drop policy "profiles_select" on public.profiles;
create policy "profiles_select" on public.profiles for select to authenticated
  using (id = (select auth.uid())
      or id in (select m.user_id from public.organization_members m where m.organization_id in (select public.perm_org_ids('users.view'))));
drop policy "organization_members_select" on public.organization_members;
create policy "organization_members_select" on public.organization_members for select to authenticated
  using (user_id = (select auth.uid()) or organization_id in (select public.perm_org_ids('users.view')));
drop policy "member_roles_select" on public.member_roles;
create policy "member_roles_select" on public.member_roles for select to authenticated
  using (organization_id in (select public.perm_org_ids('users.view'))
      or member_id in (select m.id from public.organization_members m where m.user_id = (select auth.uid())));

-- Journal headers carry whole-journal totals, so station-scoped people read lines only (through ledger_lines).
drop policy "journal_entries_select" on public.journal_entries;
create policy "journal_entries_select" on public.journal_entries for select to authenticated
  using (organization_id in (select public.perm_org_ids('ledger.view')) or legal_entity_id in (select public.perm_entity_ids('ledger.view')));

-- Station-scoped ledger viewers may read the account list and period status of their station's legal entity.
drop policy "chart_of_accounts_select" on public.chart_of_accounts;
create policy "chart_of_accounts_select" on public.chart_of_accounts for select to authenticated
  using (organization_id in (select public.perm_org_ids('ledger.view'))
      or legal_entity_id in (select public.perm_entity_ids('ledger.view'))
      or legal_entity_id in (select s.legal_entity_id from public.stations s where s.id in (select public.perm_station_ids('ledger.view'))));
drop policy "accounting_periods_select" on public.accounting_periods;
create policy "accounting_periods_select" on public.accounting_periods for select to authenticated
  using (organization_id in (select public.perm_org_ids('ledger.view'))
      or legal_entity_id in (select public.perm_entity_ids('ledger.view'))
      or legal_entity_id in (select s.legal_entity_id from public.stations s where s.id in (select public.perm_station_ids('ledger.view'))));

comment on view public.ledger_lines_view is 'DEPRECATED: replaced by the ledger_lines function, which applies one shared scope rule.';

-- ============ 5. PROFIT AND LOSS MAPPING ============
alter table public.chart_of_accounts add column pl_section text;
update public.chart_of_accounts set pl_section = case
  when account_type = 'revenue' then 'revenue'
  when account_type = 'cost_of_sales' then 'cost_of_sales'
  when account_type = 'expense' and subtype = 'financing' then 'financing_expense'
  when account_type = 'expense' then 'operating_expense' end;
alter table public.chart_of_accounts add constraint chart_of_accounts_pl_section_check check (
     (account_type in ('asset','liability','equity') and pl_section is null)
  or (account_type = 'revenue' and pl_section in ('revenue','other_income'))
  or (account_type = 'cost_of_sales' and pl_section = 'cost_of_sales')
  or (account_type = 'expense' and pl_section in ('operating_expense','other_expense','financing_expense','income_tax')));

create function public.chart_default_pl_section() returns trigger language plpgsql set search_path = public as $$
begin
  if new.pl_section is null then
    new.pl_section := case
      when new.account_type = 'revenue' then 'revenue'
      when new.account_type = 'cost_of_sales' then 'cost_of_sales'
      when new.account_type = 'expense' and new.subtype = 'financing' then 'financing_expense'
      when new.account_type = 'expense' then 'operating_expense' end;
  end if;
  return new;
end $$;
create trigger chart_of_accounts_default_pl_section before insert on public.chart_of_accounts for each row execute function public.chart_default_pl_section();

create function public.seed_chart_additions(_entity uuid) returns void
language sql security definer set search_path = public as $$
  insert into public.chart_of_accounts (organization_id, legal_entity_id, code, name, account_type, subtype, normal_balance, pl_section)
  select e.organization_id, e.id, v.code, v.name, v.account_type, v.subtype, v.normal_balance, v.pl_section
  from public.legal_entities e, (values
    ('4900','Other income','revenue','other_income','credit','other_income'),
    ('6900','Other expenses','expense','other_expense','debit','other_expense'),
    ('7010','Income tax expense','expense','income_tax','debit','income_tax')
  ) as v(code, name, account_type, subtype, normal_balance, pl_section)
  where e.id = _entity
  on conflict (legal_entity_id, code) do nothing
$$;
select public.seed_chart_additions(e.id) from public.legal_entities e;

create or replace function public.legal_entity_after_insert() returns trigger
language plpgsql security definer set search_path = public as $$
declare _today date := (now() at time zone 'Africa/Dar_es_Salaam')::date;
begin
  perform public.seed_default_chart(new.id);
  perform public.seed_chart_additions(new.id);
  perform public.ensure_periods(new.id, date_trunc('year', _today)::date, (date_trunc('year', _today) + interval '1 year - 1 day')::date);
  return new;
end $$;

-- A journal is recorded in the functional currency of its legal entity.
create function public.journal_entry_set_currency() returns trigger language plpgsql security definer set search_path = public as $$
begin
  select e.currency_code into new.currency_code from public.legal_entities e where e.id = new.legal_entity_id;
  return new;
end $$;
create trigger journal_entries_set_currency before insert on public.journal_entries for each row execute function public.journal_entry_set_currency();

-- ============ 6. COMPARISON PERIODS AND DECIMAL HELPERS ============
create function public.comparison_period(_from date, _to date, out prev_from date, out prev_to date, out basis text)
language plpgsql immutable set search_path = public as $$
declare _m0 date := date_trunc('month', _from::timestamp)::date;
        _mend date := (date_trunc('month', _from::timestamp) + interval '1 month - 1 day')::date;
        _pm0 date := (date_trunc('month', _from::timestamp) - interval '1 month')::date;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  if _from = _m0 and _to = _mend then
    prev_from := _pm0; prev_to := _m0 - 1; basis := 'previous_calendar_month';
  elsif _from = _m0 and _to < _mend then
    prev_from := _pm0; prev_to := least(_pm0 + (_to - _from), _m0 - 1); basis := 'previous_month_to_date';
  else
    prev_to := _from - 1; prev_from := _from - (_to - _from + 1); basis := 'previous_equal_length';
  end if;
end $$;

create function public.dec2(_v numeric) returns text language sql immutable set search_path = public as $$
  select round(_v, 2)::text
$$;
create function public.pct_change(_cur numeric, _prev numeric) returns text language sql immutable set search_path = public as $$
  select case when _prev is null or _prev = 0 or _cur is null then null else round((_cur - _prev) / abs(_prev) * 100, 1)::text end
$$;
create function public.ratio_text(_num numeric, _den numeric, _factor numeric, _scale int) returns text language sql immutable set search_path = public as $$
  select case when _den is null or _den = 0 or _num is null then null else round(_num / _den * _factor, _scale)::text end
$$;

-- ============ 7. ONE SHARED FINANCE SCOPE ============
create function public.finance_scope(_org uuid, _perm text, _entity uuid default null, _station uuid default null,
  out org_wide boolean, out entity_ids uuid[], out station_ids uuid[], out all_entity_ids uuid[], out includes_unallocated boolean)
language plpgsql stable security definer set search_path = public as $$
declare _st_entity uuid;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if _org is null or _org not in (select public.user_org_ids()) then raise exception 'You do not have access to this organization'; end if;
  perform public.assert_scope(_org, _entity, _station);
  org_wide := _org in (select public.perm_org_ids(_perm));
  select coalesce(array_agg(e.id), '{}') into entity_ids from public.legal_entities e
   where e.organization_id = _org and (org_wide or e.id in (select public.perm_entity_ids(_perm)));
  select coalesce(array_agg(s.id), '{}') into station_ids from public.stations s
   where s.organization_id = _org and s.id in (select public.perm_station_ids(_perm)) and not (s.legal_entity_id = any(entity_ids));
  if not org_wide and cardinality(entity_ids) = 0 and cardinality(station_ids) = 0 then
    raise exception 'You do not have access to this information';
  end if;
  if _entity is not null then
    if _entity = any(entity_ids) then
      entity_ids := array[_entity]; station_ids := '{}';
    else
      select coalesce(array_agg(s.id), '{}') into station_ids from public.stations s where s.id = any(station_ids) and s.legal_entity_id = _entity;
      entity_ids := '{}';
      if cardinality(station_ids) = 0 then raise exception 'You do not have access to this legal entity'; end if;
    end if;
    org_wide := false;
  end if;
  if _station is not null then
    select s.legal_entity_id into _st_entity from public.stations s where s.id = _station;
    if not (_st_entity = any(entity_ids) or _station = any(station_ids)) then raise exception 'You do not have access to this station'; end if;
    entity_ids := '{}'; station_ids := array[_station]; org_wide := false;
  end if;
  includes_unallocated := org_wide or cardinality(entity_ids) > 0;
  select coalesce(array_agg(distinct q.x), '{}') into all_entity_ids from (
    select unnest(entity_ids) as x
    union select s.legal_entity_id from public.stations s where s.id = any(station_ids)
    union select e.id from public.legal_entities e where org_wide and e.organization_id = _org) q;
end $$;

create function public.scope_currency(_org uuid, _entities uuid[]) returns text
language plpgsql stable security definer set search_path = public as $$
declare _curs text[];
begin
  select coalesce(array_agg(distinct e.currency_code order by e.currency_code), '{}') into _curs
    from public.legal_entities e where e.id = any(_entities);
  if cardinality(_curs) > 1 then
    raise exception 'Totals cannot be combined across currencies (%). Select one legal entity.', array_to_string(_curs, ', ');
  end if;
  return coalesce(_curs[1], (select o.currency_code from public.organizations o where o.id = _org));
end $$;

create function public.finance_lines(_org uuid, _org_wide boolean, _entity_ids uuid[], _station_ids uuid[])
returns table (journal_entry_id uuid, posted_at timestamptz, entry_date date, station_id uuid, product_id uuid,
               account_code text, account_name text, account_type text, subtype text, pl_section text, debit numeric, credit numeric, quantity numeric)
language sql stable set search_path = public as $$
  select l.journal_entry_id, je.posted_at, l.entry_date, l.station_id, l.product_id,
         a.code, a.name, a.account_type, a.subtype, a.pl_section, l.debit, l.credit, l.quantity
  from public.journal_lines l
  join public.chart_of_accounts a on a.id = l.account_id
  join public.journal_entries je on je.id = l.journal_entry_id
  where l.organization_id = _org
    and (_org_wide or l.legal_entity_id = any(_entity_ids) or l.station_id = any(_station_ids))
$$;

-- ============ 8. DASHBOARD FIGURES (all NUMERIC, returned as exact decimal text) ============
drop function public.dashboard_overview(uuid, date, date, uuid);
create function public.dashboard_overview(_org uuid, _from date, _to date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  sc record; cmp record; a record; _cur text;
  _gross numeric; _op numeric; _pbt numeric; _net numeric;
  _pgross numeric; _pop numeric; _ppbt numeric; _pnet numeric;
  _monthly jsonb; _stations jsonb; _station_total jsonb; _products jsonb; _expenses jsonb; _daily jsonb;
  _last timestamptz; _entries bigint; _open int; _m0 date;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  if _to - _from > 3660 then raise exception 'Date range is too long'; end if;
  select * into sc from public.finance_scope(_org, 'finance.view', _entity, _station);
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  select * into cmp from public.comparison_period(_from, _to);

  select
    coalesce(sum(fl.credit - fl.debit) filter (where fl.pl_section = 'revenue' and fl.entry_date between _from and _to), 0) as rev,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'cost_of_sales' and fl.entry_date between _from and _to), 0) as cos,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'operating_expense' and fl.entry_date between _from and _to), 0) as opex,
    coalesce(sum(fl.credit - fl.debit) filter (where fl.pl_section = 'other_income' and fl.entry_date between _from and _to), 0) as oinc,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'other_expense' and fl.entry_date between _from and _to), 0) as oexp,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'financing_expense' and fl.entry_date between _from and _to), 0) as fin,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'income_tax' and fl.entry_date between _from and _to), 0) as tax,
    count(*) filter (where fl.pl_section = 'income_tax' and fl.entry_date between _from and _to) as tax_lines,
    coalesce(sum(case when fl.credit > 0 then fl.quantity else -fl.quantity end)
             filter (where fl.pl_section = 'revenue' and fl.subtype = 'fuel_sales' and fl.quantity is not null and fl.entry_date between _from and _to), 0) as litres,
    coalesce(sum(fl.credit - fl.debit) filter (where fl.pl_section = 'revenue' and fl.subtype = 'fuel_sales' and fl.entry_date between _from and _to), 0) as fuel_rev,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'cost_of_sales' and fl.subtype = 'fuel_cost' and fl.entry_date between _from and _to), 0) as fuel_cos,
    coalesce(sum(fl.credit - fl.debit) filter (where fl.pl_section = 'revenue' and fl.entry_date between cmp.prev_from and cmp.prev_to), 0) as p_rev,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'cost_of_sales' and fl.entry_date between cmp.prev_from and cmp.prev_to), 0) as p_cos,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'operating_expense' and fl.entry_date between cmp.prev_from and cmp.prev_to), 0) as p_opex,
    coalesce(sum(fl.credit - fl.debit) filter (where fl.pl_section = 'other_income' and fl.entry_date between cmp.prev_from and cmp.prev_to), 0) as p_oinc,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'other_expense' and fl.entry_date between cmp.prev_from and cmp.prev_to), 0) as p_oexp,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'financing_expense' and fl.entry_date between cmp.prev_from and cmp.prev_to), 0) as p_fin,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'income_tax' and fl.entry_date between cmp.prev_from and cmp.prev_to), 0) as p_tax,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.subtype = 'cash' and fl.entry_date <= _to), 0) as cash,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.subtype = 'bank' and fl.entry_date <= _to), 0) as bank,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.subtype = 'inventory' and fl.entry_date <= _to), 0) as inv,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.subtype = 'receivable' and fl.entry_date <= _to), 0) as recv,
    coalesce(sum(fl.credit - fl.debit) filter (where fl.subtype = 'payable' and fl.entry_date <= _to), 0) as pay,
    coalesce(sum(fl.debit - fl.credit) filter (where fl.account_type = 'asset' and fl.entry_date <= _to), 0) as assets,
    coalesce(sum(fl.credit - fl.debit) filter (where fl.account_type = 'liability' and fl.entry_date <= _to), 0) as liab
  into a
  from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl;

  _gross := a.rev - a.cos;           _pgross := a.p_rev - a.p_cos;
  _op := _gross - a.opex;            _pop := _pgross - a.p_opex;
  _pbt := _op + a.oinc - a.oexp - a.fin;   _ppbt := _pop + a.p_oinc - a.p_oexp - a.p_fin;
  _net := _pbt - a.tax;              _pnet := _ppbt - a.p_tax;

  _m0 := date_trunc('month', _to::timestamp)::date;
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', to_char(m.d, 'YYYY-MM'),
           'from', m.d, 'to', m.dend,
           'partial', m.dend < (m.d + interval '1 month - 1 day')::date,
           'revenue', public.dec2(x.rev), 'gross_profit', public.dec2(x.rev - x.cos),
           'operating_profit', public.dec2(x.rev - x.cos - x.opex),
           'profit_before_tax', public.dec2(x.rev - x.cos - x.opex + x.oinc - x.oexp - x.fin)) order by m.d), '[]'::jsonb)
    into _monthly
  from (select g::date as d, least((g + interval '1 month - 1 day')::date, _to) as dend
          from generate_series((_m0 - interval '5 months')::timestamp, _m0::timestamp, interval '1 month') g) m
  cross join lateral (
    select coalesce(sum(fl.credit - fl.debit) filter (where fl.pl_section = 'revenue'), 0) as rev,
           coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'cost_of_sales'), 0) as cos,
           coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'operating_expense'), 0) as opex,
           coalesce(sum(fl.credit - fl.debit) filter (where fl.pl_section = 'other_income'), 0) as oinc,
           coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'other_expense'), 0) as oexp,
           coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'financing_expense'), 0) as fin
    from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
    where fl.entry_date between m.d and m.dend) x;

  with st as (
    select s.id, s.code, s.name from public.stations s
     where s.organization_id = _org and (sc.org_wide or s.legal_entity_id = any(sc.entity_ids) or s.id = any(sc.station_ids))),
  agg as (
    select fl.station_id as sid,
           coalesce(sum(fl.credit - fl.debit) filter (where fl.pl_section = 'revenue'), 0) as rev,
           coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'cost_of_sales'), 0) as cos,
           coalesce(sum(fl.debit - fl.credit) filter (where fl.pl_section = 'operating_expense'), 0) as opex,
           coalesce(sum(case when fl.credit > 0 then fl.quantity else -fl.quantity end)
                    filter (where fl.pl_section = 'revenue' and fl.subtype = 'fuel_sales' and fl.quantity is not null), 0) as litres
    from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
    where fl.entry_date between _from and _to and fl.pl_section in ('revenue','cost_of_sales','operating_expense')
    group by fl.station_id),
  r_all as (
    select st.id, st.code, st.name, coalesce(agg.rev, 0) as rev, coalesce(agg.cos, 0) as cos, coalesce(agg.opex, 0) as opex,
           coalesce(agg.litres, 0) as litres, 0 as ord
      from st left join agg on agg.sid = st.id
    union all
    select null, null, 'Unallocated (head office)', agg.rev, agg.cos, agg.opex, agg.litres, 1
      from agg where agg.sid is null and sc.includes_unallocated)
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', r_all.id, 'code', r_all.code, 'name', r_all.name, 'unallocated', r_all.ord = 1,
           'revenue', public.dec2(r_all.rev), 'cost_of_sales', public.dec2(r_all.cos), 'gross_profit', public.dec2(r_all.rev - r_all.cos),
           'operating_expenses', public.dec2(r_all.opex), 'operating_profit', public.dec2(r_all.rev - r_all.cos - r_all.opex),
           'operating_margin_pct', public.ratio_text(r_all.rev - r_all.cos - r_all.opex, r_all.rev, 100, 2),
           'litres', round(r_all.litres, 3)::text) order by r_all.ord, r_all.code), '[]'::jsonb),
         jsonb_build_object(
           'station_count', count(*) filter (where r_all.ord = 0),
           'revenue', public.dec2(coalesce(sum(r_all.rev), 0)), 'cost_of_sales', public.dec2(coalesce(sum(r_all.cos), 0)),
           'gross_profit', public.dec2(coalesce(sum(r_all.rev - r_all.cos), 0)),
           'operating_expenses', public.dec2(coalesce(sum(r_all.opex), 0)),
           'operating_profit', public.dec2(coalesce(sum(r_all.rev - r_all.cos - r_all.opex), 0)),
           'operating_margin_pct', public.ratio_text(coalesce(sum(r_all.rev - r_all.cos - r_all.opex), 0), coalesce(sum(r_all.rev), 0), 100, 2),
           'litres', round(coalesce(sum(r_all.litres), 0), 3)::text)
    into _stations, _station_total
  from r_all;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', y.id, 'name', y.name, 'revenue', public.dec2(y.rev), 'litres', round(y.litres, 3)::text,
           'revenue_share_pct', public.ratio_text(y.rev, y.total, 100, 1)) order by y.rev desc, y.name), '[]'::jsonb)
    into _products
  from (
    select p.id, p.name, sum(fl.credit - fl.debit) as rev,
           coalesce(sum(case when fl.credit > 0 then fl.quantity else -fl.quantity end) filter (where fl.quantity is not null), 0) as litres,
           sum(sum(fl.credit - fl.debit)) over () as total
    from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
    join public.fuel_products p on p.id = fl.product_id
    where fl.pl_section = 'revenue' and fl.entry_date between _from and _to
    group by p.id, p.name) y;

  select coalesce(jsonb_agg(jsonb_build_object('code', z.code, 'name', z.name, 'section', z.pl_section, 'amount', public.dec2(z.amount))
                            order by z.amount desc, z.code), '[]'::jsonb)
    into _expenses
  from (
    select fl.account_code as code, fl.account_name as name, fl.pl_section, sum(fl.debit - fl.credit) as amount
    from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
    where fl.account_type = 'expense' and fl.entry_date between _from and _to
    group by fl.account_code, fl.account_name, fl.pl_section
    having sum(fl.debit - fl.credit) <> 0) z;

  select coalesce(jsonb_agg(jsonb_build_object('day', w.day, 'revenue', public.dec2(w.rev)) order by w.day), '[]'::jsonb)
    into _daily
  from (
    select fl.entry_date as day, sum(fl.credit - fl.debit) as rev
    from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
    where fl.pl_section = 'revenue' and fl.entry_date between _from and _to
    group by fl.entry_date) w;

  select count(distinct fl.journal_entry_id), max(fl.posted_at) into _entries, _last
    from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
   where fl.entry_date between _from and _to;
  select count(*) into _open from public.accounting_periods p
   where p.legal_entity_id = any(sc.all_entity_ids) and p.status = 'open' and p.start_date <= _to and p.end_date >= _from;

  return jsonb_build_object(
    'scope', jsonb_build_object('from', _from, 'to', _to, 'entity_id', _entity, 'station_id', _station,
              'organization_wide', sc.org_wide, 'includes_unallocated', sc.includes_unallocated, 'currency', _cur,
              'legal_entity_count', cardinality(sc.all_entity_ids)),
    'comparison', jsonb_build_object('from', cmp.prev_from, 'to', cmp.prev_to, 'basis', cmp.basis),
    'pl', jsonb_build_object(
      'revenue', public.dec2(a.rev), 'cost_of_sales', public.dec2(a.cos), 'gross_profit', public.dec2(_gross),
      'operating_expenses', public.dec2(a.opex), 'operating_profit', public.dec2(_op),
      'other_income', public.dec2(a.oinc), 'other_expenses', public.dec2(a.oexp), 'financing_expenses', public.dec2(a.fin),
      'profit_before_tax', public.dec2(_pbt), 'income_tax_expense', public.dec2(a.tax), 'net_profit_after_tax', public.dec2(_net),
      'income_tax_recorded', a.tax_lines > 0,
      'gross_margin_pct', public.ratio_text(_gross, a.rev, 100, 2),
      'litres_sold', round(a.litres, 3)::text,
      'fuel_margin_per_litre', public.ratio_text(a.fuel_rev - a.fuel_cos, a.litres, 1, 2)),
    'previous', jsonb_build_object(
      'revenue', public.dec2(a.p_rev), 'gross_profit', public.dec2(_pgross), 'operating_profit', public.dec2(_pop),
      'profit_before_tax', public.dec2(_ppbt), 'net_profit_after_tax', public.dec2(_pnet)),
    'change', jsonb_build_object(
      'revenue_pct', public.pct_change(a.rev, a.p_rev), 'gross_profit_pct', public.pct_change(_gross, _pgross),
      'operating_profit_pct', public.pct_change(_op, _pop), 'profit_before_tax_pct', public.pct_change(_pbt, _ppbt),
      'net_profit_after_tax_pct', public.pct_change(_net, _pnet)),
    'balances', jsonb_build_object(
      'cash', public.dec2(a.cash), 'bank', public.dec2(a.bank), 'cash_and_bank', public.dec2(a.cash + a.bank),
      'inventory', public.dec2(a.inv), 'receivables', public.dec2(a.recv), 'payables', public.dec2(a.pay),
      'total_assets', public.dec2(a.assets), 'total_liabilities', public.dec2(a.liab)),
    'monthly', _monthly, 'stations', _stations, 'station_total', _station_total,
    'products', _products, 'expenses', _expenses, 'daily', _daily,
    'meta', jsonb_build_object('last_posted_at', _last, 'journal_count', _entries,
              'status', case when _open = 0 and _entries > 0 then 'finalized' else 'provisional' end));
end $$;

-- ============ 9. LEDGER DRILL-DOWN (same scope rule) ============
drop function public.ledger_totals(uuid, text[], text[], date, date, uuid);
create function public.ledger_totals(_org uuid, _types text[] default null, _subtypes text[] default null, _sections text[] default null,
  _from date default null, _to date default null, _entity uuid default null, _station uuid default null)
returns table (total_debit text, total_credit text, net_debit text, line_count bigint, currency_code text)
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, _station);
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  return query
  select public.dec2(coalesce(sum(fl.debit), 0)), public.dec2(coalesce(sum(fl.credit), 0)),
         public.dec2(coalesce(sum(fl.debit - fl.credit), 0)), count(*), _cur
  from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
  where (_types is null or fl.account_type = any(_types))
    and (_subtypes is null or fl.subtype = any(_subtypes))
    and (_sections is null or fl.pl_section = any(_sections))
    and (_from is null or fl.entry_date >= _from)
    and (_to is null or fl.entry_date <= _to);
end $$;

create function public.ledger_lines(_org uuid, _types text[] default null, _subtypes text[] default null, _sections text[] default null,
  _from date default null, _to date default null, _entity uuid default null, _station uuid default null,
  _limit int default 50, _offset int default 0)
returns table (id uuid, entry_date date, entry_number bigint, journal_entry_id uuid, description text, memo text,
               is_reversal boolean, is_reversed boolean, account_code text, account_name text, account_type text, pl_section text,
               legal_entity_name text, station_name text, product_name text, quantity text, debit text, credit text, currency_code text)
language plpgsql stable security definer set search_path = public as $$
declare sc record;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, _station);
  return query
  select l.id, l.entry_date, je.entry_number, l.journal_entry_id, je.description, l.memo,
         je.reverses_entry_id is not null, je.reversed_by_entry_id is not null,
         a.code, a.name, a.account_type, a.pl_section, e.name, s.name, p.name,
         round(l.quantity, 3)::text, public.dec2(l.debit), public.dec2(l.credit), je.currency_code
  from public.journal_lines l
  join public.journal_entries je on je.id = l.journal_entry_id
  join public.chart_of_accounts a on a.id = l.account_id
  join public.legal_entities e on e.id = l.legal_entity_id
  left join public.stations s on s.id = l.station_id
  left join public.fuel_products p on p.id = l.product_id
  where l.organization_id = _org
    and (sc.org_wide or l.legal_entity_id = any(sc.entity_ids) or l.station_id = any(sc.station_ids))
    and (_types is null or a.account_type = any(_types))
    and (_subtypes is null or a.subtype = any(_subtypes))
    and (_sections is null or a.pl_section = any(_sections))
    and (_from is null or l.entry_date >= _from)
    and (_to is null or l.entry_date <= _to)
  order by l.entry_date desc, je.entry_number desc, l.line_no, l.id
  limit least(greatest(coalesce(_limit, 50), 1), 200) offset greatest(coalesce(_offset, 0), 0);
end $$;

-- ============ 10. EXECUTE GRANTS ============
revoke execute on function public.dashboard_overview(uuid, date, date, uuid, uuid), public.ledger_totals(uuid, text[], text[], text[], date, date, uuid, uuid),
  public.ledger_lines(uuid, text[], text[], text[], date, date, uuid, uuid, int, int), public.comparison_period(date, date) from public, anon;
grant execute on function public.dashboard_overview(uuid, date, date, uuid, uuid), public.ledger_totals(uuid, text[], text[], text[], date, date, uuid, uuid),
  public.ledger_lines(uuid, text[], text[], text[], date, date, uuid, uuid, int, int), public.comparison_period(date, date) to authenticated, service_role;
revoke execute on function public.sync_profile(uuid, text, boolean, text), public.assert_scope(uuid, uuid, uuid), public.finance_scope(uuid, text, uuid, uuid),
  public.scope_currency(uuid, uuid[]), public.finance_lines(uuid, boolean, uuid[], uuid[]), public.seed_chart_additions(uuid),
  public.check_role_scope(), public.chart_default_pl_section(), public.journal_entry_set_currency(),
  public.dec2(numeric), public.pct_change(numeric, numeric), public.ratio_text(numeric, numeric, numeric, int) from public, anon, authenticated;
grant execute on function public.sync_profile(uuid, text, boolean, text), public.assert_scope(uuid, uuid, uuid), public.finance_scope(uuid, text, uuid, uuid),
  public.scope_currency(uuid, uuid[]), public.finance_lines(uuid, boolean, uuid[], uuid[]), public.seed_chart_additions(uuid),
  public.dec2(numeric), public.pct_change(numeric, numeric), public.ratio_text(numeric, numeric, numeric, int) to service_role;
