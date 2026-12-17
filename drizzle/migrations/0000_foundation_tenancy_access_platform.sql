
-- ============ TABLES ============
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  full_name text not null default '',
  phone text,
  locale text not null default 'en' check (locale in ('en','sw')),
  is_suspended boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index profiles_email_idx on public.profiles (lower(email));

create table public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 2 and 120),
  country_code text not null default 'TZ',
  currency_code text not null default 'TZS',
  timezone text not null default 'Africa/Dar_es_Salaam',
  default_locale text not null default 'en' check (default_locale in ('en','sw')),
  is_demo boolean not null default false,
  status text not null default 'active' check (status in ('active','suspended')),
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.legal_entities (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  name text not null check (length(btrim(name)) between 2 and 160),
  registration_number text,
  tax_identification_number text,
  currency_code text not null default 'TZS',
  status text not null default 'active' check (status in ('active','archived')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id)
);
create index legal_entities_org_idx on public.legal_entities (organization_id);

create table public.stations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  legal_entity_id uuid not null,
  code text not null check (length(btrim(code)) between 1 and 20),
  name text not null check (length(btrim(name)) between 2 and 120),
  region text,
  address text,
  latitude numeric(9,6) check (latitude between -90 and 90),
  longitude numeric(9,6) check (longitude between -180 and 180),
  phone text,
  operating_hours text,
  status text not null default 'active' check (status in ('active','inactive')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, code),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create index stations_entity_idx on public.stations (legal_entity_id);

create table public.organization_members (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'active' check (status in ('active','suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, user_id),
  unique (organization_id, id)
);
create index organization_members_user_idx on public.organization_members (user_id, organization_id);

create table public.roles (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid references public.organizations(id) on delete restrict,
  key text not null,
  name text not null,
  description text not null default '',
  is_system boolean not null default false,
  sort_order int not null default 100,
  created_at timestamptz not null default now(),
  unique nulls not distinct (organization_id, key)
);

create table public.permissions (
  key text primary key,
  module text not null,
  action text not null,
  unique (module, action)
);

create table public.role_permissions (
  role_id uuid not null references public.roles(id) on delete cascade,
  permission_key text not null references public.permissions(key) on delete cascade,
  primary key (role_id, permission_key)
);
create index role_permissions_perm_idx on public.role_permissions (permission_key);

create table public.member_roles (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  member_id uuid not null,
  role_id uuid not null references public.roles(id) on delete restrict,
  legal_entity_id uuid,
  station_id uuid,
  granted_by uuid,
  created_at timestamptz not null default now(),
  foreign key (organization_id, member_id) references public.organization_members (organization_id, id) on delete cascade,
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict,
  foreign key (organization_id, station_id) references public.stations (organization_id, id) on delete restrict,
  unique nulls not distinct (member_id, role_id, legal_entity_id, station_id)
);
create index member_roles_org_idx on public.member_roles (organization_id);
create index member_roles_role_idx on public.member_roles (role_id);
create index member_roles_entity_idx on public.member_roles (legal_entity_id);
create index member_roles_station_idx on public.member_roles (station_id);

create table public.station_assignments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  member_id uuid not null,
  station_id uuid not null,
  created_at timestamptz not null default now(),
  foreign key (organization_id, member_id) references public.organization_members (organization_id, id) on delete cascade,
  foreign key (organization_id, station_id) references public.stations (organization_id, id) on delete restrict,
  unique (member_id, station_id)
);
create index station_assignments_station_idx on public.station_assignments (station_id);
create index station_assignments_org_idx on public.station_assignments (organization_id);

create table public.invitations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  email text not null,
  role_id uuid not null references public.roles(id) on delete restrict,
  legal_entity_id uuid,
  station_id uuid,
  token_hash text not null unique,
  invited_by uuid not null,
  expires_at timestamptz not null,
  accepted_at timestamptz,
  accepted_by uuid,
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict,
  foreign key (organization_id, station_id) references public.stations (organization_id, id) on delete restrict
);
create index invitations_org_idx on public.invitations (organization_id, created_at desc);
create index invitations_role_idx on public.invitations (role_id);

create table public.platform_admins (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now()
);
create table public.platform_admin_grants (
  email text primary key,
  created_at timestamptz not null default now()
);

create table public.subscription_plans (
  id uuid primary key default gen_random_uuid(),
  key text not null unique,
  name text not null,
  description text not null default '',
  price_per_station_monthly numeric(14,2) check (price_per_station_monthly >= 0),
  price_is_minimum boolean not null default false,
  currency_code text not null default 'TZS',
  features text[] not null default '{}',
  is_active boolean not null default true,
  sort_order int not null default 100,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null unique references public.organizations(id) on delete restrict,
  plan_id uuid not null references public.subscription_plans(id) on delete restrict,
  status text not null default 'trial' check (status in ('trial','active','grace','expired','cancelled')),
  trial_ends_at timestamptz,
  current_period_end timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index subscriptions_plan_idx on public.subscriptions (plan_id);

create table public.feature_flags (
  key text primary key,
  description text not null default '',
  enabled boolean not null default false,
  updated_at timestamptz not null default now()
);

create table public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid references public.organizations(id) on delete restrict,
  actor_id uuid,
  action text not null,
  table_name text not null,
  record_id text,
  old_value jsonb,
  new_value jsonb,
  reason text,
  source text not null default 'app',
  created_at timestamptz not null default now()
);
create index audit_logs_org_idx on public.audit_logs (organization_id, created_at desc);
create index audit_logs_table_idx on public.audit_logs (table_name, created_at desc);

-- ============ GRANTS ============
grant select on public.profiles to authenticated;
grant update (full_name, phone, locale) on public.profiles to authenticated;
grant select on public.organizations to authenticated;
grant update (name, default_locale, timezone) on public.organizations to authenticated;
grant select, insert on public.legal_entities to authenticated;
grant update (name, registration_number, tax_identification_number, status) on public.legal_entities to authenticated;
grant select, insert on public.stations to authenticated;
grant update (code, name, region, address, latitude, longitude, phone, operating_hours, status) on public.stations to authenticated;
grant select on public.organization_members, public.roles, public.permissions, public.role_permissions, public.member_roles, public.invitations, public.subscriptions, public.audit_logs to authenticated;
grant select, insert, delete on public.station_assignments to authenticated;
grant select, insert on public.subscription_plans to authenticated;
grant update (name, description, price_per_station_monthly, price_is_minimum, features, is_active, sort_order) on public.subscription_plans to authenticated;
grant update (plan_id, status, trial_ends_at, current_period_end) on public.subscriptions to authenticated;
grant select on public.feature_flags to authenticated;
grant update (enabled) on public.feature_flags to authenticated;
grant select on public.platform_admins to authenticated;
grant all on public.profiles, public.organizations, public.legal_entities, public.stations, public.organization_members, public.roles, public.permissions, public.role_permissions, public.member_roles, public.station_assignments, public.invitations, public.platform_admins, public.platform_admin_grants, public.subscription_plans, public.subscriptions, public.feature_flags, public.audit_logs to service_role;

alter table public.profiles enable row level security;
alter table public.organizations enable row level security;
alter table public.legal_entities enable row level security;
alter table public.stations enable row level security;
alter table public.organization_members enable row level security;
alter table public.roles enable row level security;
alter table public.permissions enable row level security;
alter table public.role_permissions enable row level security;
alter table public.member_roles enable row level security;
alter table public.station_assignments enable row level security;
alter table public.invitations enable row level security;
alter table public.platform_admins enable row level security;
alter table public.platform_admin_grants enable row level security;
alter table public.subscription_plans enable row level security;
alter table public.subscriptions enable row level security;
alter table public.feature_flags enable row level security;
alter table public.audit_logs enable row level security;

-- ============ HELPER FUNCTIONS ============
create function public.is_platform_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.platform_admins where user_id = auth.uid())
$$;

create function public.user_org_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select m.organization_id
  from public.organization_members m
  join public.profiles p on p.id = m.user_id
  where m.user_id = auth.uid() and m.status = 'active' and not p.is_suspended
$$;

create function public.perm_org_ids(_perm text) returns setof uuid
language sql stable security definer set search_path = public as $$
  select distinct mr.organization_id
  from public.member_roles mr
  join public.organization_members m on m.id = mr.member_id
  join public.profiles p on p.id = m.user_id
  join public.role_permissions rp on rp.role_id = mr.role_id
  where m.user_id = auth.uid() and m.status = 'active' and not p.is_suspended
    and rp.permission_key = _perm and mr.legal_entity_id is null and mr.station_id is null
$$;

create function public.perm_entity_ids(_perm text) returns setof uuid
language sql stable security definer set search_path = public as $$
  select distinct mr.legal_entity_id
  from public.member_roles mr
  join public.organization_members m on m.id = mr.member_id
  join public.profiles p on p.id = m.user_id
  join public.role_permissions rp on rp.role_id = mr.role_id
  where m.user_id = auth.uid() and m.status = 'active' and not p.is_suspended
    and rp.permission_key = _perm and mr.legal_entity_id is not null and mr.station_id is null
$$;

create function public.perm_station_ids(_perm text) returns setof uuid
language sql stable security definer set search_path = public as $$
  select distinct mr.station_id
  from public.member_roles mr
  join public.organization_members m on m.id = mr.member_id
  join public.profiles p on p.id = m.user_id
  join public.role_permissions rp on rp.role_id = mr.role_id
  where m.user_id = auth.uid() and m.status = 'active' and not p.is_suspended
    and rp.permission_key = _perm and mr.station_id is not null
$$;

create function public.has_permission(_org uuid, _perm text, _entity uuid default null, _station uuid default null) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(
    _org in (select public.perm_org_ids(_perm))
    or (_entity is not null and _entity in (select public.perm_entity_ids(_perm)))
    or (_station is not null and _station in (select public.perm_station_ids(_perm)))
    or (_station is not null and exists (
          select 1 from public.stations s
          where s.id = _station and s.legal_entity_id in (select public.perm_entity_ids(_perm)))),
    false)
$$;

create function public.accessible_station_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select s.id from public.stations s
  where s.organization_id in (select public.user_org_ids())
    and (
      exists (
        select 1 from public.member_roles mr
        join public.organization_members m on m.id = mr.member_id
        where m.user_id = auth.uid() and m.status = 'active' and mr.organization_id = s.organization_id
          and ((mr.legal_entity_id is null and mr.station_id is null)
            or (mr.station_id is null and mr.legal_entity_id = s.legal_entity_id)
            or mr.station_id = s.id))
      or exists (
        select 1 from public.station_assignments sa
        join public.organization_members m on m.id = sa.member_id
        where m.user_id = auth.uid() and m.status = 'active' and sa.station_id = s.id))
$$;

create function public.accessible_entity_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select e.id from public.legal_entities e
  where e.organization_id in (select public.user_org_ids())
    and (
      exists (
        select 1 from public.member_roles mr
        join public.organization_members m on m.id = mr.member_id
        where m.user_id = auth.uid() and m.status = 'active' and mr.organization_id = e.organization_id
          and mr.station_id is null and (mr.legal_entity_id is null or mr.legal_entity_id = e.id))
      or e.id in (select s.legal_entity_id from public.stations s where s.id in (select public.accessible_station_ids())))
$$;

-- caller holds, organization-wide, every permission of the role
create function public.role_grantable(_org uuid, _role uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (
    select 1 from public.role_permissions rp
    where rp.role_id = _role and rp.permission_key not in (
      select rp2.permission_key
      from public.member_roles mr
      join public.organization_members m on m.id = mr.member_id
      join public.role_permissions rp2 on rp2.role_id = mr.role_id
      where m.user_id = auth.uid() and m.status = 'active' and mr.organization_id = _org
        and mr.legal_entity_id is null and mr.station_id is null))
$$;

revoke execute on function public.is_platform_admin(), public.user_org_ids(), public.perm_org_ids(text), public.perm_entity_ids(text), public.perm_station_ids(text), public.has_permission(uuid, text, uuid, uuid), public.accessible_station_ids(), public.accessible_entity_ids(), public.role_grantable(uuid, uuid) from public, anon;
grant execute on function public.is_platform_admin(), public.user_org_ids(), public.perm_org_ids(text), public.perm_entity_ids(text), public.perm_station_ids(text), public.has_permission(uuid, text, uuid, uuid), public.accessible_station_ids(), public.accessible_entity_ids(), public.role_grantable(uuid, uuid) to authenticated, service_role;

-- ============ TRIGGERS ============
create function public.set_updated_at() returns trigger language plpgsql set search_path = public as $$
begin new.updated_at := now(); return new; end $$;

create trigger profiles_updated before update on public.profiles for each row execute function public.set_updated_at();
create trigger organizations_updated before update on public.organizations for each row execute function public.set_updated_at();
create trigger legal_entities_updated before update on public.legal_entities for each row execute function public.set_updated_at();
create trigger stations_updated before update on public.stations for each row execute function public.set_updated_at();
create trigger organization_members_updated before update on public.organization_members for each row execute function public.set_updated_at();
create trigger subscription_plans_updated before update on public.subscription_plans for each row execute function public.set_updated_at();
create trigger subscriptions_updated before update on public.subscriptions for each row execute function public.set_updated_at();
create trigger feature_flags_updated before update on public.feature_flags for each row execute function public.set_updated_at();

create function public.audit_row() returns trigger
language plpgsql security definer set search_path = public as $$
declare _old jsonb; _new jsonb; _row jsonb; _org uuid;
begin
  if tg_op <> 'INSERT' then _old := to_jsonb(old) - 'token_hash'; end if;
  if tg_op <> 'DELETE' then _new := to_jsonb(new) - 'token_hash'; end if;
  _row := coalesce(_new, _old);
  if tg_table_name = 'organizations' then _org := (_row->>'id')::uuid;
  else _org := nullif(_row->>'organization_id', '')::uuid; end if;
  insert into public.audit_logs (organization_id, actor_id, action, table_name, record_id, old_value, new_value, reason, source)
  values (_org, auth.uid(), lower(tg_op), tg_table_name,
          coalesce(_row->>'id', _row->>'user_id', _row->>'key'),
          _old, _new,
          nullif(current_setting('app.audit_reason', true), ''),
          coalesce(nullif(current_setting('app.audit_source', true), ''), 'app'));
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;

create trigger audit_organizations after insert or update or delete on public.organizations for each row execute function public.audit_row();
create trigger audit_legal_entities after insert or update or delete on public.legal_entities for each row execute function public.audit_row();
create trigger audit_stations after insert or update or delete on public.stations for each row execute function public.audit_row();
create trigger audit_organization_members after insert or update or delete on public.organization_members for each row execute function public.audit_row();
create trigger audit_member_roles after insert or update or delete on public.member_roles for each row execute function public.audit_row();
create trigger audit_station_assignments after insert or update or delete on public.station_assignments for each row execute function public.audit_row();
create trigger audit_invitations after insert or update or delete on public.invitations for each row execute function public.audit_row();
create trigger audit_platform_admins after insert or update or delete on public.platform_admins for each row execute function public.audit_row();
create trigger audit_subscription_plans after insert or update or delete on public.subscription_plans for each row execute function public.audit_row();
create trigger audit_subscriptions after insert or update or delete on public.subscriptions for each row execute function public.audit_row();
create trigger audit_feature_flags after insert or update or delete on public.feature_flags for each row execute function public.audit_row();

create function public.audit_logs_immutable() returns trigger language plpgsql set search_path = public as $$
begin raise exception 'audit_logs is append-only'; end $$;
create trigger audit_logs_no_change before update or delete on public.audit_logs for each row execute function public.audit_logs_immutable();

create function public.handle_auth_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into public.profiles (id, email, full_name)
    values (new.id, coalesce(new.email, ''), coalesce(new.raw_user_meta_data->>'full_name', ''))
    on conflict (id) do nothing;
  end if;
  if new.email_confirmed_at is not null
     and exists (select 1 from public.platform_admin_grants g where lower(g.email) = lower(new.email)) then
    insert into public.platform_admins (user_id) values (new.id) on conflict do nothing;
  end if;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_auth_user();
create trigger on_auth_user_confirmed after update of email_confirmed_at on auth.users for each row execute function public.handle_auth_user();

-- ============ POLICIES ============
create policy "profiles_select" on public.profiles for select to authenticated
  using (id = (select auth.uid()) or id in (select m.user_id from public.organization_members m where m.organization_id in (select public.user_org_ids())));
create policy "profiles_update_own" on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

create policy "organizations_select" on public.organizations for select to authenticated
  using (id in (select public.user_org_ids()) or (select public.is_platform_admin()));
create policy "organizations_update" on public.organizations for update to authenticated
  using (id in (select public.perm_org_ids('organization.configure')))
  with check (id in (select public.perm_org_ids('organization.configure')));

create policy "legal_entities_select" on public.legal_entities for select to authenticated
  using (id in (select public.accessible_entity_ids()));
create policy "legal_entities_insert" on public.legal_entities for insert to authenticated
  with check (organization_id in (select public.perm_org_ids('legal_entities.create')));
create policy "legal_entities_update" on public.legal_entities for update to authenticated
  using (organization_id in (select public.perm_org_ids('legal_entities.update')) or id in (select public.perm_entity_ids('legal_entities.update')))
  with check (organization_id in (select public.perm_org_ids('legal_entities.update')) or id in (select public.perm_entity_ids('legal_entities.update')));

create policy "stations_select" on public.stations for select to authenticated
  using (id in (select public.accessible_station_ids()));
create policy "stations_insert" on public.stations for insert to authenticated
  with check (organization_id in (select public.perm_org_ids('stations.create')) or legal_entity_id in (select public.perm_entity_ids('stations.create')));
create policy "stations_update" on public.stations for update to authenticated
  using (organization_id in (select public.perm_org_ids('stations.update')) or legal_entity_id in (select public.perm_entity_ids('stations.update')) or id in (select public.perm_station_ids('stations.update')))
  with check (organization_id in (select public.perm_org_ids('stations.update')) or legal_entity_id in (select public.perm_entity_ids('stations.update')) or id in (select public.perm_station_ids('stations.update')));

create policy "organization_members_select" on public.organization_members for select to authenticated
  using (organization_id in (select public.user_org_ids()));
create policy "roles_select" on public.roles for select to authenticated
  using (organization_id is null or organization_id in (select public.user_org_ids()));
create policy "permissions_select" on public.permissions for select to authenticated using (true);
create policy "role_permissions_select" on public.role_permissions for select to authenticated using (true);
create policy "member_roles_select" on public.member_roles for select to authenticated
  using (organization_id in (select public.user_org_ids()));

create policy "station_assignments_select" on public.station_assignments for select to authenticated
  using (organization_id in (select public.user_org_ids()));
create policy "station_assignments_insert" on public.station_assignments for insert to authenticated
  with check (organization_id in (select public.perm_org_ids('users.manage')));
create policy "station_assignments_delete" on public.station_assignments for delete to authenticated
  using (organization_id in (select public.perm_org_ids('users.manage')));

create policy "invitations_select" on public.invitations for select to authenticated
  using (organization_id in (select public.perm_org_ids('users.manage')));

create policy "platform_admins_select" on public.platform_admins for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_platform_admin()));

create policy "subscription_plans_select" on public.subscription_plans for select to authenticated using (true);
create policy "subscription_plans_insert" on public.subscription_plans for insert to authenticated with check ((select public.is_platform_admin()));
create policy "subscription_plans_update" on public.subscription_plans for update to authenticated
  using ((select public.is_platform_admin())) with check ((select public.is_platform_admin()));

create policy "subscriptions_select" on public.subscriptions for select to authenticated
  using (organization_id in (select public.perm_org_ids('subscription.view')) or (select public.is_platform_admin()));
create policy "subscriptions_update" on public.subscriptions for update to authenticated
  using ((select public.is_platform_admin())) with check ((select public.is_platform_admin()));

create policy "feature_flags_select" on public.feature_flags for select to authenticated using (true);
create policy "feature_flags_update" on public.feature_flags for update to authenticated
  using ((select public.is_platform_admin())) with check ((select public.is_platform_admin()));

create policy "audit_logs_select" on public.audit_logs for select to authenticated
  using (organization_id in (select public.perm_org_ids('audit.view'))
     or ((select public.is_platform_admin()) and table_name in ('subscription_plans','subscriptions','feature_flags','platform_admins','organizations')));

-- ============ MEMBER / INVITATION RPCS ============
create function public.create_invitation(_org uuid, _email text, _role uuid, _entity uuid default null, _station uuid default null) returns text
language plpgsql security definer set search_path = public as $$
declare _token text; _clean text := lower(btrim(_email));
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if not public.has_permission(_org, 'users.manage') then raise exception 'You are not allowed to invite people'; end if;
  if _clean !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(_clean) > 255 then raise exception 'Enter a valid email address'; end if;
  if not exists (select 1 from public.roles r where r.id = _role and (r.organization_id is null or r.organization_id = _org)) then raise exception 'Unknown role'; end if;
  if not public.role_grantable(_org, _role) then raise exception 'You cannot grant a role with more access than your own'; end if;
  if _entity is not null and not exists (select 1 from public.legal_entities where id = _entity and organization_id = _org) then raise exception 'Unknown legal entity'; end if;
  if _station is not null and not exists (select 1 from public.stations where id = _station and organization_id = _org) then raise exception 'Unknown station'; end if;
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

create function public.revoke_invitation(_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare _org uuid;
begin
  select organization_id into _org from public.invitations where id = _id;
  if _org is null or not public.has_permission(_org, 'users.manage') then raise exception 'Not allowed'; end if;
  update public.invitations set revoked_at = now() where id = _id and accepted_at is null and revoked_at is null;
end $$;

create function public.get_invitation(_token text) returns table (organization_name text, role_name text, email text, status text)
language sql stable security definer set search_path = public as $$
  select o.name, r.name, i.email,
         case when i.accepted_at is not null then 'accepted'
              when i.revoked_at is not null then 'revoked'
              when i.expires_at < now() then 'expired'
              else 'pending' end
  from public.invitations i
  join public.organizations o on o.id = i.organization_id
  join public.roles r on r.id = i.role_id
  where i.token_hash = encode(sha256(convert_to(_token, 'utf8')), 'hex')
$$;

create function public.accept_invitation(_token text) returns uuid
language plpgsql security definer set search_path = public as $$
declare _inv public.invitations; _email text; _member uuid;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into _inv from public.invitations
   where token_hash = encode(sha256(convert_to(_token, 'utf8')), 'hex') for update;
  if not found then raise exception 'Invitation not found'; end if;
  if _inv.accepted_at is not null then raise exception 'This invitation has already been used'; end if;
  if _inv.revoked_at is not null then raise exception 'This invitation was cancelled'; end if;
  if _inv.expires_at < now() then raise exception 'This invitation has expired'; end if;
  select lower(u.email) into _email from auth.users u where u.id = auth.uid() and u.email_confirmed_at is not null;
  if _email is null or _email <> lower(_inv.email) then raise exception 'This invitation was sent to a different email address'; end if;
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

create function public.assign_member_role(_member uuid, _role uuid, _entity uuid default null, _station uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare _org uuid; _id uuid;
begin
  select organization_id into _org from public.organization_members where id = _member;
  if _org is null or not public.has_permission(_org, 'users.manage') then raise exception 'Not allowed'; end if;
  if not exists (select 1 from public.roles r where r.id = _role and (r.organization_id is null or r.organization_id = _org)) then raise exception 'Unknown role'; end if;
  if not public.role_grantable(_org, _role) then raise exception 'You cannot grant a role with more access than your own'; end if;
  insert into public.member_roles (organization_id, member_id, role_id, legal_entity_id, station_id, granted_by)
  values (_org, _member, _role, _entity, _station, auth.uid())
  on conflict do nothing returning id into _id;
  return _id;
end $$;

create function public.remove_member_role(_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare _mr public.member_roles; _key text;
begin
  select * into _mr from public.member_roles where id = _id;
  if not found or not public.has_permission(_mr.organization_id, 'users.manage') then raise exception 'Not allowed'; end if;
  if not public.role_grantable(_mr.organization_id, _mr.role_id) then raise exception 'You cannot remove a role with more access than your own'; end if;
  select key into _key from public.roles where id = _mr.role_id;
  if _key = 'organization_owner' and _mr.legal_entity_id is null and _mr.station_id is null and
     (select count(*) from public.member_roles x join public.roles r on r.id = x.role_id
       join public.organization_members m on m.id = x.member_id
       where x.organization_id = _mr.organization_id and r.key = 'organization_owner'
         and x.legal_entity_id is null and x.station_id is null and m.status = 'active') <= 1 then
    raise exception 'An organization must keep at least one owner';
  end if;
  delete from public.member_roles where id = _id;
end $$;

create function public.set_member_status(_member uuid, _status text) returns void
language plpgsql security definer set search_path = public as $$
declare _m public.organization_members;
begin
  if _status not in ('active','suspended') then raise exception 'Invalid status'; end if;
  select * into _m from public.organization_members where id = _member;
  if not found or not public.has_permission(_m.organization_id, 'users.manage') then raise exception 'Not allowed'; end if;
  if _m.user_id = auth.uid() then raise exception 'You cannot change your own access'; end if;
  if exists (select 1 from public.member_roles mr where mr.member_id = _member and not public.role_grantable(_m.organization_id, mr.role_id)) then
    raise exception 'You cannot change someone with more access than your own';
  end if;
  update public.organization_members set status = _status where id = _member;
end $$;

create function public.platform_organizations() returns table (
  id uuid, name text, is_demo boolean, status text, created_at timestamptz,
  station_count bigint, member_count bigint, plan_name text, subscription_id uuid, subscription_status text, trial_ends_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then raise exception 'Not allowed'; end if;
  return query
  select o.id, o.name, o.is_demo, o.status, o.created_at,
         (select count(*) from public.stations s where s.organization_id = o.id),
         (select count(*) from public.organization_members m where m.organization_id = o.id and m.status = 'active'),
         p.name, sub.id, sub.status, sub.trial_ends_at
  from public.organizations o
  left join public.subscriptions sub on sub.organization_id = o.id
  left join public.subscription_plans p on p.id = sub.plan_id
  order by o.created_at desc;
end $$;

revoke execute on function public.create_invitation(uuid, text, uuid, uuid, uuid), public.revoke_invitation(uuid), public.accept_invitation(text), public.assign_member_role(uuid, uuid, uuid, uuid), public.remove_member_role(uuid), public.set_member_status(uuid, text), public.platform_organizations() from public, anon;
grant execute on function public.create_invitation(uuid, text, uuid, uuid, uuid), public.revoke_invitation(uuid), public.accept_invitation(text), public.assign_member_role(uuid, uuid, uuid, uuid), public.remove_member_role(uuid), public.set_member_status(uuid, text), public.platform_organizations() to authenticated, service_role;
revoke execute on function public.get_invitation(text) from public;
grant execute on function public.get_invitation(text) to anon, authenticated, service_role;
revoke execute on function public.audit_row(), public.handle_auth_user(), public.audit_logs_immutable(), public.set_updated_at() from public, anon, authenticated;

-- ============ REFERENCE DATA ============
insert into public.platform_admin_grants (email) values ('ag@gofuel.africa');

insert into public.permissions (key, module, action)
select m || '.' || a, m, a
from unnest(array['dashboard','organization','legal_entities','stations','users','roles','audit','subscription','ledger','finance','operations','inventory','pumps','sales','procurement','customers','suppliers','cash','expenses','people','assets','budgets','ai','goals','assurance','compliance','reports','integrations','customer_portal']) m
cross join unnest(array['view','create','update','submit','approve','reject','post','reverse','export','manage','configure']) a;

insert into public.roles (key, name, description, is_system, sort_order) values
 ('organization_owner','Organization Owner','Full control of the organization.',true,10),
 ('director','Director','Full business visibility and approvals; cannot change the subscription.',true,20),
 ('regional_manager','Regional Manager','Oversees a group of stations and approves their operations.',true,30),
 ('station_manager','Station Manager','Runs daily operations for assigned stations.',true,40),
 ('assistant_station_manager','Assistant Station Manager','Supports daily station operations; cannot submit reports.',true,50),
 ('finance_manager','Finance Manager','Controls accounting, cash, approvals and financial reporting.',true,60),
 ('accountant','Accountant','Records and posts accounting transactions; cannot approve or reverse.',true,70),
 ('procurement_officer','Procurement Officer','Prepares purchase requests, orders and supplier records.',true,80),
 ('inventory_officer','Inventory Officer','Records stock movements and tank readings.',true,90),
 ('cashier','Cashier','Records sales and cash collections.',true,100),
 ('pump_attendant','Pump Attendant','Records pump readings for their shift.',true,110),
 ('hr_manager','HR Manager','Manages employees and payroll.',true,120),
 ('maintenance_officer','Maintenance Officer','Manages assets, inspections and work orders.',true,130),
 ('internal_auditor','Internal Auditor','Reads everything and runs investigations; cannot post or approve.',true,140),
 ('external_auditor','External Auditor','Read-only access to financial and audit records.',true,150),
 ('corporate_customer_admin','Corporate Customer Administrator','Manages a corporate fuel account in the customer portal.',true,160),
 ('corporate_fleet_manager','Corporate Fleet Manager','Manages vehicles and drivers in the customer portal.',true,170),
 ('viewer','Read-only Viewer','Can look at business information but change nothing.',true,180),
 ('ai_service_account','Restricted AI Service Account','Reads permitted records and prepares drafts; cannot approve, post or pay.',true,190);

insert into public.role_permissions (role_id, permission_key)
select r.id, p.key from public.roles r join public.permissions p on (
  (r.key = 'organization_owner')
  or (r.key = 'director' and not (p.module = 'subscription' and p.action <> 'view'))
  or (r.key = 'regional_manager' and (
        (p.action = 'view' and p.module not in ('users','roles','subscription','customer_portal'))
        or (p.module in ('operations','inventory','pumps','sales','expenses','cash') and p.action in ('create','update','submit','approve','reject','export'))
        or (p.module = 'stations' and p.action = 'update')))
  or (r.key = 'station_manager' and (
        (p.module in ('dashboard','stations','people','assets','customers','reports') and p.action = 'view')
        or (p.module in ('operations','inventory','pumps','sales','expenses','cash') and p.action in ('view','create','update','submit'))))
  or (r.key = 'assistant_station_manager' and (
        (p.module in ('dashboard','stations') and p.action = 'view')
        or (p.module in ('operations','inventory','pumps','sales','expenses','cash') and p.action in ('view','create','update'))))
  or (r.key = 'finance_manager' and (
        (p.module in ('ledger','finance','cash','expenses','customers','suppliers','budgets') )
        or (p.module in ('dashboard','stations','legal_entities','organization','audit','subscription','sales','inventory','procurement','operations','assets','people') and p.action = 'view')
        or (p.module = 'reports' and p.action in ('view','export'))))
  or (r.key = 'accountant' and (
        (p.module in ('ledger','finance','cash','expenses','customers','suppliers','budgets') and p.action in ('view','create','update','submit','post','export'))
        or (p.module in ('dashboard','stations','legal_entities','sales','inventory','procurement') and p.action = 'view')
        or (p.module = 'reports' and p.action in ('view','export'))))
  or (r.key = 'procurement_officer' and (
        (p.module in ('procurement','suppliers') and p.action in ('view','create','update','submit'))
        or (p.module in ('inventory','stations') and p.action = 'view')))
  or (r.key = 'inventory_officer' and (
        (p.module in ('inventory') and p.action in ('view','create','update','submit'))
        or (p.module in ('operations','pumps','stations') and p.action = 'view')))
  or (r.key = 'cashier' and (
        (p.module in ('sales','cash') and p.action in ('view','create','update','submit'))
        or (p.module = 'stations' and p.action = 'view')))
  or (r.key = 'pump_attendant' and (
        (p.module in ('operations','pumps') and p.action in ('view','create'))
        or (p.module = 'stations' and p.action = 'view')))
  or (r.key = 'hr_manager' and (
        (p.module = 'people')
        or (p.module in ('stations','dashboard') and p.action = 'view')))
  or (r.key = 'maintenance_officer' and (
        (p.module = 'assets' and p.action in ('view','create','update','submit'))
        or (p.module in ('stations','pumps') and p.action = 'view')))
  or (r.key = 'internal_auditor' and (
        (p.action in ('view','export') and p.module not in ('customer_portal'))
        or (p.module = 'assurance' and p.action in ('create','update','submit'))))
  or (r.key = 'external_auditor' and p.action in ('view','export') and p.module in ('dashboard','ledger','finance','audit','assurance','reports','inventory','cash','stations','legal_entities'))
  or (r.key = 'corporate_customer_admin' and p.module = 'customer_portal' and p.action in ('view','create','update','manage'))
  or (r.key = 'corporate_fleet_manager' and p.module = 'customer_portal' and p.action in ('view','create','update'))
  or (r.key = 'viewer' and p.action = 'view' and p.module not in ('users','roles','audit','subscription','customer_portal'))
  or (r.key = 'ai_service_account' and (
        (p.action = 'view' and p.module in ('dashboard','stations','ledger','finance','operations','inventory','pumps','sales','procurement','customers','suppliers','cash','expenses','assets','budgets','goals','assurance','compliance','reports'))
        or (p.module in ('ai','assurance') and p.action = 'create')))
);

insert into public.subscription_plans (key, name, description, price_per_station_monthly, price_is_minimum, features, sort_order) values
 ('core','GoFuel Core','Station operations and core accounting.',50000,false,array['Station operations','Pump readings','Inventory','Sales','Expenses','Credit customers','Core double-entry accounting','Standard reports','Multi-station dashboard'],10),
 ('pro','GoFuel Pro','Everything in Core, plus GoFuel Intelligence.',120000,false,array['AI assistant','AI CFO','AI investigations','Smart Scan','Forecasting','Advanced reporting','WhatsApp automation','Goal Centre'],20),
 ('assurance','GoFuel Assurance','Everything in Pro, plus managed financial assurance.',250000,true,array['Human-reviewed investigations','Managed financial assurance','Enhanced reporting','Monthly performance reviews','Priority support'],30),
 ('enterprise','Enterprise','Custom pricing for large networks.',null,false,array['Hardware integrations','Custom workflows','Dedicated support','Advanced API access'],40);

insert into public.feature_flags (key, description, enabled) values
 ('demo_access','Signed-in people may open the demonstration organization as read-only viewers.',true),
 ('self_signup_organizations','New accounts may create their own organization on a free trial.',true);
