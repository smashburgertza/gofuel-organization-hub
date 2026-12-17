-- Phase 2 (1 of 5): fuel infrastructure — access helpers, tanks, calibration charts, pumps, nozzles, meter events,
-- prices, regulatory schedules, station operating settings, approvals and evidence metadata.
-- Every table: row-level security, read-only grant; all writes go through checked functions.

-- ============ ACCESS HELPERS ============
-- The acting person. A direct database session (no API identity) may act for the demonstration organization only,
-- when it explicitly declares a seed actor; an API caller can never reach that branch.
create function public.ops_actor() returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(auth.uid(),
    case when nullif(current_setting('request.jwt.claims', true), '') is null
          and current_setting('app.seed_mode', true) = 'demo'
         then nullif(current_setting('app.seed_actor', true), '')::uuid end)
$$;

create function public.perm_any_station_ids(_perms text[]) returns setof uuid
language sql stable security definer set search_path = public as $$
  select s.id from public.stations s
  where exists (
    select 1 from public.member_roles mr
    join public.organization_members m on m.id = mr.member_id
    join public.profiles p on p.id = m.user_id
    join public.role_permissions rp on rp.role_id = mr.role_id
    where m.user_id = auth.uid() and m.status = 'active' and not p.is_suspended
      and rp.permission_key = any(_perms) and mr.organization_id = s.organization_id
      and ((mr.legal_entity_id is null and mr.station_id is null)
        or (mr.station_id is null and mr.legal_entity_id = s.legal_entity_id)
        or mr.station_id = s.id))
$$;

-- Resolves a station and checks that the caller holds one of the permissions for it. Never trusts caller-supplied
-- organization or legal entity ids: they are read from the station itself.
create function public.ops_station(_station uuid, _perms text[]) returns public.stations
language plpgsql stable security definer set search_path = public as $$
declare s public.stations; ok boolean := false; p text;
begin
  if public.ops_actor() is null then raise exception 'Not signed in'; end if;
  select * into s from public.stations where id = _station;
  if found then
    if auth.uid() is not null then
      foreach p in array _perms loop
        ok := ok or public.has_permission(s.organization_id, p, s.legal_entity_id, s.id);
      end loop;
    else
      ok := exists (select 1 from public.organizations o where o.id = s.organization_id and o.is_demo);
    end if;
  end if;
  if not ok then raise exception 'You do not have access to this station'; end if;
  return s;
end $$;

create function public.ops_immutable() returns trigger language plpgsql set search_path = public as $$
begin raise exception '% is append-only', tg_table_name; end $$;

-- ============ PRODUCTS (existing table) ============
alter table public.fuel_products add column if not exists updated_at timestamptz not null default now();
alter table public.fuel_products add column if not exists row_version integer not null default 1;
create trigger audit_fuel_products after insert or update or delete on public.fuel_products for each row execute function public.audit_row();

create function public.save_fuel_product(_org uuid, _id uuid, _code text, _name text, _is_active boolean default true) returns uuid
language plpgsql security definer set search_path = public as $$
declare _out uuid; _c text := upper(btrim(_code)); _n text := btrim(_name);
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if not public.has_permission(_org, 'inventory.configure') then raise exception 'You are not allowed to manage fuel products'; end if;
  if _c is null or _c !~ '^[A-Z0-9_-]{2,12}$' then raise exception 'Enter a product code of 2 to 12 letters or digits'; end if;
  if _n is null or length(_n) < 2 or length(_n) > 80 then raise exception 'Enter the product name'; end if;
  if _id is null then
    if exists (select 1 from public.fuel_products where organization_id = _org and code = _c) then raise exception 'A product with this code already exists'; end if;
    insert into public.fuel_products (organization_id, code, name, is_active) values (_org, _c, _n, coalesce(_is_active, true)) returning id into _out;
  else
    update public.fuel_products set name = _n, is_active = coalesce(_is_active, true), updated_at = now(), row_version = row_version + 1
     where id = _id and organization_id = _org returning id into _out;
    if _out is null then raise exception 'Product not found'; end if;
  end if;
  return _out;
end $$;

-- ============ STATION SETTINGS, SHIFT TEMPLATES ============
create table public.station_settings (
  station_id uuid primary key,
  organization_id uuid not null, legal_entity_id uuid not null,
  business_day_start time not null default '00:00',
  is_24_hours boolean not null default false,
  standard_float numeric(20,2) not null default 0 check (standard_float >= 0),
  fuel_variance_abs_litres numeric(14,3) not null default 0 check (fuel_variance_abs_litres >= 0),
  fuel_variance_pct numeric(7,4) not null default 0 check (fuel_variance_pct >= 0),
  cash_variance_abs numeric(20,2) not null default 0 check (cash_variance_abs >= 0),
  sales_gap_abs numeric(20,2) not null default 0 check (sales_gap_abs >= 0),
  delivery_variance_abs_litres numeric(14,3) not null default 0 check (delivery_variance_abs_litres >= 0),
  critical_multiplier numeric(7,2) not null default 5 check (critical_multiplier >= 1),
  case_response_hours integer not null default 48 check (case_response_hours between 1 and 720),
  late_report_hours integer not null default 12 check (late_report_hours between 0 and 168),
  negative_stock_policy text not null default 'block' check (negative_stock_policy in ('block', 'exception')),
  row_version integer not null default 1,
  updated_by uuid, updated_at timestamptz not null default now(),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create table public.shift_templates (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  name text not null check (length(btrim(name)) between 1 and 60),
  start_time time not null, end_time time not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (station_id, name),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);

create function public.ops_business_date(_station uuid, _at timestamptz) returns date
language sql stable security definer set search_path = public as $$
  select ((_at at time zone o.timezone) - coalesce((select st.business_day_start from public.station_settings st where st.station_id = s.id), time '00:00'))::date
  from public.stations s join public.organizations o on o.id = s.organization_id where s.id = _station
$$;

-- ============ TANKS AND CALIBRATION ============
create table public.tanks (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  product_id uuid not null,
  code text not null check (length(btrim(code)) between 1 and 20),
  name text not null default '',
  capacity_litres numeric(14,3) not null check (capacity_litres > 0),
  safe_capacity_litres numeric(14,3) not null check (safe_capacity_litres > 0),
  min_reserve_litres numeric(14,3) not null default 0 check (min_reserve_litres >= 0),
  measurement_method text not null default 'manual_dip' check (measurement_method in ('manual_dip', 'volume_entry')),
  status text not null default 'active' check (status in ('active', 'inactive')),
  row_version integer not null default 1,
  created_by uuid, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (safe_capacity_litres <= capacity_litres and min_reserve_litres < safe_capacity_litres),
  unique (station_id, code), unique (station_id, id), unique (station_id, product_id, id),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict,
  foreign key (organization_id, product_id) references public.fuel_products (organization_id, id) on delete restrict
);
create index tanks_product_idx on public.tanks (product_id);

create table public.tank_calibration_charts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  tank_id uuid not null,
  version integer not null,
  status text not null default 'draft' check (status in ('draft', 'approved', 'superseded', 'rejected')),
  height_unit text not null default 'mm' check (height_unit = 'mm'),
  volume_unit text not null default 'L' check (volume_unit = 'L'),
  source_reference text not null check (length(btrim(source_reference)) > 0),
  notes text,
  created_by uuid not null, created_at timestamptz not null default now(),
  decided_by uuid, decided_at timestamptz, decision_reason text,
  unique (tank_id, version), unique (tank_id, id),
  foreign key (station_id, tank_id) references public.tanks (station_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create unique index tank_calibration_one_approved on public.tank_calibration_charts (tank_id) where status = 'approved';
create index tank_calibration_charts_station_idx on public.tank_calibration_charts (station_id);

create table public.tank_calibration_points (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, station_id uuid not null, chart_id uuid not null references public.tank_calibration_charts (id) on delete restrict,
  height_mm numeric(10,2) not null check (height_mm >= 0),
  volume_litres numeric(14,3) not null check (volume_litres >= 0),
  unique (chart_id, height_mm)
);
create index tank_calibration_points_station_idx on public.tank_calibration_points (station_id);
create trigger tank_calibration_points_immutable before update or delete on public.tank_calibration_points for each row execute function public.ops_immutable();

-- ============ PUMPS, NOZZLES, TANK SUPPLY ============
create table public.pumps (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  code text not null check (length(btrim(code)) between 1 and 20),
  name text not null default '', make_model text, serial_number text,
  status text not null default 'active' check (status in ('active', 'inactive')),
  row_version integer not null default 1,
  created_by uuid, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (station_id, code), unique (station_id, id),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create table public.nozzles (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  pump_id uuid not null, product_id uuid not null,
  code text not null check (length(btrim(code)) between 1 and 20),
  meter_identifier text,
  meter_decimals integer not null default 3 check (meter_decimals between 0 and 3),
  rollover_modulus numeric(14,3) check (rollover_modulus > 0),
  status text not null default 'active' check (status in ('active', 'inactive')),
  row_version integer not null default 1,
  created_by uuid, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (station_id, code), unique (station_id, id), unique (station_id, product_id, id),
  foreign key (station_id, pump_id) references public.pumps (station_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict,
  foreign key (organization_id, product_id) references public.fuel_products (organization_id, id) on delete restrict
);
create index nozzles_pump_idx on public.nozzles (pump_id);
create index nozzles_product_idx on public.nozzles (product_id);

-- Which tank feeds a nozzle, from when. The shared (station, product) keys make a nozzle–tank product mismatch impossible.
create table public.nozzle_tank_assignments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, station_id uuid not null, product_id uuid not null,
  nozzle_id uuid not null, tank_id uuid not null,
  allocation_pct numeric(7,4) not null default 100 check (allocation_pct > 0 and allocation_pct <= 100),
  effective_from timestamptz not null, effective_to timestamptz,
  created_by uuid, created_at timestamptz not null default now(),
  check (effective_to is null or effective_to > effective_from),
  foreign key (station_id, product_id, nozzle_id) references public.nozzles (station_id, product_id, id) on delete restrict,
  foreign key (station_id, product_id, tank_id) references public.tanks (station_id, product_id, id) on delete restrict
);
create unique index nozzle_tank_current on public.nozzle_tank_assignments (nozzle_id, tank_id) where effective_to is null;
create index nozzle_tank_assignments_station_idx on public.nozzle_tank_assignments (station_id);
create index nozzle_tank_assignments_tank_idx on public.nozzle_tank_assignments (tank_id);

create table public.meter_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  nozzle_id uuid not null,
  event_type text not null check (event_type in ('opening', 'rollover', 'reset', 'replacement', 'calibration')),
  occurred_at timestamptz not null,
  previous_reading numeric(14,3) check (previous_reading >= 0),
  new_reading numeric(14,3) not null check (new_reading >= 0),
  reason text not null check (length(btrim(reason)) > 0),
  reference text,
  provenance text not null default 'manager_reported' check (provenance in ('manager_reported', 'evidence_attached', 'independently_verified', 'hardware_sourced')),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_by uuid not null, created_at timestamptz not null default now(),
  decided_by uuid, decided_at timestamptz, decision_reason text,
  idempotency_key text not null,
  check (event_type = 'opening' or previous_reading is not null),
  unique (station_id, idempotency_key), unique (station_id, id),
  foreign key (station_id, nozzle_id) references public.nozzles (station_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index meter_events_nozzle_idx on public.meter_events (nozzle_id, occurred_at);

-- ============ PRICES ============
create table public.regulatory_price_schedules (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  product_id uuid not null,
  region text,
  cap_price numeric(14,2) not null check (cap_price > 0),
  effective_from date not null, effective_to date,
  source_reference text not null check (length(btrim(source_reference)) > 0),
  verification text not null default 'entered_manually_unverified' check (verification in ('entered_manually_unverified')),
  created_by uuid not null, created_at timestamptz not null default now(),
  check (effective_to is null or effective_to >= effective_from),
  unique (organization_id, id),
  foreign key (organization_id, product_id) references public.fuel_products (organization_id, id) on delete restrict
);
create index regulatory_price_schedules_org_idx on public.regulatory_price_schedules (organization_id, product_id, effective_from);

create table public.fuel_prices (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  product_id uuid not null,
  price_per_litre numeric(14,2) not null check (price_per_litre > 0),
  effective_from timestamptz not null, effective_to timestamptz,
  reason text not null check (length(btrim(reason)) > 0),
  source_reference text,
  regulatory_schedule_id uuid references public.regulatory_price_schedules (id) on delete restrict,
  compliance_status text not null default 'unverified' check (compliance_status in ('unverified', 'within_recorded_cap')),
  created_by uuid not null, created_at timestamptz not null default now(),
  check (effective_to is null or effective_to > effective_from),
  unique (station_id, product_id, effective_from), unique (station_id, id),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict,
  foreign key (organization_id, product_id) references public.fuel_products (organization_id, id) on delete restrict
);
create unique index fuel_prices_one_current on public.fuel_prices (station_id, product_id) where effective_to is null;

-- ============ APPROVALS AND EVIDENCE ============
create table public.approvals (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  subject_type text not null, subject_id uuid not null,
  action text not null check (action in ('requested', 'submitted', 'approved', 'rejected', 'correction_requested', 'reopen_requested', 'reopened', 'override')),
  actor_id uuid not null, reason text, created_at timestamptz not null default now(),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index approvals_subject_idx on public.approvals (subject_type, subject_id);
create index approvals_station_idx on public.approvals (station_id, created_at desc);
create trigger approvals_immutable before update or delete on public.approvals for each row execute function public.ops_immutable();

create table public.evidence_files (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  subject_type text not null check (subject_type in ('shift', 'delivery', 'transfer', 'adjustment', 'meter_event', 'case', 'calibration_chart', 'money_record', 'incident')),
  subject_id uuid not null,
  storage_path text not null unique,
  file_name text not null, mime_type text not null check (mime_type in ('image/jpeg', 'image/png', 'image/webp', 'application/pdf')),
  size_bytes bigint not null check (size_bytes > 0 and size_bytes <= 10485760),
  note text,
  uploaded_by uuid not null, uploaded_at timestamptz not null default now(),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index evidence_files_subject_idx on public.evidence_files (subject_type, subject_id);
create index evidence_files_station_idx on public.evidence_files (station_id);
create trigger evidence_files_immutable before update or delete on public.evidence_files for each row execute function public.ops_immutable();

-- ============ GRANTS, RLS ============
grant select on public.station_settings, public.shift_templates, public.tanks, public.tank_calibration_charts, public.tank_calibration_points,
  public.pumps, public.nozzles, public.nozzle_tank_assignments, public.meter_events, public.regulatory_price_schedules, public.fuel_prices,
  public.approvals, public.evidence_files to authenticated;
grant all on public.station_settings, public.shift_templates, public.tanks, public.tank_calibration_charts, public.tank_calibration_points,
  public.pumps, public.nozzles, public.nozzle_tank_assignments, public.meter_events, public.regulatory_price_schedules, public.fuel_prices,
  public.approvals, public.evidence_files to service_role;

do $$
declare t text;
begin
  foreach t in array array['station_settings','shift_templates','tanks','tank_calibration_charts','tank_calibration_points','pumps','nozzles',
                           'nozzle_tank_assignments','meter_events','fuel_prices','approvals','evidence_files'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format($p$create policy %I on public.%I for select to authenticated using (station_id in (select public.perm_any_station_ids(array['operations.view','inventory.view','pumps.view','sales.view','cash.view','assurance.view'])))$p$, t || '_select', t);
  end loop;
end $$;
alter table public.regulatory_price_schedules enable row level security;
create policy regulatory_price_schedules_select on public.regulatory_price_schedules for select to authenticated
  using (organization_id in (select public.user_org_ids()));

do $$
declare t text;
begin
  foreach t in array array['station_settings','shift_templates','tanks','tank_calibration_charts','pumps','nozzles','nozzle_tank_assignments','meter_events','fuel_prices','regulatory_price_schedules'] loop
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_row()', 'audit_' || t, t);
  end loop;
end $$;

-- ============ CONFIGURATION FUNCTIONS ============
create function public.save_station_settings(_station uuid, _settings jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare s public.stations; a uuid := public.ops_actor();
begin
  s := public.ops_station(_station, array['operations.configure']);
  insert into public.station_settings (station_id, organization_id, legal_entity_id, updated_by) values (s.id, s.organization_id, s.legal_entity_id, a)
  on conflict (station_id) do nothing;
  update public.station_settings set
    business_day_start = coalesce((_settings->>'business_day_start')::time, business_day_start),
    is_24_hours = coalesce((_settings->>'is_24_hours')::boolean, is_24_hours),
    standard_float = coalesce((_settings->>'standard_float')::numeric, standard_float),
    fuel_variance_abs_litres = coalesce((_settings->>'fuel_variance_abs_litres')::numeric, fuel_variance_abs_litres),
    fuel_variance_pct = coalesce((_settings->>'fuel_variance_pct')::numeric, fuel_variance_pct),
    cash_variance_abs = coalesce((_settings->>'cash_variance_abs')::numeric, cash_variance_abs),
    sales_gap_abs = coalesce((_settings->>'sales_gap_abs')::numeric, sales_gap_abs),
    delivery_variance_abs_litres = coalesce((_settings->>'delivery_variance_abs_litres')::numeric, delivery_variance_abs_litres),
    critical_multiplier = coalesce((_settings->>'critical_multiplier')::numeric, critical_multiplier),
    case_response_hours = coalesce((_settings->>'case_response_hours')::integer, case_response_hours),
    late_report_hours = coalesce((_settings->>'late_report_hours')::integer, late_report_hours),
    negative_stock_policy = coalesce(_settings->>'negative_stock_policy', negative_stock_policy),
    row_version = row_version + 1, updated_by = a, updated_at = now()
  where station_id = s.id;
end $$;

create function public.save_shift_template(_station uuid, _id uuid, _name text, _start time, _end time, _is_active boolean default true) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; _out uuid;
begin
  s := public.ops_station(_station, array['operations.configure']);
  if _start is null or _end is null then raise exception 'Enter the start and end time'; end if;
  if _id is null then
    if exists (select 1 from public.shift_templates where station_id = s.id and name = btrim(_name)) then raise exception 'A shift with this name is already configured'; end if;
    insert into public.shift_templates (organization_id, legal_entity_id, station_id, name, start_time, end_time, is_active)
    values (s.organization_id, s.legal_entity_id, s.id, btrim(_name), _start, _end, coalesce(_is_active, true)) returning id into _out;
  else
    update public.shift_templates set name = btrim(_name), start_time = _start, end_time = _end, is_active = coalesce(_is_active, true)
     where id = _id and station_id = s.id returning id into _out;
    if _out is null then raise exception 'Shift template not found'; end if;
  end if;
  return _out;
end $$;

create function public.save_tank(_station uuid, _id uuid, _product uuid, _code text, _name text, _capacity numeric, _safe_capacity numeric,
  _min_reserve numeric, _method text default 'manual_dip', _status text default 'active') returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; _out uuid; a uuid := public.ops_actor();
begin
  s := public.ops_station(_station, array['inventory.configure']);
  if not exists (select 1 from public.fuel_products p where p.id = _product and p.organization_id = s.organization_id and p.is_active) then
    raise exception 'Product does not belong to this organization or is inactive'; end if;
  if _capacity is null or _capacity <= 0 then raise exception 'Enter the tank capacity in litres'; end if;
  if _safe_capacity is null or _safe_capacity <= 0 or _safe_capacity > _capacity then raise exception 'Safe working capacity must be greater than zero and not above the tank capacity'; end if;
  if coalesce(_min_reserve, 0) < 0 or coalesce(_min_reserve, 0) >= _safe_capacity then raise exception 'Minimum reserve must be below the safe working capacity'; end if;
  if _id is null then
    if exists (select 1 from public.tanks where station_id = s.id and code = btrim(_code)) then raise exception 'A tank with this code already exists at this station'; end if;
    insert into public.tanks (organization_id, legal_entity_id, station_id, product_id, code, name, capacity_litres, safe_capacity_litres, min_reserve_litres, measurement_method, status, created_by)
    values (s.organization_id, s.legal_entity_id, s.id, _product, btrim(_code), coalesce(btrim(_name), ''), _capacity, _safe_capacity, coalesce(_min_reserve, 0), coalesce(_method, 'manual_dip'), coalesce(_status, 'active'), a)
    returning id into _out;
  else
    if exists (select 1 from public.tanks t where t.id = _id and t.station_id = s.id and t.product_id <> _product)
       and (exists (select 1 from public.nozzle_tank_assignments n where n.tank_id = _id) or exists (select 1 from public.tank_calibration_charts c where c.tank_id = _id)) then
      raise exception 'The product of a tank that is already in use cannot be changed'; end if;
    update public.tanks set product_id = _product, name = coalesce(btrim(_name), ''), capacity_litres = _capacity, safe_capacity_litres = _safe_capacity,
      min_reserve_litres = coalesce(_min_reserve, 0), measurement_method = coalesce(_method, measurement_method), status = coalesce(_status, status),
      row_version = row_version + 1, updated_at = now()
     where id = _id and station_id = s.id returning id into _out;
    if _out is null then raise exception 'Tank not found'; end if;
  end if;
  return _out;
end $$;

create function public.save_pump(_station uuid, _id uuid, _code text, _name text, _make_model text default null, _serial text default null, _status text default 'active') returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; _out uuid;
begin
  s := public.ops_station(_station, array['pumps.configure']);
  if _id is null then
    if exists (select 1 from public.pumps where station_id = s.id and code = btrim(_code)) then raise exception 'A pump with this code already exists at this station'; end if;
    insert into public.pumps (organization_id, legal_entity_id, station_id, code, name, make_model, serial_number, status, created_by)
    values (s.organization_id, s.legal_entity_id, s.id, btrim(_code), coalesce(btrim(_name), ''), nullif(btrim(_make_model), ''), nullif(btrim(_serial), ''), coalesce(_status, 'active'), public.ops_actor())
    returning id into _out;
  else
    update public.pumps set name = coalesce(btrim(_name), ''), make_model = nullif(btrim(_make_model), ''), serial_number = nullif(btrim(_serial), ''),
      status = coalesce(_status, status), row_version = row_version + 1, updated_at = now()
     where id = _id and station_id = s.id returning id into _out;
    if _out is null then raise exception 'Pump not found'; end if;
  end if;
  return _out;
end $$;

create function public.save_nozzle(_station uuid, _id uuid, _pump uuid, _product uuid, _code text, _meter_identifier text default null,
  _meter_decimals integer default 3, _rollover_modulus numeric default null, _status text default 'active') returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; _out uuid;
begin
  s := public.ops_station(_station, array['pumps.configure']);
  if not exists (select 1 from public.pumps p where p.id = _pump and p.station_id = s.id) then raise exception 'Pump does not belong to this station'; end if;
  if not exists (select 1 from public.fuel_products p where p.id = _product and p.organization_id = s.organization_id and p.is_active) then
    raise exception 'Product does not belong to this organization or is inactive'; end if;
  if _rollover_modulus is not null and _rollover_modulus <= 0 then raise exception 'Rollover value must be greater than zero'; end if;
  if _id is null then
    if exists (select 1 from public.nozzles where station_id = s.id and code = btrim(_code)) then raise exception 'A nozzle with this code already exists at this station'; end if;
    insert into public.nozzles (organization_id, legal_entity_id, station_id, pump_id, product_id, code, meter_identifier, meter_decimals, rollover_modulus, status, created_by)
    values (s.organization_id, s.legal_entity_id, s.id, _pump, _product, btrim(_code), nullif(btrim(_meter_identifier), ''), coalesce(_meter_decimals, 3), _rollover_modulus, coalesce(_status, 'active'), public.ops_actor())
    returning id into _out;
  else
    if exists (select 1 from public.nozzles n where n.id = _id and n.product_id <> _product)
       and exists (select 1 from public.nozzle_tank_assignments a where a.nozzle_id = _id) then
      raise exception 'The product of a nozzle that is connected to a tank cannot be changed'; end if;
    update public.nozzles set pump_id = _pump, product_id = _product, meter_identifier = nullif(btrim(_meter_identifier), ''),
      meter_decimals = coalesce(_meter_decimals, meter_decimals), rollover_modulus = _rollover_modulus, status = coalesce(_status, status),
      row_version = row_version + 1, updated_at = now()
     where id = _id and station_id = s.id returning id into _out;
    if _out is null then raise exception 'Nozzle not found'; end if;
  end if;
  return _out;
end $$;

-- Replaces the tank supply of a nozzle from a moment in time. Several tanks are accepted only with explicit shares that total 100.
create function public.set_nozzle_tanks(_nozzle uuid, _allocations jsonb, _effective_from timestamptz default now()) returns void
language plpgsql security definer set search_path = public as $$
declare n public.nozzles; s public.stations; el jsonb; tot numeric := 0; t public.tanks;
begin
  select * into n from public.nozzles where id = _nozzle;
  s := public.ops_station(n.station_id, array['pumps.configure']);
  if _allocations is null or jsonb_typeof(_allocations) <> 'array' or jsonb_array_length(_allocations) = 0 then raise exception 'Choose the tank that supplies this nozzle'; end if;
  if (select count(distinct e->>'tank_id') from jsonb_array_elements(_allocations) e) <> jsonb_array_length(_allocations) then raise exception 'A tank is listed more than once'; end if;
  if exists (select 1 from public.nozzle_tank_assignments a where a.nozzle_id = n.id and a.effective_from >= _effective_from) then
    raise exception 'The new supply must start after the current one'; end if;
  for el in select * from jsonb_array_elements(_allocations) loop
    select * into t from public.tanks where id = (el->>'tank_id')::uuid and station_id = n.station_id;
    if not found then raise exception 'Tank does not belong to this station'; end if;
    if t.product_id <> n.product_id then raise exception 'Tank % holds a different product from nozzle %', t.code, n.code; end if;
    tot := tot + coalesce((el->>'allocation_pct')::numeric, 100);
  end loop;
  if tot <> 100 then raise exception 'Tank shares must total 100 percent; a nozzle supplied by several tanks needs an explicit share for each'; end if;
  update public.nozzle_tank_assignments set effective_to = _effective_from where nozzle_id = n.id and effective_to is null;
  insert into public.nozzle_tank_assignments (organization_id, station_id, product_id, nozzle_id, tank_id, allocation_pct, effective_from, created_by)
  select n.organization_id, n.station_id, n.product_id, n.id, (e->>'tank_id')::uuid, coalesce((e->>'allocation_pct')::numeric, 100), _effective_from, public.ops_actor()
  from jsonb_array_elements(_allocations) e;
end $$;

-- ---------- calibration charts
create function public.save_calibration_chart(_tank uuid, _points jsonb, _source_reference text, _notes text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare t public.tanks; s public.stations; _out uuid; _n int; _bad int; _neg int; _dist int; _max numeric; a uuid := public.ops_actor();
begin
  select * into t from public.tanks where id = _tank;
  s := public.ops_station(t.station_id, array['inventory.update', 'inventory.configure']);
  if nullif(btrim(_source_reference), '') is null then raise exception 'Enter the source of this chart (certificate or document reference)'; end if;
  if _points is null or jsonb_typeof(_points) <> 'array' then raise exception 'A calibration chart needs at least two points'; end if;
  select count(*), count(*) filter (where h is null or v is null or h < 0 or v < 0), count(distinct h), max(v)
    into _n, _neg, _dist, _max
    from (select (e->>'height_mm')::numeric(10,2) h, (e->>'volume_litres')::numeric(14,3) v from jsonb_array_elements(_points) e) q;
  if _n < 2 then raise exception 'A calibration chart needs at least two points'; end if;
  if _neg > 0 then raise exception 'Heights and volumes must be zero or greater'; end if;
  if _dist <> _n then raise exception 'Each height may appear only once'; end if;
  select count(*) into _bad from (select v, lag(v) over (order by h) pv
    from (select (e->>'height_mm')::numeric(10,2) h, (e->>'volume_litres')::numeric(14,3) v from jsonb_array_elements(_points) e) q) w where pv is not null and v <= pv;
  if _bad > 0 then raise exception 'Volume must increase with height'; end if;
  if _max > t.capacity_litres then raise exception 'Chart volume is above the tank capacity'; end if;
  insert into public.tank_calibration_charts (organization_id, legal_entity_id, station_id, tank_id, version, source_reference, notes, created_by)
  values (t.organization_id, t.legal_entity_id, t.station_id, t.id, coalesce((select max(version) from public.tank_calibration_charts where tank_id = t.id), 0) + 1,
          btrim(_source_reference), nullif(btrim(_notes), ''), a) returning id into _out;
  insert into public.tank_calibration_points (organization_id, station_id, chart_id, height_mm, volume_litres)
  select t.organization_id, t.station_id, _out, (e->>'height_mm')::numeric(10,2), (e->>'volume_litres')::numeric(14,3) from jsonb_array_elements(_points) e;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id)
  values (t.organization_id, t.legal_entity_id, t.station_id, 'calibration_chart', _out, 'requested', a);
  return _out;
end $$;

create function public.decide_calibration_chart(_chart uuid, _approve boolean, _reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.tank_calibration_charts; s public.stations; a uuid := public.ops_actor();
begin
  select * into c from public.tank_calibration_charts where id = _chart;
  s := public.ops_station(c.station_id, array['inventory.approve']);
  if c.status <> 'draft' then raise exception 'This chart has already been decided'; end if;
  if c.created_by = a then raise exception 'You cannot approve a chart you entered'; end if;
  if not _approve and nullif(btrim(_reason), '') is null then raise exception 'Give a reason for rejecting'; end if;
  if _approve then
    update public.tank_calibration_charts set status = 'superseded' where tank_id = c.tank_id and status = 'approved';
  end if;
  update public.tank_calibration_charts set status = case when _approve then 'approved' else 'rejected' end, decided_by = a, decided_at = now(), decision_reason = nullif(btrim(_reason), '')
   where id = c.id;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
  values (c.organization_id, c.legal_entity_id, c.station_id, 'calibration_chart', c.id, case when _approve then 'approved' else 'rejected' end, a, nullif(btrim(_reason), ''));
end $$;

-- Piecewise linear interpolation on one chart. Outside the chart there is no answer: extrapolation is refused.
create function public.chart_volume(_chart uuid, _height_mm numeric) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare lo record; hi record;
begin
  if _height_mm is null or _height_mm < 0 then raise exception 'Enter a dip height of zero or more'; end if;
  select height_mm h, volume_litres v into lo from public.tank_calibration_points where chart_id = _chart and height_mm <= _height_mm order by height_mm desc limit 1;
  select height_mm h, volume_litres v into hi from public.tank_calibration_points where chart_id = _chart and height_mm >= _height_mm order by height_mm asc limit 1;
  if lo is null or hi is null then raise exception 'Dip height is outside the calibration chart; extrapolation is not allowed'; end if;
  if lo.h = hi.h then return lo.v; end if;
  return round(lo.v + (hi.v - lo.v) * (_height_mm - lo.h) / (hi.h - lo.h), 3);
end $$;

create function public.tank_dip_volume(_tank uuid, _height_mm numeric) returns text
language plpgsql stable security definer set search_path = public as $$
declare t public.tanks; s public.stations; c uuid;
begin
  select * into t from public.tanks where id = _tank;
  s := public.ops_station(t.station_id, array['inventory.view', 'operations.view']);
  select id into c from public.tank_calibration_charts where tank_id = t.id and status = 'approved';
  if c is null then raise exception 'This tank has no approved calibration chart'; end if;
  return public.chart_volume(c, _height_mm)::text;
end $$;

-- ---------- meter events
create function public.record_meter_event(_nozzle uuid, _type text, _occurred_at timestamptz, _previous numeric, _new numeric, _reason text,
  _idempotency_key text, _reference text default null, _provenance text default 'manager_reported') returns uuid
language plpgsql security definer set search_path = public as $$
declare n public.nozzles; s public.stations; _out uuid; a uuid := public.ops_actor();
begin
  select * into n from public.nozzles where id = _nozzle;
  s := public.ops_station(n.station_id, array['pumps.create', 'pumps.configure']);
  select id into _out from public.meter_events where station_id = n.station_id and idempotency_key = _idempotency_key;
  if _out is not null then return _out; end if;
  if nullif(btrim(_idempotency_key), '') is null then raise exception 'Missing request key'; end if;
  if _type not in ('opening', 'rollover', 'reset', 'replacement', 'calibration') then raise exception 'Unknown meter event type'; end if;
  if nullif(btrim(_reason), '') is null then raise exception 'Give the reason for this meter event'; end if;
  if _new is null or _new < 0 or (_type <> 'opening' and (_previous is null or _previous < 0)) then raise exception 'Enter the meter readings'; end if;
  if _occurred_at is null or _occurred_at > now() + interval '5 minutes' then raise exception 'The event time cannot be in the future'; end if;
  if _type = 'opening' and exists (select 1 from public.meter_events e where e.nozzle_id = n.id and e.event_type = 'opening' and e.status <> 'rejected') then
    raise exception 'This nozzle already has an opening meter reading'; end if;
  if _type = 'rollover' then
    if n.rollover_modulus is null then raise exception 'Rollover is not configured for this nozzle'; end if;
    if _new >= _previous then raise exception 'After a rollover the new reading must be lower than the previous reading'; end if;
  end if;
  insert into public.meter_events (organization_id, legal_entity_id, station_id, nozzle_id, event_type, occurred_at, previous_reading, new_reading, reason, reference, provenance, created_by, idempotency_key)
  values (n.organization_id, n.legal_entity_id, n.station_id, n.id, _type, _occurred_at, case when _type = 'opening' then null else _previous end, _new, btrim(_reason), nullif(btrim(_reference), ''),
          coalesce(_provenance, 'manager_reported'), a, _idempotency_key) returning id into _out;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
  values (n.organization_id, n.legal_entity_id, n.station_id, 'meter_event', _out, 'requested', a, btrim(_reason));
  return _out;
end $$;

create function public.decide_meter_event(_event uuid, _approve boolean, _reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare e public.meter_events; s public.stations; a uuid := public.ops_actor();
begin
  select * into e from public.meter_events where id = _event;
  s := public.ops_station(e.station_id, array['pumps.approve']);
  if e.status <> 'pending' then raise exception 'This meter event has already been decided'; end if;
  if e.created_by = a then raise exception 'You cannot approve a meter event you recorded'; end if;
  if not _approve and nullif(btrim(_reason), '') is null then raise exception 'Give a reason for rejecting'; end if;
  update public.meter_events set status = case when _approve then 'approved' else 'rejected' end, decided_by = a, decided_at = now(), decision_reason = nullif(btrim(_reason), '') where id = e.id;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
  values (e.organization_id, e.legal_entity_id, e.station_id, 'meter_event', e.id, case when _approve then 'approved' else 'rejected' end, a, nullif(btrim(_reason), ''));
end $$;

-- ---------- prices
create function public.save_regulatory_price(_org uuid, _product uuid, _region text, _cap numeric, _from date, _to date, _source_reference text) returns uuid
language plpgsql security definer set search_path = public as $$
declare _out uuid;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if not public.has_permission(_org, 'sales.configure') then raise exception 'You are not allowed to record regulatory prices'; end if;
  if not exists (select 1 from public.fuel_products p where p.id = _product and p.organization_id = _org) then raise exception 'Product does not belong to this organization'; end if;
  if _cap is null or _cap <= 0 then raise exception 'Enter the price cap'; end if;
  if nullif(btrim(_source_reference), '') is null then raise exception 'Enter the published source of this price'; end if;
  if _from is null or (_to is not null and _to < _from) then raise exception 'Enter valid dates'; end if;
  if exists (select 1 from public.regulatory_price_schedules r where r.organization_id = _org and r.product_id = _product
               and coalesce(r.region, '') = coalesce(nullif(btrim(_region), ''), '')
               and daterange(r.effective_from, r.effective_to, '[]') && daterange(_from, _to, '[]')) then
    raise exception 'A regulatory price already covers these dates'; end if;
  insert into public.regulatory_price_schedules (organization_id, product_id, region, cap_price, effective_from, effective_to, source_reference, created_by)
  values (_org, _product, nullif(btrim(_region), ''), _cap, _from, _to, btrim(_source_reference), auth.uid()) returning id into _out;
  return _out;
end $$;

create function public.set_fuel_price(_station uuid, _product uuid, _price numeric, _effective_from timestamptz, _reason text, _source_reference text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; _out uuid; r public.regulatory_price_schedules; d date; tz text;
begin
  s := public.ops_station(_station, array['sales.configure']);
  if not exists (select 1 from public.fuel_products p where p.id = _product and p.organization_id = s.organization_id and p.is_active) then
    raise exception 'Product does not belong to this organization or is inactive'; end if;
  if _price is null or _price <= 0 or _price <> round(_price, 2) then raise exception 'Enter a price greater than zero with at most two decimals'; end if;
  if nullif(btrim(_reason), '') is null then raise exception 'Give the reason for this price'; end if;
  if _effective_from is null then raise exception 'Enter when the price takes effect'; end if;
  if exists (select 1 from public.fuel_prices p where p.station_id = s.id and p.product_id = _product and p.effective_from >= _effective_from) then
    raise exception 'A price already applies from that time or later; prices cannot overlap or be backdated'; end if;
  select timezone into tz from public.organizations where id = s.organization_id;
  d := (_effective_from at time zone tz)::date;
  select * into r from public.regulatory_price_schedules x where x.organization_id = s.organization_id and x.product_id = _product
     and (x.region is null or lower(x.region) = lower(coalesce(s.region, ''))) and x.effective_from <= d and (x.effective_to is null or x.effective_to >= d)
   order by (x.region is null), x.effective_from desc limit 1;
  if r.id is not null and _price > r.cap_price then raise exception 'Price is above the recorded regulatory cap of %', r.cap_price; end if;
  update public.fuel_prices set effective_to = _effective_from where station_id = s.id and product_id = _product and effective_to is null;
  insert into public.fuel_prices (organization_id, legal_entity_id, station_id, product_id, price_per_litre, effective_from, reason, source_reference, regulatory_schedule_id, compliance_status, created_by)
  values (s.organization_id, s.legal_entity_id, s.id, _product, _price, _effective_from, btrim(_reason), nullif(btrim(_source_reference), ''), r.id,
          case when r.id is null then 'unverified' else 'within_recorded_cap' end, public.ops_actor()) returning id into _out;
  return _out;
end $$;

-- ---------- evidence metadata (files live in the private "evidence" bucket under <organization>/<station>/...)
create function public.register_evidence(_station uuid, _subject_type text, _subject_id uuid, _storage_path text, _file_name text, _mime_type text, _size_bytes bigint, _note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; _out uuid;
begin
  s := public.ops_station(_station, array['operations.update', 'inventory.create', 'cash.create', 'pumps.create', 'assurance.update']);
  if _storage_path is null or _storage_path not like s.organization_id::text || '/' || s.id::text || '/%' then raise exception 'Evidence must be stored under this station'; end if;
  if _mime_type not in ('image/jpeg', 'image/png', 'image/webp', 'application/pdf') then raise exception 'Only JPEG, PNG, WebP or PDF files are accepted'; end if;
  if _size_bytes is null or _size_bytes <= 0 or _size_bytes > 10485760 then raise exception 'Files must be 10 MB or smaller'; end if;
  insert into public.evidence_files (organization_id, legal_entity_id, station_id, subject_type, subject_id, storage_path, file_name, mime_type, size_bytes, note, uploaded_by)
  values (s.organization_id, s.legal_entity_id, s.id, _subject_type, _subject_id, _storage_path, left(btrim(_file_name), 200), _mime_type, _size_bytes, nullif(btrim(_note), ''), public.ops_actor())
  returning id into _out;
  return _out;
end $$;

-- ============ FUNCTION PRIVILEGES ============
revoke execute on function public.ops_actor(), public.perm_any_station_ids(text[]), public.ops_station(uuid, text[]), public.ops_business_date(uuid, timestamptz),
  public.ops_immutable(), public.chart_volume(uuid, numeric),
  public.save_fuel_product(uuid, uuid, text, text, boolean), public.save_station_settings(uuid, jsonb), public.save_shift_template(uuid, uuid, text, time, time, boolean),
  public.save_tank(uuid, uuid, uuid, text, text, numeric, numeric, numeric, text, text), public.save_pump(uuid, uuid, text, text, text, text, text),
  public.save_nozzle(uuid, uuid, uuid, uuid, text, text, integer, numeric, text), public.set_nozzle_tanks(uuid, jsonb, timestamptz),
  public.save_calibration_chart(uuid, jsonb, text, text), public.decide_calibration_chart(uuid, boolean, text), public.tank_dip_volume(uuid, numeric),
  public.record_meter_event(uuid, text, timestamptz, numeric, numeric, text, text, text, text), public.decide_meter_event(uuid, boolean, text),
  public.save_regulatory_price(uuid, uuid, text, numeric, date, date, text), public.set_fuel_price(uuid, uuid, numeric, timestamptz, text, text),
  public.register_evidence(uuid, text, uuid, text, text, text, bigint, text) from public, anon, authenticated;
grant execute on function public.perm_any_station_ids(text[]),
  public.save_fuel_product(uuid, uuid, text, text, boolean), public.save_station_settings(uuid, jsonb), public.save_shift_template(uuid, uuid, text, time, time, boolean),
  public.save_tank(uuid, uuid, uuid, text, text, numeric, numeric, numeric, text, text), public.save_pump(uuid, uuid, text, text, text, text, text),
  public.save_nozzle(uuid, uuid, uuid, uuid, text, text, integer, numeric, text), public.set_nozzle_tanks(uuid, jsonb, timestamptz),
  public.save_calibration_chart(uuid, jsonb, text, text), public.decide_calibration_chart(uuid, boolean, text), public.tank_dip_volume(uuid, numeric),
  public.record_meter_event(uuid, text, timestamptz, numeric, numeric, text, text, text, text), public.decide_meter_event(uuid, boolean, text),
  public.save_regulatory_price(uuid, uuid, text, numeric, date, date, text), public.set_fuel_price(uuid, uuid, numeric, timestamptz, text, text),
  public.register_evidence(uuid, text, uuid, text, text, text, bigint, text) to authenticated, service_role;
