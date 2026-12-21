-- Super Admin suite: provisioning of customer organizations and stations, suspension (read-only), station limits,
-- GoFuel's own invoices and payments, usage figures, support requests, people lookup, published price caps,
-- system figures and the Super Admin team. Every function checks is_platform_admin() itself; the new tables have
-- no grants for application users and are reached only through these functions.

-- ============ 1. ORGANIZATION: STATION LIMIT AND SUSPENSION ============
alter table public.organizations
  add column station_limit integer,
  add column suspended_at timestamptz,
  add column suspended_reason text;
alter table public.organizations add constraint organizations_station_limit_check check (station_limit is null or station_limit between 1 and 10000);

-- A suspended organization is read-only: its people keep the permissions that end in .view and .export only.
create or replace function public.perm_org_ids(_perm text) returns setof uuid
language sql stable security definer set search_path = public as $fn$
  select distinct mr.organization_id
  from public.member_roles mr
  join public.organization_members m on m.id = mr.member_id
  join public.profiles p on p.id = m.user_id
  join public.role_permissions rp on rp.role_id = mr.role_id
  join public.organizations o on o.id = mr.organization_id
  where m.user_id = auth.uid() and m.status = 'active' and not p.is_suspended
    and rp.permission_key = _perm and mr.legal_entity_id is null and mr.station_id is null
    and (o.status = 'active' or _perm like '%.view' or _perm like '%.export')
$fn$;

create or replace function public.perm_entity_ids(_perm text) returns setof uuid
language sql stable security definer set search_path = public as $fn$
  select distinct mr.legal_entity_id
  from public.member_roles mr
  join public.organization_members m on m.id = mr.member_id
  join public.profiles p on p.id = m.user_id
  join public.role_permissions rp on rp.role_id = mr.role_id
  join public.organizations o on o.id = mr.organization_id
  where m.user_id = auth.uid() and m.status = 'active' and not p.is_suspended
    and rp.permission_key = _perm and mr.legal_entity_id is not null and mr.station_id is null
    and (o.status = 'active' or _perm like '%.view' or _perm like '%.export')
$fn$;

create or replace function public.perm_station_ids(_perm text) returns setof uuid
language sql stable security definer set search_path = public as $fn$
  select distinct mr.station_id
  from public.member_roles mr
  join public.organization_members m on m.id = mr.member_id
  join public.profiles p on p.id = m.user_id
  join public.role_permissions rp on rp.role_id = mr.role_id
  join public.organizations o on o.id = mr.organization_id
  where m.user_id = auth.uid() and m.status = 'active' and not p.is_suspended
    and rp.permission_key = _perm and mr.station_id is not null
    and (o.status = 'active' or _perm like '%.view' or _perm like '%.export')
$fn$;

create or replace function public.perm_any_station_ids(_perms text[]) returns setof uuid
language sql stable security definer set search_path = public as $fn$
  select s.id from public.stations s
  where exists (
    select 1 from public.member_roles mr
    join public.organization_members m on m.id = mr.member_id
    join public.profiles p on p.id = m.user_id
    join public.role_permissions rp on rp.role_id = mr.role_id
    join public.organizations o on o.id = mr.organization_id
    where m.user_id = auth.uid() and m.status = 'active' and not p.is_suspended
      and rp.permission_key = any(_perms) and mr.organization_id = s.organization_id
      and (o.status = 'active' or rp.permission_key like '%.view' or rp.permission_key like '%.export')
      and ((mr.legal_entity_id is null and mr.station_id is null)
        or (mr.station_id is null and mr.legal_entity_id = s.legal_entity_id)
        or mr.station_id = s.id))
$fn$;

create function public.station_limit_guard() returns trigger
language plpgsql security definer set search_path = public as $fn$
declare _limit integer;
begin
  select station_limit into _limit from public.organizations where id = new.organization_id;
  if _limit is not null and (select count(*) from public.stations where organization_id = new.organization_id) >= _limit then
    raise exception 'This organization has reached its limit of % stations', _limit;
  end if;
  return new;
end $fn$;
create trigger stations_limit before insert on public.stations for each row execute function public.station_limit_guard();

-- ============ 2. TABLES ============
create sequence public.platform_invoice_seq;
create sequence public.support_ticket_seq;

create table public.platform_invoices (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  invoice_no text not null unique,
  period_start date not null,
  period_end date not null,
  plan_name text not null default '',
  station_count integer not null check (station_count > 0),
  unit_price numeric(18,2) not null check (unit_price >= 0),
  amount numeric(18,2) not null check (amount >= 0),
  currency_code text not null default 'TZS',
  due_date date not null,
  note text,
  status text not null default 'issued' check (status in ('issued','paid','void')),
  issued_by uuid not null,
  created_at timestamptz not null default now(),
  voided_at timestamptz, voided_by uuid, void_reason text,
  check (period_end >= period_start));
create index platform_invoices_org_idx on public.platform_invoices (organization_id, created_at desc);

create table public.platform_payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.platform_invoices(id) on delete restrict,
  organization_id uuid not null references public.organizations(id) on delete restrict,
  amount numeric(18,2) not null check (amount > 0),
  paid_on date not null,
  method text not null check (method in ('bank_transfer','cheque','mobile_money','cash')),
  reference text not null check (length(btrim(reference)) >= 2),
  recorded_by uuid not null,
  created_at timestamptz not null default now());
create index platform_payments_invoice_idx on public.platform_payments (invoice_id);
create index platform_payments_org_idx on public.platform_payments (organization_id);

create table public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  ticket_no text not null unique,
  organization_id uuid references public.organizations(id) on delete restrict,
  raised_by uuid,
  contact_name text not null default '',
  contact_email text not null default '',
  subject text not null check (length(btrim(subject)) between 3 and 160),
  description text not null check (length(btrim(description)) between 1 and 4000),
  priority text not null default 'normal' check (priority in ('low','normal','high','urgent')),
  status text not null default 'open' check (status in ('open','in_progress','waiting_customer','resolved','closed')),
  source text not null check (source in ('customer','platform')),
  assigned_to uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  resolved_at timestamptz);
create index support_tickets_org_idx on public.support_tickets (organization_id, created_at desc);
create index support_tickets_raised_idx on public.support_tickets (raised_by, created_at desc);
create index support_tickets_status_idx on public.support_tickets (status, created_at desc);

create table public.support_ticket_notes (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.support_tickets(id) on delete restrict,
  author_id uuid not null,
  visible_to_customer boolean not null default false,
  body text not null check (length(btrim(body)) between 1 and 4000),
  created_at timestamptz not null default now());
create index support_ticket_notes_ticket_idx on public.support_ticket_notes (ticket_id, created_at);

create table public.platform_price_caps (
  id uuid primary key default gen_random_uuid(),
  country_code text not null default 'TZ',
  region text not null check (length(btrim(region)) between 2 and 80),
  product_code text not null check (product_code in ('PMS','AGO','IK')),
  cap_price numeric(18,2) not null check (cap_price > 0),
  currency_code text not null default 'TZS',
  effective_from date not null,
  effective_to date,
  source_reference text not null check (length(btrim(source_reference)) >= 3),
  entered_by uuid not null,
  created_at timestamptz not null default now(),
  withdrawn_at timestamptz, withdrawn_by uuid, withdrawn_reason text,
  check (effective_to is null or effective_to >= effective_from));
create unique index platform_price_caps_one_per_date on public.platform_price_caps (country_code, lower(region), product_code, effective_from) where withdrawn_at is null;

revoke all on public.platform_invoices, public.platform_payments, public.support_tickets, public.support_ticket_notes, public.platform_price_caps from public, anon, authenticated;
revoke all on sequence public.platform_invoice_seq, public.support_ticket_seq from public, anon, authenticated;
grant all on public.platform_invoices, public.platform_payments, public.support_tickets, public.support_ticket_notes, public.platform_price_caps to service_role;
alter table public.platform_invoices enable row level security;
alter table public.platform_payments enable row level security;
alter table public.support_tickets enable row level security;
alter table public.support_ticket_notes enable row level security;
alter table public.platform_price_caps enable row level security;

create trigger audit_platform_invoices after insert or update or delete on public.platform_invoices for each row execute function public.audit_row();
create trigger audit_platform_payments after insert or update or delete on public.platform_payments for each row execute function public.audit_row();
create trigger audit_support_tickets after insert or update or delete on public.support_tickets for each row execute function public.audit_row();
create trigger audit_support_ticket_notes after insert or update or delete on public.support_ticket_notes for each row execute function public.audit_row();
create trigger audit_platform_price_caps after insert or update or delete on public.platform_price_caps for each row execute function public.audit_row();
create trigger audit_platform_admin_grants after insert or update or delete on public.platform_admin_grants for each row execute function public.audit_row();

-- Customers never see the audit trail of GoFuel's own records about them; Super Admins see the platform tables only.
drop policy "audit_logs_select" on public.audit_logs;
create policy "audit_logs_select" on public.audit_logs for select to authenticated using (
  (organization_id in (select public.perm_org_ids('audit.view'))
     and table_name not in ('platform_invoices','platform_payments','support_tickets','support_ticket_notes'))
  or ((select public.is_platform_admin()) and table_name in ('subscription_plans','subscriptions','feature_flags','platform_admins','platform_admin_grants',
     'organizations','platform_invoices','platform_payments','support_tickets','support_ticket_notes','platform_price_caps','platform_people')));

-- ============ 3. HELPERS ============
create function public.platform_guard() returns void
language plpgsql security definer set search_path = public as $fn$
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if not public.is_platform_admin() then raise exception 'Not allowed'; end if;
  perform set_config('app.audit_source', 'platform', true);
end $fn$;

create function public.platform_org(_org uuid) returns public.organizations
language plpgsql security definer set search_path = public as $fn$
declare o public.organizations;
begin
  select * into o from public.organizations where id = _org;
  if not found then raise exception 'Organization not found'; end if;
  if o.is_demo then raise exception 'The demonstration organization cannot be changed here'; end if;
  return o;
end $fn$;

create function public.platform_today() returns date language sql stable set search_path = public as $fn$
  select (now() at time zone 'Africa/Dar_es_Salaam')::date
$fn$;

create function public.platform_new_invitation(_org uuid, _mail text) returns text
language plpgsql security definer set search_path = public as $fn$
declare _token text; _role uuid;
begin
  if _mail is null or _mail !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(_mail) > 255 then raise exception 'Enter a valid email address for the owner'; end if;
  select id into _role from public.roles where organization_id is null and key = 'organization_owner';
  if exists (select 1 from public.organization_members m join public.profiles p on p.id = m.user_id where m.organization_id = _org and lower(p.email) = _mail) then
    raise exception 'This person is already a member';
  end if;
  update public.invitations set revoked_at = now()
   where organization_id = _org and lower(email) = _mail and accepted_at is null and revoked_at is null;
  _token := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  insert into public.invitations (organization_id, email, role_id, token_hash, invited_by, expires_at)
  values (_org, _mail, _role, encode(sha256(convert_to(_token, 'utf8')), 'hex'), auth.uid(), now() + interval '7 days');
  return _token;
end $fn$;

-- ============ 4. ORGANIZATIONS AND STATIONS ============
create function public.platform_overview() returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare _out jsonb;
begin
  perform public.platform_guard();
  with o as (
    select o.id, o.status, sub.status as sub_status, p.price_per_station_monthly as price,
           (select count(*) from public.stations s where s.organization_id = o.id and s.status = 'active') as active_stations
    from public.organizations o
    left join public.subscriptions sub on sub.organization_id = o.id
    left join public.subscription_plans p on p.id = sub.plan_id
    where not o.is_demo)
  select jsonb_build_object(
    'organizations', count(*),
    'active', count(*) filter (where sub_status = 'active' and status = 'active'),
    'trial', count(*) filter (where sub_status = 'trial' and status = 'active'),
    'suspended', count(*) filter (where status = 'suspended'),
    'stations', coalesce(sum(active_stations), 0),
    'billable_stations', coalesce(sum(active_stations) filter (where sub_status = 'active' and status = 'active' and price is not null), 0),
    'custom_priced', count(*) filter (where sub_status = 'active' and status = 'active' and price is null),
    'mrr', round(coalesce(sum(active_stations * price) filter (where sub_status = 'active' and status = 'active'), 0), 2)::text,
    'arr', round(coalesce(sum(active_stations * price) filter (where sub_status = 'active' and status = 'active'), 0) * 12, 2)::text,
    'outstanding', (select round(coalesce(sum(i.amount - coalesce((select sum(pm.amount) from public.platform_payments pm where pm.invoice_id = i.id), 0)), 0), 2)::text
                      from public.platform_invoices i where i.status = 'issued'),
    'overdue_invoices', (select count(*) from public.platform_invoices i where i.status = 'issued' and i.due_date < public.platform_today()),
    'open_tickets', (select count(*) from public.support_tickets t where t.status not in ('resolved','closed')),
    'currency', 'TZS') into _out
  from o;
  return _out;
end $fn$;

create function public.platform_org_list() returns jsonb
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.platform_guard();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', o.id, 'name', o.name, 'is_demo', o.is_demo, 'status', o.status, 'suspended_reason', o.suspended_reason,
      'created_at', o.created_at, 'station_limit', o.station_limit,
      'stations', (select count(*) from public.stations s where s.organization_id = o.id),
      'active_stations', (select count(*) from public.stations s where s.organization_id = o.id and s.status = 'active'),
      'people', (select count(*) from public.organization_members m where m.organization_id = o.id and m.status = 'active'),
      'plan_key', p.key, 'plan_name', p.name, 'price', p.price_per_station_monthly::text,
      'subscription_status', sub.status, 'trial_ends_at', sub.trial_ends_at, 'current_period_end', sub.current_period_end,
      'owners', (select coalesce(string_agg(distinct pr.email, ', '), '') from public.member_roles mr
                   join public.roles r on r.id = mr.role_id and r.key = 'organization_owner'
                   join public.organization_members m on m.id = mr.member_id
                   join public.profiles pr on pr.id = m.user_id where mr.organization_id = o.id),
      'pending_invitations', (select count(*) from public.invitations i where i.organization_id = o.id and i.accepted_at is null and i.revoked_at is null and i.expires_at > now()),
      'outstanding', (select round(coalesce(sum(i.amount - coalesce((select sum(pm.amount) from public.platform_payments pm where pm.invoice_id = i.id), 0)), 0), 2)::text
                        from public.platform_invoices i where i.organization_id = o.id and i.status = 'issued')
    ) order by o.is_demo, o.created_at desc)
    from public.organizations o
    left join public.subscriptions sub on sub.organization_id = o.id
    left join public.subscription_plans p on p.id = sub.plan_id), '[]'::jsonb);
end $fn$;

create function public.platform_org_detail(_org uuid) returns jsonb
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.platform_guard();
  if not exists (select 1 from public.organizations where id = _org) then raise exception 'Organization not found'; end if;
  return jsonb_build_object(
    'entities', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name) order by e.created_at), '[]'::jsonb) from public.legal_entities e where e.organization_id = _org),
    'stations', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'code', s.code, 'name', s.name, 'region', s.region, 'status', s.status,
                   'entity', (select e.name from public.legal_entities e where e.id = s.legal_entity_id)) order by s.code), '[]'::jsonb)
                   from public.stations s where s.organization_id = _org),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name, 'email', p.email, 'status', m.status, 'suspended', p.is_suspended,
                 'roles', (select coalesce(string_agg(distinct r.name, ', '), '') from public.member_roles mr join public.roles r on r.id = mr.role_id where mr.member_id = m.id)) order by p.email), '[]'::jsonb)
                 from public.organization_members m join public.profiles p on p.id = m.user_id where m.organization_id = _org),
    'invitations', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'email', i.email, 'role', r.name, 'expires_at', i.expires_at, 'expired', i.expires_at <= now()) order by i.created_at desc), '[]'::jsonb)
                      from public.invitations i join public.roles r on r.id = i.role_id
                      where i.organization_id = _org and i.accepted_at is null and i.revoked_at is null));
end $fn$;

create function public.platform_create_organization(_name text, _legal_entity_name text, _plan_key text, _trial_days integer, _station_limit integer, _owner_email text)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare _org uuid; _plan uuid; _clean text := btrim(coalesce(_name, '')); _mail text := lower(btrim(coalesce(_owner_email, '')));
        _days integer := coalesce(_trial_days, 0); _token text;
begin
  perform public.platform_guard();
  if length(_clean) < 2 or length(_clean) > 120 then raise exception 'Enter an organization name between 2 and 120 characters'; end if;
  if exists (select 1 from public.organizations where lower(name) = lower(_clean)) then raise exception 'An organization with this name already exists'; end if;
  if _mail !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(_mail) > 255 then raise exception 'Enter a valid email address for the owner'; end if;
  select id into _plan from public.subscription_plans where key = _plan_key and is_active;
  if _plan is null then raise exception 'Unknown plan'; end if;
  if _days < 0 or _days > 365 then raise exception 'The trial can last from 0 to 365 days'; end if;
  if _station_limit is not null and (_station_limit < 1 or _station_limit > 10000) then raise exception 'The station limit must be between 1 and 10000'; end if;
  insert into public.organizations (name, station_limit) values (_clean, _station_limit) returning id into _org;
  insert into public.legal_entities (organization_id, name) values (_org, coalesce(nullif(btrim(_legal_entity_name), ''), _clean));
  insert into public.fuel_products (organization_id, code, name) values (_org, 'PMS', 'Petrol'), (_org, 'AGO', 'Diesel'), (_org, 'IK', 'Kerosene');
  insert into public.subscriptions (organization_id, plan_id, status, trial_ends_at)
  values (_org, _plan, case when _days > 0 then 'trial' else 'active' end, case when _days > 0 then now() + make_interval(days => _days) end);
  _token := public.platform_new_invitation(_org, _mail);
  return jsonb_build_object('organization_id', _org, 'invite_token', _token);
end $fn$;

create function public.platform_invite_owner(_org uuid, _email text) returns text
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.platform_guard();
  perform public.platform_org(_org);
  return public.platform_new_invitation(_org, lower(btrim(coalesce(_email, ''))));
end $fn$;

create function public.platform_revoke_invitation(_id uuid) returns void
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.platform_guard();
  update public.invitations set revoked_at = now() where id = _id and accepted_at is null and revoked_at is null;
  if not found then raise exception 'This invitation is no longer pending'; end if;
end $fn$;

create function public.platform_add_station(_org uuid, _entity uuid, _code text, _name text, _region text) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare _ent uuid := _entity; _c text := upper(btrim(coalesce(_code, ''))); _n text := btrim(coalesce(_name, '')); _id uuid;
begin
  perform public.platform_guard();
  perform public.platform_org(_org);
  if _ent is null then
    if (select count(*) from public.legal_entities where organization_id = _org) <> 1 then raise exception 'Choose the legal entity for this station'; end if;
    select id into _ent from public.legal_entities where organization_id = _org;
  elsif not exists (select 1 from public.legal_entities where id = _ent and organization_id = _org) then
    raise exception 'Unknown legal entity';
  end if;
  if length(_c) < 1 or length(_c) > 20 then raise exception 'Enter a station code of up to 20 characters'; end if;
  if length(_n) < 2 or length(_n) > 120 then raise exception 'Enter a station name between 2 and 120 characters'; end if;
  if exists (select 1 from public.stations where organization_id = _org and upper(code) = _c) then raise exception 'A station with this code already exists'; end if;
  insert into public.stations (organization_id, legal_entity_id, code, name, region)
  values (_org, _ent, _c, _n, nullif(btrim(coalesce(_region, '')), '')) returning id into _id;
  return _id;
end $fn$;

create function public.platform_set_org_status(_org uuid, _status text, _reason text) returns void
language plpgsql security definer set search_path = public as $fn$
declare _r text := btrim(coalesce(_reason, ''));
begin
  perform public.platform_guard();
  perform public.platform_org(_org);
  if _status not in ('active', 'suspended') then raise exception 'Unknown status'; end if;
  if _status = 'suspended' and length(_r) < 3 then raise exception 'Give the reason for suspending this organization'; end if;
  perform set_config('app.audit_reason', _r, true);
  update public.organizations
     set status = _status,
         suspended_at = case when _status = 'suspended' then now() end,
         suspended_reason = case when _status = 'suspended' then _r end
   where id = _org;
end $fn$;

create function public.platform_set_subscription(_org uuid, _plan_key text, _status text, _trial_ends date, _period_end date, _station_limit integer) returns void
language plpgsql security definer set search_path = public as $fn$
declare _plan uuid; _n bigint;
begin
  perform public.platform_guard();
  perform public.platform_org(_org);
  select id into _plan from public.subscription_plans where key = _plan_key;
  if _plan is null then raise exception 'Unknown plan'; end if;
  if _status not in ('trial','active','grace','expired','cancelled') then raise exception 'Unknown subscription status'; end if;
  if _status = 'trial' and _trial_ends is null then raise exception 'Enter the date the trial ends'; end if;
  if _station_limit is not null then
    if _station_limit < 1 or _station_limit > 10000 then raise exception 'The station limit must be between 1 and 10000'; end if;
    select count(*) into _n from public.stations where organization_id = _org;
    if _n > _station_limit then raise exception 'This organization already has % stations', _n; end if;
  end if;
  insert into public.subscriptions (organization_id, plan_id, status, trial_ends_at, current_period_end)
  values (_org, _plan, _status, ((_trial_ends + 1)::timestamp at time zone 'Africa/Dar_es_Salaam'), ((_period_end + 1)::timestamp at time zone 'Africa/Dar_es_Salaam'))
  on conflict (organization_id) do update set plan_id = excluded.plan_id, status = excluded.status,
     trial_ends_at = excluded.trial_ends_at, current_period_end = excluded.current_period_end;
  update public.organizations set station_limit = _station_limit where id = _org and station_limit is distinct from _station_limit;
end $fn$;

-- ============ 5. GOFUEL INVOICES AND PAYMENTS ============
create function public.platform_issue_invoice(_org uuid, _period_start date, _period_end date, _station_count integer, _unit_price numeric, _due_date date, _note text default null) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare _plan text; _id uuid; _no text;
begin
  perform public.platform_guard();
  perform public.platform_org(_org);
  if _period_start is null or _period_end is null or _period_end < _period_start then raise exception 'Enter the period this invoice covers'; end if;
  if coalesce(_station_count, 0) < 1 then raise exception 'Enter the number of stations billed'; end if;
  if _unit_price is null or _unit_price < 0 then raise exception 'Enter the price per station'; end if;
  if _due_date is null or _due_date < _period_start then raise exception 'Enter a due date on or after the start of the period'; end if;
  if exists (select 1 from public.platform_invoices i where i.organization_id = _org and i.status <> 'void'
               and i.period_start <= _period_end and i.period_end >= _period_start) then
    raise exception 'An invoice already covers part of this period';
  end if;
  select p.name into _plan from public.subscriptions s join public.subscription_plans p on p.id = s.plan_id where s.organization_id = _org;
  _no := 'GF-' || to_char(public.platform_today(), 'YYYY') || '-' || lpad(nextval('public.platform_invoice_seq')::text, 5, '0');
  insert into public.platform_invoices (organization_id, invoice_no, period_start, period_end, plan_name, station_count, unit_price, amount, due_date, note, issued_by)
  values (_org, _no, _period_start, _period_end, coalesce(_plan, ''), _station_count, round(_unit_price, 2), round(_station_count * round(_unit_price, 2), 2), _due_date,
          nullif(btrim(coalesce(_note, '')), ''), auth.uid())
  returning id into _id;
  return _id;
end $fn$;

create function public.platform_record_payment(_invoice uuid, _amount numeric, _paid_on date, _method text, _reference text) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare i public.platform_invoices; _paid numeric; _id uuid; _ref text := btrim(coalesce(_reference, ''));
begin
  perform public.platform_guard();
  select * into i from public.platform_invoices where id = _invoice for update;
  if not found then raise exception 'Invoice not found'; end if;
  if i.status = 'void' then raise exception 'This invoice was cancelled'; end if;
  if i.status = 'paid' then raise exception 'This invoice is already paid in full'; end if;
  if _amount is null or _amount <= 0 then raise exception 'Enter the amount received'; end if;
  if _paid_on is null or _paid_on > public.platform_today() then raise exception 'The payment date cannot be in the future'; end if;
  if _method not in ('bank_transfer','cheque','mobile_money','cash') then raise exception 'Choose how the payment was made'; end if;
  if length(_ref) < 2 then raise exception 'Enter the payment reference'; end if;
  if exists (select 1 from public.platform_payments where invoice_id = _invoice and lower(reference) = lower(_ref)) then
    raise exception 'A payment with this reference is already recorded on this invoice';
  end if;
  select coalesce(sum(amount), 0) into _paid from public.platform_payments where invoice_id = _invoice;
  if round(_amount, 2) > i.amount - _paid then raise exception 'This is more than the amount still owed (%)', (i.amount - _paid)::text; end if;
  insert into public.platform_payments (invoice_id, organization_id, amount, paid_on, method, reference, recorded_by)
  values (_invoice, i.organization_id, round(_amount, 2), _paid_on, _method, _ref, auth.uid()) returning id into _id;
  if _paid + round(_amount, 2) = i.amount then update public.platform_invoices set status = 'paid' where id = _invoice; end if;
  return _id;
end $fn$;

create function public.platform_void_invoice(_invoice uuid, _reason text) returns void
language plpgsql security definer set search_path = public as $fn$
declare i public.platform_invoices; _r text := btrim(coalesce(_reason, ''));
begin
  perform public.platform_guard();
  select * into i from public.platform_invoices where id = _invoice for update;
  if not found then raise exception 'Invoice not found'; end if;
  if i.status = 'void' then raise exception 'This invoice was already cancelled'; end if;
  if exists (select 1 from public.platform_payments where invoice_id = _invoice) then raise exception 'This invoice has payments recorded and cannot be cancelled'; end if;
  if length(_r) < 3 then raise exception 'Give the reason for cancelling this invoice'; end if;
  perform set_config('app.audit_reason', _r, true);
  update public.platform_invoices set status = 'void', voided_at = now(), voided_by = auth.uid(), void_reason = _r where id = _invoice;
end $fn$;

create function public.platform_invoices_list() returns jsonb
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.platform_guard();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', i.id, 'invoice_no', i.invoice_no, 'organization_id', i.organization_id, 'organization', o.name,
      'period_start', i.period_start, 'period_end', i.period_end, 'plan_name', i.plan_name, 'station_count', i.station_count,
      'unit_price', i.unit_price::text, 'amount', i.amount::text, 'paid', q.paid::text, 'outstanding', (i.amount - q.paid)::text,
      'currency', i.currency_code, 'due_date', i.due_date, 'status', i.status, 'note', i.note, 'void_reason', i.void_reason,
      'overdue', i.status = 'issued' and i.due_date < public.platform_today(), 'created_at', i.created_at,
      'payments', (select coalesce(jsonb_agg(jsonb_build_object('id', pm.id, 'paid_on', pm.paid_on, 'amount', pm.amount::text, 'method', pm.method, 'reference', pm.reference) order by pm.paid_on, pm.created_at), '[]'::jsonb)
                     from public.platform_payments pm where pm.invoice_id = i.id)
    ) order by i.created_at desc)
    from public.platform_invoices i
    join public.organizations o on o.id = i.organization_id
    cross join lateral (select coalesce(sum(pm.amount), 0)::numeric(18,2) as paid from public.platform_payments pm where pm.invoice_id = i.id) q), '[]'::jsonb);
end $fn$;

-- ============ 6. USAGE ============
create function public.platform_usage() returns jsonb
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.platform_guard();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', o.id, 'name', o.name,
      'stations', (select count(*) from public.stations s where s.organization_id = o.id),
      'people', (select count(*) from public.organization_members m where m.organization_id = o.id and m.status = 'active'),
      'shifts', (select count(*) from public.shifts s where s.organization_id = o.id),
      'journals', (select count(*) from public.journal_entries j where j.organization_id = o.id),
      'evidence_files', (select count(*) from public.evidence_files f where f.organization_id = o.id),
      'evidence_bytes', (select coalesce(sum(f.size_bytes), 0) from public.evidence_files f where f.organization_id = o.id),
      'changes_30d', (select count(*) from public.audit_logs a where a.organization_id = o.id and a.created_at > now() - interval '30 days'),
      'last_activity', (select max(a.created_at) from public.audit_logs a where a.organization_id = o.id)
    ) order by o.name)
    from public.organizations o where not o.is_demo), '[]'::jsonb);
end $fn$;

-- ============ 7. SUPPORT ============
create function public.raise_support_ticket(_org uuid, _subject text, _description text) returns text
language plpgsql security definer set search_path = public as $fn$
declare _s text := btrim(coalesce(_subject, '')); _d text := btrim(coalesce(_description, '')); _no text; p public.profiles;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if _org is null or _org not in (select public.user_org_ids()) then raise exception 'You are not a member of this organization'; end if;
  if exists (select 1 from public.organizations where id = _org and is_demo) then raise exception 'Support requests cannot be sent from the demonstration organization'; end if;
  if length(_s) < 3 or length(_s) > 160 then raise exception 'Enter a subject of 3 to 160 characters'; end if;
  if length(_d) < 1 or length(_d) > 4000 then raise exception 'Describe the problem in up to 4000 characters'; end if;
  if (select count(*) from public.support_tickets where raised_by = auth.uid() and created_at > now() - interval '1 day') >= 10 then
    raise exception 'You have sent several requests today. Please wait for a reply.';
  end if;
  select * into p from public.profiles where id = auth.uid();
  _no := 'ST-' || lpad(nextval('public.support_ticket_seq')::text, 6, '0');
  insert into public.support_tickets (ticket_no, organization_id, raised_by, contact_name, contact_email, subject, description, source)
  values (_no, _org, auth.uid(), p.full_name, p.email, _s, _d, 'customer');
  return _no;
end $fn$;

create function public.my_support_tickets(_org uuid) returns jsonb
language plpgsql security definer set search_path = public as $fn$
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('ticket_no', t.ticket_no, 'subject', t.subject, 'status', t.status, 'created_at', t.created_at,
      'replies', (select coalesce(jsonb_agg(jsonb_build_object('body', n.body, 'created_at', n.created_at) order by n.created_at), '[]'::jsonb)
                    from public.support_ticket_notes n where n.ticket_id = t.id and n.visible_to_customer)) order by t.created_at desc)
    from public.support_tickets t where t.raised_by = auth.uid() and t.organization_id = _org), '[]'::jsonb);
end $fn$;

create function public.platform_tickets() returns jsonb
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.platform_guard();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', t.id, 'ticket_no', t.ticket_no, 'organization', o.name, 'contact_name', t.contact_name, 'contact_email', t.contact_email,
      'subject', t.subject, 'description', t.description, 'priority', t.priority, 'status', t.status, 'source', t.source,
      'assigned_to', (select p.email from public.profiles p where p.id = t.assigned_to),
      'created_at', t.created_at, 'updated_at', t.updated_at,
      'notes', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'body', n.body, 'visible', n.visible_to_customer, 'created_at', n.created_at,
                  'author', (select p.email from public.profiles p where p.id = n.author_id)) order by n.created_at), '[]'::jsonb)
                  from public.support_ticket_notes n where n.ticket_id = t.id)
    ) order by (t.status in ('resolved','closed')), t.created_at desc)
    from (select * from public.support_tickets order by created_at desc limit 300) t
    left join public.organizations o on o.id = t.organization_id), '[]'::jsonb);
end $fn$;

create function public.platform_create_ticket(_org uuid, _contact_name text, _contact_email text, _subject text, _description text, _priority text) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare _s text := btrim(coalesce(_subject, '')); _d text := btrim(coalesce(_description, '')); _id uuid;
begin
  perform public.platform_guard();
  if _org is not null and not exists (select 1 from public.organizations where id = _org) then raise exception 'Organization not found'; end if;
  if length(_s) < 3 or length(_s) > 160 then raise exception 'Enter a subject of 3 to 160 characters'; end if;
  if length(_d) < 1 or length(_d) > 4000 then raise exception 'Describe the problem in up to 4000 characters'; end if;
  if coalesce(_priority, 'normal') not in ('low','normal','high','urgent') then raise exception 'Unknown priority'; end if;
  insert into public.support_tickets (ticket_no, organization_id, contact_name, contact_email, subject, description, priority, source, assigned_to)
  values ('ST-' || lpad(nextval('public.support_ticket_seq')::text, 6, '0'), _org, btrim(coalesce(_contact_name, '')), lower(btrim(coalesce(_contact_email, ''))),
          _s, _d, coalesce(_priority, 'normal'), 'platform', auth.uid())
  returning id into _id;
  return _id;
end $fn$;

create function public.platform_update_ticket(_ticket uuid, _status text, _priority text, _assign_to_me boolean) returns void
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.platform_guard();
  if _status not in ('open','in_progress','waiting_customer','resolved','closed') then raise exception 'Unknown status'; end if;
  if _priority not in ('low','normal','high','urgent') then raise exception 'Unknown priority'; end if;
  update public.support_tickets
     set status = _status, priority = _priority,
         assigned_to = case when coalesce(_assign_to_me, false) then auth.uid() else assigned_to end,
         resolved_at = case when _status in ('resolved','closed') then coalesce(resolved_at, now()) end,
         updated_at = now()
   where id = _ticket;
  if not found then raise exception 'Request not found'; end if;
end $fn$;

create function public.platform_add_ticket_note(_ticket uuid, _body text, _visible boolean) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare _b text := btrim(coalesce(_body, '')); _id uuid;
begin
  perform public.platform_guard();
  if not exists (select 1 from public.support_tickets where id = _ticket) then raise exception 'Request not found'; end if;
  if length(_b) < 1 or length(_b) > 4000 then raise exception 'Write the note in up to 4000 characters'; end if;
  insert into public.support_ticket_notes (ticket_id, author_id, visible_to_customer, body) values (_ticket, auth.uid(), coalesce(_visible, false), _b) returning id into _id;
  update public.support_tickets set updated_at = now() where id = _ticket;
  return _id;
end $fn$;

create function public.platform_users(_search text) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare _raw text := lower(btrim(coalesce(_search, ''))); _q text;
begin
  perform public.platform_guard();
  if length(_raw) < 2 then raise exception 'Type at least 2 characters to search'; end if;
  _q := '%' || replace(replace(replace(_raw, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  return coalesce((
    select jsonb_agg(row_to_json(x)::jsonb) from (
      select p.id, p.email, p.full_name, p.phone, p.email_verified, p.is_suspended, p.created_at,
             exists (select 1 from public.platform_admin_grants g where lower(g.email) = lower(p.email)) as on_team,
             (select coalesce(jsonb_agg(jsonb_build_object('organization', o.name, 'status', m.status,
                'roles', (select coalesce(string_agg(distinct r.name, ', '), '') from public.member_roles mr join public.roles r on r.id = mr.role_id where mr.member_id = m.id)) order by o.name), '[]'::jsonb)
                from public.organization_members m join public.organizations o on o.id = m.organization_id where m.user_id = p.id) as memberships
      from public.profiles p
      where lower(p.email) like _q or lower(p.full_name) like _q or lower(coalesce(p.phone, '')) like _q
      order by p.email limit 50) x), '[]'::jsonb);
end $fn$;

create function public.platform_set_user_suspended(_user uuid, _suspended boolean, _reason text) returns void
language plpgsql security definer set search_path = public as $fn$
declare p public.profiles; _r text := btrim(coalesce(_reason, ''));
begin
  perform public.platform_guard();
  if _user = auth.uid() then raise exception 'You cannot suspend your own account'; end if;
  select * into p from public.profiles where id = _user;
  if not found then raise exception 'Person not found'; end if;
  if exists (select 1 from public.platform_admin_grants g where lower(g.email) = lower(p.email)) then raise exception 'Remove this person from the Super Admin team first'; end if;
  if length(_r) < 3 then raise exception 'Give the reason'; end if;
  if p.is_suspended = coalesce(_suspended, false) then return; end if;
  update public.profiles set is_suspended = coalesce(_suspended, false) where id = _user;
  insert into public.audit_logs (actor_id, action, table_name, record_id, old_value, new_value, reason, source)
  values (auth.uid(), 'update', 'platform_people', _user::text, jsonb_build_object('email', p.email, 'is_suspended', p.is_suspended),
          jsonb_build_object('email', p.email, 'is_suspended', coalesce(_suspended, false)), _r, 'platform');
end $fn$;

-- ============ 8. PUBLISHED PRICE CAPS ============
create function public.platform_save_price_cap(_region text, _product text, _price numeric, _from date, _source text) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare _rg text := btrim(coalesce(_region, '')); _src text := btrim(coalesce(_source, '')); _id uuid;
begin
  perform public.platform_guard();
  if length(_rg) < 2 or length(_rg) > 80 then raise exception 'Enter the region'; end if;
  if _product not in ('PMS','AGO','IK') then raise exception 'Choose the product'; end if;
  if _price is null or _price <= 0 then raise exception 'Enter the maximum price per litre'; end if;
  if _from is null then raise exception 'Enter the date the price starts'; end if;
  if length(_src) < 3 then raise exception 'Enter where this price was published'; end if;
  if exists (select 1 from public.platform_price_caps c where c.withdrawn_at is null and c.country_code = 'TZ' and lower(c.region) = lower(_rg)
               and c.product_code = _product and c.effective_from >= _from) then
    raise exception 'A cap from the same or a later date already exists for this region and product';
  end if;
  update public.platform_price_caps c set effective_to = _from - 1
   where c.withdrawn_at is null and c.country_code = 'TZ' and lower(c.region) = lower(_rg) and c.product_code = _product
     and (c.effective_to is null or c.effective_to >= _from);
  insert into public.platform_price_caps (region, product_code, cap_price, effective_from, source_reference, entered_by)
  values (_rg, _product, round(_price, 2), _from, _src, auth.uid()) returning id into _id;
  return _id;
end $fn$;

create function public.platform_withdraw_price_cap(_id uuid, _reason text) returns void
language plpgsql security definer set search_path = public as $fn$
declare _r text := btrim(coalesce(_reason, ''));
begin
  perform public.platform_guard();
  if length(_r) < 3 then raise exception 'Give the reason for withdrawing this price'; end if;
  perform set_config('app.audit_reason', _r, true);
  update public.platform_price_caps set withdrawn_at = now(), withdrawn_by = auth.uid(), withdrawn_reason = _r where id = _id and withdrawn_at is null;
  if not found then raise exception 'This price was not found or is already withdrawn'; end if;
end $fn$;

create function public.platform_price_caps_list() returns jsonb
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.platform_guard();
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', c.id, 'region', c.region, 'product_code', c.product_code, 'cap_price', c.cap_price::text, 'currency', c.currency_code,
      'effective_from', c.effective_from, 'effective_to', c.effective_to, 'source_reference', c.source_reference,
      'withdrawn', c.withdrawn_at is not null, 'withdrawn_reason', c.withdrawn_reason,
      'current', c.withdrawn_at is null and c.effective_from <= public.platform_today() and (c.effective_to is null or c.effective_to >= public.platform_today()))
      order by c.region, c.product_code, c.effective_from desc)
    from public.platform_price_caps c), '[]'::jsonb);
end $fn$;

-- ============ 9. SYSTEM FIGURES ============
create function public.platform_health() returns jsonb
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.platform_guard();
  return jsonb_build_object(
    'checked_at', now(),
    'database_bytes', pg_database_size(current_database()),
    'tables', (select count(*) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'),
    'organizations', (select count(*) from public.organizations),
    'stations', (select count(*) from public.stations),
    'people', (select count(*) from public.profiles),
    'people_suspended', (select count(*) from public.profiles where is_suspended),
    'people_unconfirmed', (select count(*) from public.profiles where not email_verified),
    'signups_7d', (select count(*) from public.profiles where created_at > now() - interval '7 days'),
    'invitations_pending', (select count(*) from public.invitations where accepted_at is null and revoked_at is null and expires_at > now()),
    'invitations_expired', (select count(*) from public.invitations where accepted_at is null and revoked_at is null and expires_at <= now()),
    'journals', (select count(*) from public.journal_entries),
    'audit_entries', (select count(*) from public.audit_logs),
    'audit_entries_24h', (select count(*) from public.audit_logs where created_at > now() - interval '1 day'),
    'evidence_files', (select count(*) from public.evidence_files),
    'evidence_bytes', (select coalesce(sum(size_bytes), 0) from public.evidence_files),
    'posting_queue', (select coalesce(jsonb_object_agg(q.status, q.n), '{}'::jsonb) from (select status, count(*) n from public.pending_posting_events group by status) q),
    'shifts', (select coalesce(jsonb_object_agg(q.status, q.n), '{}'::jsonb) from (select status, count(*) n from public.shifts group by status) q),
    'cases', (select coalesce(jsonb_object_agg(q.status, q.n), '{}'::jsonb) from (select status, count(*) n from public.discrepancy_cases group by status) q),
    'suspended_people', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'email', p.email, 'name', p.full_name) order by p.email), '[]'::jsonb)
                           from (select * from public.profiles where is_suspended order by email limit 50) p));
end $fn$;

-- ============ 10. SUPER ADMIN TEAM ============
create function public.platform_admin_list() returns jsonb
language plpgsql security definer set search_path = public as $fn$
begin
  perform public.platform_guard();
  return coalesce((
    select jsonb_agg(jsonb_build_object('email', g.email, 'added_at', g.created_at, 'name', p.full_name,
      'active', p.id is not null and p.email_verified and not p.is_suspended and exists (select 1 from public.platform_admins a where a.user_id = p.id),
      'is_self', p.id is not null and p.id = auth.uid()) order by g.created_at)
    from public.platform_admin_grants g left join public.profiles p on lower(p.email) = lower(g.email)), '[]'::jsonb);
end $fn$;

create function public.platform_grant_admin(_email text) returns void
language plpgsql security definer set search_path = public as $fn$
declare _mail text := lower(btrim(coalesce(_email, '')));
begin
  perform public.platform_guard();
  if _mail !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(_mail) > 255 then raise exception 'Enter a valid email address'; end if;
  if exists (select 1 from public.platform_admin_grants where lower(email) = _mail) then raise exception 'This address is already on the team'; end if;
  insert into public.platform_admin_grants (email) values (_mail);
  insert into public.platform_admins (user_id)
  select p.id from public.profiles p where lower(p.email) = _mail and p.email_verified and not p.is_suspended
  on conflict do nothing;
end $fn$;

create function public.platform_revoke_admin(_email text, _reason text) returns void
language plpgsql security definer set search_path = public as $fn$
declare _mail text := lower(btrim(coalesce(_email, ''))); _r text := btrim(coalesce(_reason, ''));
begin
  perform public.platform_guard();
  if exists (select 1 from public.profiles p where p.id = auth.uid() and lower(p.email) = _mail) then raise exception 'You cannot remove yourself from the team'; end if;
  if not exists (select 1 from public.platform_admin_grants where lower(email) = _mail) then raise exception 'This address is not on the team'; end if;
  if length(_r) < 3 then raise exception 'Give the reason for removing this person'; end if;
  perform set_config('app.audit_reason', _r, true);
  delete from public.platform_admins a where a.user_id in (select p.id from public.profiles p where lower(p.email) = _mail);
  delete from public.platform_admin_grants g where lower(g.email) = _mail;
end $fn$;

-- ============ 11. WHO MAY CALL WHAT ============
revoke execute on function
  public.station_limit_guard(), public.platform_guard(), public.platform_org(uuid), public.platform_today(), public.platform_new_invitation(uuid, text),
  public.platform_overview(), public.platform_org_list(), public.platform_org_detail(uuid),
  public.platform_create_organization(text, text, text, integer, integer, text), public.platform_invite_owner(uuid, text), public.platform_revoke_invitation(uuid),
  public.platform_add_station(uuid, uuid, text, text, text), public.platform_set_org_status(uuid, text, text),
  public.platform_set_subscription(uuid, text, text, date, date, integer),
  public.platform_issue_invoice(uuid, date, date, integer, numeric, date, text), public.platform_record_payment(uuid, numeric, date, text, text),
  public.platform_void_invoice(uuid, text), public.platform_invoices_list(), public.platform_usage(),
  public.raise_support_ticket(uuid, text, text), public.my_support_tickets(uuid), public.platform_tickets(),
  public.platform_create_ticket(uuid, text, text, text, text, text), public.platform_update_ticket(uuid, text, text, boolean),
  public.platform_add_ticket_note(uuid, text, boolean), public.platform_users(text), public.platform_set_user_suspended(uuid, boolean, text),
  public.platform_save_price_cap(text, text, numeric, date, text), public.platform_withdraw_price_cap(uuid, text), public.platform_price_caps_list(),
  public.platform_health(), public.platform_admin_list(), public.platform_grant_admin(text), public.platform_revoke_admin(text, text)
from public, anon, authenticated;

grant execute on function
  public.platform_overview(), public.platform_org_list(), public.platform_org_detail(uuid),
  public.platform_create_organization(text, text, text, integer, integer, text), public.platform_invite_owner(uuid, text), public.platform_revoke_invitation(uuid),
  public.platform_add_station(uuid, uuid, text, text, text), public.platform_set_org_status(uuid, text, text),
  public.platform_set_subscription(uuid, text, text, date, date, integer),
  public.platform_issue_invoice(uuid, date, date, integer, numeric, date, text), public.platform_record_payment(uuid, numeric, date, text, text),
  public.platform_void_invoice(uuid, text), public.platform_invoices_list(), public.platform_usage(),
  public.raise_support_ticket(uuid, text, text), public.my_support_tickets(uuid), public.platform_tickets(),
  public.platform_create_ticket(uuid, text, text, text, text, text), public.platform_update_ticket(uuid, text, text, boolean),
  public.platform_add_ticket_note(uuid, text, boolean), public.platform_users(text), public.platform_set_user_suspended(uuid, boolean, text),
  public.platform_save_price_cap(text, text, numeric, date, text), public.platform_withdraw_price_cap(uuid, text), public.platform_price_caps_list(),
  public.platform_health(), public.platform_admin_list(), public.platform_grant_admin(text), public.platform_revoke_admin(text, text)
to authenticated, service_role;
