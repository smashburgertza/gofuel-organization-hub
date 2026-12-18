-- Phase 2 hardening (2 of 4): tank allocation fixed at opening, time consistency, discrepancy lifecycle,
-- daily report locking and consistent accounting events. Findings 3, 4, 5 and 6 of the independent Phase 2 review.
-- One transaction lock per station (ops_lock_station) is taken first by every function that opens, submits,
-- reviews, reopens or re-reconciles a shift, changes the tank supply of a nozzle, or refreshes or approves a day.

-- ============ TANK SUPPLY SNAPSHOT (finding 3) ============
create table public.shift_nozzle_tanks (
  shift_id uuid not null, nozzle_id uuid not null, tank_id uuid not null,
  organization_id uuid not null, station_id uuid not null, product_id uuid not null,
  allocation_pct numeric(7,4) not null check (allocation_pct > 0 and allocation_pct <= 100),
  assignment_id uuid references public.nozzle_tank_assignments (id) on delete restrict,
  basis text not null default 'snapshot_at_opening' check (basis in ('snapshot_at_opening', 'backfilled_from_assignment_at_opening')),
  created_at timestamptz not null default now(),
  primary key (shift_id, nozzle_id, tank_id),
  foreign key (shift_id, nozzle_id) references public.shift_nozzles (shift_id, nozzle_id) on delete restrict,
  foreign key (station_id, product_id, tank_id) references public.tanks (station_id, product_id, id) on delete restrict,
  foreign key (station_id, product_id, nozzle_id) references public.nozzles (station_id, product_id, id) on delete restrict
);
create index shift_nozzle_tanks_station_idx on public.shift_nozzle_tanks (station_id);
create index shift_nozzle_tanks_tank_idx on public.shift_nozzle_tanks (tank_id);
create index shift_nozzle_tanks_nozzle_idx on public.shift_nozzle_tanks (nozzle_id);
create index shift_nozzle_tanks_assignment_idx on public.shift_nozzle_tanks (assignment_id);
grant select on public.shift_nozzle_tanks to authenticated;
grant all on public.shift_nozzle_tanks to service_role;
alter table public.shift_nozzle_tanks enable row level security;
create policy shift_nozzle_tanks_select on public.shift_nozzle_tanks for select to authenticated
  using (station_id in (select public.perm_any_station_ids(array['operations.view', 'inventory.view', 'pumps.view', 'sales.view', 'cash.view', 'assurance.view'])));
-- Existing shifts: the supply that was in effect when each shift opened, recorded as a backfill.
insert into public.shift_nozzle_tanks (shift_id, nozzle_id, tank_id, organization_id, station_id, product_id, allocation_pct, assignment_id, basis)
select sn.shift_id, sn.nozzle_id, x.tank_id, sn.organization_id, sn.station_id, x.product_id, x.allocation_pct, x.id, 'backfilled_from_assignment_at_opening'
  from public.shift_nozzles sn join public.shifts sh on sh.id = sn.shift_id
  join public.nozzle_tank_assignments x on x.nozzle_id = sn.nozzle_id and x.effective_from <= sh.opened_at and (x.effective_to is null or x.effective_to > sh.opened_at);
create trigger shift_nozzle_tanks_immutable before update or delete on public.shift_nozzle_tanks for each row execute function public.ops_immutable();

-- ============ GUARDS THAT HOLD ON EVERY WRITE PATH ============
-- Nothing may be dated inside a business day whose daily report is approved (finding 5).
create function public.ops_day_lock_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare _at timestamptz := (to_jsonb(new)->>tg_argv[0])::timestamptz; _d date;
begin
  perform public.ops_lock_station(new.station_id);
  _d := public.ops_business_date(new.station_id, _at);
  if exists (select 1 from public.daily_station_reports d where d.station_id = new.station_id and d.business_date = _d and d.status = 'approved') then
    raise exception 'The daily report of % is approved and locked; nothing can be dated in it. A late correction needs the controlled correction workflow, which is not available yet', _d;
  end if;
  return new;
end $$;
create trigger stock_movements_day_lock before insert on public.stock_movements for each row execute function public.ops_day_lock_guard('occurred_at');
create trigger tank_readings_day_lock before insert on public.tank_readings for each row execute function public.ops_day_lock_guard('taken_at');
create trigger meter_events_day_lock before insert on public.meter_events for each row execute function public.ops_day_lock_guard('occurred_at');
create trigger fuel_prices_day_lock before insert on public.fuel_prices for each row execute function public.ops_day_lock_guard('effective_from');

-- A price cannot take effect inside a shift report that is already handed in.
create function public.fuel_price_time_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare _last timestamptz;
begin
  select max(x.closed_at) into _last from public.shifts x join public.shift_nozzles sn on sn.shift_id = x.id join public.nozzles n on n.id = sn.nozzle_id
   where x.station_id = new.station_id and n.product_id = new.product_id and x.status in ('submitted', 'under_review', 'approved', 'locked');
  if _last is not null and new.effective_from <= _last then
    raise exception 'A price cannot take effect at or before % — a shift report already handed in covers that time', _last;
  end if;
  return new;
end $$;
create trigger fuel_prices_time_guard before insert on public.fuel_prices for each row execute function public.fuel_price_time_guard();

-- A non-sale entry belongs to the shift's own interval.
create function public.non_sale_time_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare _open timestamptz;
begin
  select opened_at into _open from public.shifts where id = new.shift_id;
  if new.occurred_at < _open or new.occurred_at > now() + interval '5 minutes' then raise exception 'A non-sale entry must be timed during the shift'; end if;
  return new;
end $$;
create trigger non_sale_dispensing_time_guard before insert on public.non_sale_dispensing for each row execute function public.non_sale_time_guard();

-- An approved daily report is a fixed record.
create function public.daily_report_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then raise exception 'Daily reports cannot be deleted'; end if;
  if old.status = 'approved' then raise exception 'An approved daily report cannot be changed'; end if;
  return new;
end $$;
create trigger daily_station_reports_guard before update or delete on public.daily_station_reports for each row execute function public.daily_report_guard();

-- ============ NOZZLE TANK SUPPLY (finding 3) ============
create or replace function public.set_nozzle_tanks(_nozzle uuid, _allocations jsonb, _effective_from timestamptz default now()) returns void
language plpgsql security definer set search_path = public as $$
declare n public.nozzles; s public.stations; el jsonb; tot numeric := 0; t public.tanks; _eff timestamptz := coalesce(_effective_from, now()); _last timestamptz;
begin
  select * into n from public.nozzles where id = _nozzle;
  s := public.ops_station(n.station_id, array['pumps.configure']);
  perform public.ops_lock_station(s.id);
  if _allocations is null or jsonb_typeof(_allocations) <> 'array' or jsonb_array_length(_allocations) = 0 then raise exception 'Choose the tank that supplies this nozzle'; end if;
  if (select count(distinct e->>'tank_id') from jsonb_array_elements(_allocations) e) <> jsonb_array_length(_allocations) then raise exception 'A tank is listed more than once'; end if;
  if _eff > now() + interval '5 minutes' then raise exception 'A tank supply change cannot be scheduled for the future; make the change when it happens, between shifts'; end if;
  if exists (select 1 from public.shift_nozzles sn join public.shifts x on x.id = sn.shift_id where sn.nozzle_id = n.id and x.status in ('open', 'closing', 'correction_requested')) then
    raise exception 'Nozzle % is in a shift that is open or being corrected; close and submit that shift before changing its tank supply', n.code; end if;
  select max(coalesce(x.closed_at, x.opened_at)) into _last from public.shift_nozzles sn join public.shifts x on x.id = sn.shift_id where sn.nozzle_id = n.id;
  if _last is not null and _eff <= _last then
    raise exception 'The tank supply of nozzle % cannot change at or before % — a shift report already covers that time', n.code, _last; end if;
  if exists (select 1 from public.nozzle_tank_assignments a where a.nozzle_id = n.id and a.effective_from >= _eff) then
    raise exception 'The new supply must start after the current one'; end if;
  for el in select * from jsonb_array_elements(_allocations) loop
    select * into t from public.tanks where id = (el->>'tank_id')::uuid and station_id = n.station_id;
    if not found then raise exception 'Tank does not belong to this station'; end if;
    if t.product_id <> n.product_id then raise exception 'Tank % holds a different product from nozzle %', t.code, n.code; end if;
    if coalesce((el->>'allocation_pct')::numeric, 100) <= 0 then raise exception 'Each tank share must be greater than zero'; end if;
    tot := tot + coalesce((el->>'allocation_pct')::numeric, 100);
  end loop;
  if tot <> 100 then raise exception 'Tank shares must total 100 percent; a nozzle supplied by several tanks needs an explicit share for each'; end if;
  update public.nozzle_tank_assignments set effective_to = _eff where nozzle_id = n.id and effective_to is null;
  insert into public.nozzle_tank_assignments (organization_id, station_id, product_id, nozzle_id, tank_id, allocation_pct, effective_from, created_by)
  select n.organization_id, n.station_id, n.product_id, n.id, (e->>'tank_id')::uuid, coalesce((e->>'allocation_pct')::numeric, 100), _eff, public.ops_actor()
  from jsonb_array_elements(_allocations) e;
end $$;

-- ============ OPEN A SHIFT (findings 1, 3, 5) ============
create or replace function public.open_shift(_station uuid, _business_date date, _name text, _template uuid, _nozzles jsonb, _tanks jsonb, _float numeric,
  _float_note text, _staff jsonb, _notes text, _idempotency_key text, _opened_at timestamptz default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; a uuid := public.ops_actor(); _id uuid := gen_random_uuid(); _at timestamptz := coalesce(_opened_at, now()); _existing uuid;
  _day date; el jsonb; n public.nozzles; cur record; _std numeric; t record; _given numeric; _busy timestamptz;
begin
  s := public.ops_station(_station, array['operations.create']);
  perform public.ops_lock_station(s.id);
  select id into _existing from public.shifts where station_id = s.id and idempotency_key = _idempotency_key;
  if _existing is not null then return _existing; end if;
  if nullif(btrim(_idempotency_key), '') is null then raise exception 'Missing request key'; end if;
  if nullif(btrim(_name), '') is null then raise exception 'Name the shift'; end if;
  if auth.uid() is not null and (_at > now() + interval '5 minutes' or _at < now() - interval '24 hours') then raise exception 'The opening time must be within the last 24 hours'; end if;
  -- the business day comes from the station's day start and the organization's time zone, never from the caller's choice
  _day := public.ops_business_date(s.id, _at);
  if _business_date is null or _business_date <> _day then
    raise exception 'The business date for this opening time is %; a shift cannot be assigned to another day', _day; end if;
  if exists (select 1 from public.daily_station_reports d where d.station_id = s.id and d.business_date = _day and d.status = 'approved') then
    raise exception 'The daily report of % is approved and locked; a shift cannot be added to it. A late correction needs the controlled correction workflow, which is not available yet', _day; end if;
  if exists (select 1 from public.shifts x where x.station_id = s.id and x.business_date = _business_date and lower(x.name) = lower(btrim(_name))) then
    raise exception 'A shift with this name already exists for this business date'; end if;
  if _template is not null and not exists (select 1 from public.shift_templates x where x.id = _template and x.station_id = s.id) then raise exception 'Shift template does not belong to this station'; end if;
  if _nozzles is null or jsonb_typeof(_nozzles) <> 'array' or jsonb_array_length(_nozzles) = 0 then raise exception 'Choose at least one nozzle for this shift'; end if;
  select coalesce((select standard_float from public.station_settings where station_id = s.id), 0) into _std;
  if public.ops_can(s.id, array['cash.create']) then
    if _float is null or _float < 0 then raise exception 'Enter the opening cash float'; end if;
    if _float <> _std and nullif(btrim(_float_note), '') is null then raise exception 'Explain why the opening float differs from the standard float of %', _std; end if;
  else
    -- a person who may not record cash cannot declare a float: the station's standard float is carried and marked as not confirmed
    if _float is not null then raise exception 'Your role does not allow declaring the cash float; leave it empty and the standard float is used'; end if;
    _float := _std; _float_note := 'Standard float carried; not confirmed by a person who may record cash';
  end if;
  if _staff is null or jsonb_typeof(_staff) <> 'array' or not exists (select 1 from jsonb_array_elements(_staff) e where nullif(btrim(e->>'person_name'), '') is not null) then
    raise exception 'Confirm at least one person on duty'; end if;
  -- people and nozzles named on the duty list must really belong here
  if exists (select 1 from jsonb_array_elements(_staff) e where (e->>'member_id') is not null and not exists (
       select 1 from public.organization_members m where m.id = (e->>'member_id')::uuid and m.organization_id = s.organization_id and m.status = 'active'
          and public.user_can(m.user_id, s.id, array['operations.view', 'operations.create', 'cash.view', 'cash.create', 'sales.view', 'sales.create', 'pumps.view', 'inventory.view']))) then
    raise exception 'A person on the duty list is not an active member with access to this station'; end if;
  if exists (select 1 from jsonb_array_elements(_staff) e where (e->>'nozzle_id') is not null
       and not exists (select 1 from jsonb_array_elements(_nozzles) z where z->>'nozzle_id' = e->>'nozzle_id')) then
    raise exception 'A nozzle on the duty list is not part of this shift'; end if;

  insert into public.shifts (id, organization_id, legal_entity_id, station_id, business_date, template_id, name, opened_at, opened_by, opening_float, float_note, opening_notes, idempotency_key)
  values (_id, s.organization_id, s.legal_entity_id, s.id, _business_date, _template, btrim(_name), _at, a, _float, nullif(btrim(_float_note), ''), nullif(btrim(_notes), ''), _idempotency_key);
  insert into public.shift_status_history (organization_id, station_id, shift_id, from_status, to_status, report_version, actor_id) values (s.organization_id, s.id, _id, null, 'open', 1, a);

  for el in select * from jsonb_array_elements(_nozzles) loop
    select * into n from public.nozzles where id = (el->>'nozzle_id')::uuid and station_id = s.id;
    if not found then raise exception 'Nozzle does not belong to this station'; end if;
    if n.status <> 'active' then raise exception 'Nozzle % is inactive', n.code; end if;
    if exists (select 1 from public.shift_nozzles x where x.nozzle_id = n.id and x.is_active) then raise exception 'Nozzle % is already in an open shift', n.code; end if;
    select max(coalesce(x.closed_at, x.opened_at)) into _busy from public.shift_nozzles sn join public.shifts x on x.id = sn.shift_id where sn.nozzle_id = n.id;
    if _busy is not null and _busy > _at then raise exception 'Nozzle % was in another shift until %; a shift cannot open before that', n.code, _busy; end if;
    if not exists (select 1 from public.nozzle_tank_assignments x where x.nozzle_id = n.id and x.effective_from <= _at and (x.effective_to is null or x.effective_to > _at)) then
      raise exception 'Nozzle % is not connected to a tank', n.code; end if;
    if (select sum(x.allocation_pct) from public.nozzle_tank_assignments x where x.nozzle_id = n.id and x.effective_from <= _at and (x.effective_to is null or x.effective_to > _at)) <> 100 then
      raise exception 'The tank shares of nozzle % do not total 100 percent', n.code; end if;
    if not exists (select 1 from public.fuel_prices p where p.station_id = s.id and p.product_id = n.product_id and p.effective_from <= _at and (p.effective_to is null or p.effective_to > _at)) then
      raise exception 'No selling price is in effect for the product of nozzle %', n.code; end if;
    select * into cur from public.nozzle_current_reading(n.id);
    if cur.reading is null then raise exception 'Nozzle % has no approved opening meter reading', n.code; end if;
    _given := (el->>'reading')::numeric;
    if _given is not null and _given <> cur.reading then
      raise exception 'Opening reading for nozzle % must be the carried-forward reading %; record a meter event and have it approved to change it', n.code, cur.reading; end if;
    insert into public.shift_nozzles (shift_id, nozzle_id, organization_id, station_id) values (_id, n.id, s.organization_id, s.id);
    -- the tank supply of the whole shift is fixed here, with the assignment it came from
    insert into public.shift_nozzle_tanks (shift_id, nozzle_id, tank_id, organization_id, station_id, product_id, allocation_pct, assignment_id)
    select _id, n.id, x.tank_id, s.organization_id, s.id, x.product_id, x.allocation_pct, x.id from public.nozzle_tank_assignments x
     where x.nozzle_id = n.id and x.effective_from <= _at and (x.effective_to is null or x.effective_to > _at);
    insert into public.pump_readings (organization_id, legal_entity_id, station_id, shift_id, nozzle_id, kind, reading, taken_at, carried_from, recorded_by)
    values (s.organization_id, s.legal_entity_id, s.id, _id, n.id, 'opening', cur.reading, _at, cur.source, a);
  end loop;

  for t in select distinct tk.id, tk.code from public.shift_nozzle_tanks x join public.tanks tk on tk.id = x.tank_id where x.shift_id = _id loop
    select e into el from jsonb_array_elements(coalesce(_tanks, '[]'::jsonb)) e where (e->>'tank_id')::uuid = t.id limit 1;
    if el is null then raise exception 'Enter the opening reading for tank %', t.code; end if;
    perform public.ops_tank_reading(t.id, 'opening', el || jsonb_build_object('taken_at', coalesce(el->>'taken_at', _at::text)), _id);
  end loop;

  insert into public.shift_assignments (organization_id, station_id, shift_id, member_id, person_name, duty, nozzle_id)
  select s.organization_id, s.id, _id, (e->>'member_id')::uuid, btrim(e->>'person_name'), coalesce(e->>'duty', 'attendant'), (e->>'nozzle_id')::uuid
    from jsonb_array_elements(_staff) e where nullif(btrim(e->>'person_name'), '') is not null;
  return _id;
end $$;

-- The business day a shift opened now would belong to, and whether that day is already locked.
create function public.station_business_day(_station uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.stations; _d date;
begin
  s := public.ops_station(_station, array['operations.view', 'operations.create', 'inventory.view', 'sales.view', 'cash.view', 'assurance.view']);
  _d := public.ops_business_date(s.id, now());
  return jsonb_build_object('business_date', _d,
    'day_start', (select coalesce((select st.business_day_start from public.station_settings st where st.station_id = s.id), time '00:00')),
    'locked', exists (select 1 from public.daily_station_reports d where d.station_id = s.id and d.business_date = _d and d.status = 'approved'));
end $$;

-- ============ EVIDENCE LOOKUP (finding 7) ============
create function public.ops_has_evidence(_type text, _id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.evidence_files e where e.subject_type = _type and e.subject_id = _id)
$$;

-- ============ THE CALCULATION, formula gofuel-verify-2 ============
-- Changes from version 1: tank shares come from the snapshot taken at opening; verification is decided per source from
-- evidence attached to that source's own record; rejected money declarations are left out and undecided ones are
-- reported; electronic collections and prepayments join the amounts awaiting settlement; every tank shows the gap at
-- opening, the gap at closing and the change during the shift, and whether the comparison is valid; shortages and
-- surpluses are totalled separately and never netted.
create or replace function public.shift_calc(_shift uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  sh public.shifts; nz record; rd public.pump_readings; prev public.pump_readings; ev public.meter_events; asg record; tk public.tanks; ph record; mv record;
  _abs_l numeric; _pct_l numeric; _abs_cash numeric; _abs_sales numeric; _mult numeric;
  _nclose int; _tclose timestamptz; _price numeric; _n int; i int; _ec int; g numeric; ns numeric; sale numeric; val numeric;
  g_tot numeric; ns_tot numeric; sale_tot numeric; val_tot numeric; segs jsonb; nozzles jsonb := '[]'::jsonb; _evtype text;
  tank_disp jsonb := '{}'::jsonb; tank_ret jsonb := '{}'::jsonb; prods jsonb := '{}'::jsonb; pk text; _left numeric; _k int; _na int; q numeric;
  tanks jsonb := '[]'::jsonb; results jsonb := '[]'::jsonb; disp numeric; ret numeric; _win numeric; _expected numeric; _var numeric; _tol numeric; _st text;
  t_gross numeric := 0; t_ns numeric := 0; t_sale numeric := 0; t_val numeric := 0; t_short numeric := 0; t_surplus numeric := 0;
  m jsonb; _declared numeric; _disc numeric; _net numeric; _gap numeric; _exp_cash numeric; _cash_var numeric; _elec numeric; _fgap numeric; _await numeric;
  _overall text; _disc_flag boolean := false; alloc jsonb; _snap boolean;
  _ver_meter text; _ver_cash text; _ver_tender text; _ver_fiscal text; _ver_tank text; _oph numeric; _ogap numeric; _chg numeric; _cmp text; _est boolean; _mclose timestamptz;
  _und int; _und_disc numeric; _und_cash numeric; _appr int; _rej int;
begin
  select * into sh from public.shifts where id = _shift;
  if not found then raise exception 'Shift not found'; end if;
  select coalesce(x.fuel_variance_abs_litres, 0), coalesce(x.fuel_variance_pct, 0), coalesce(x.cash_variance_abs, 0), coalesce(x.sales_gap_abs, 0), coalesce(x.critical_multiplier, 5)
    into _abs_l, _pct_l, _abs_cash, _abs_sales, _mult
    from (select 1) one left join public.station_settings x on x.station_id = sh.station_id;

  -- tank shares: the snapshot taken when the shift opened; a shift from before snapshots uses the supply in effect at its opening
  select coalesce(jsonb_agg(jsonb_build_object('nozzle_id', z.nozzle_id, 'tank_id', z.tank_id, 'pct', z.allocation_pct) order by z.nozzle_id, z.tank_id), '[]'::jsonb)
    into alloc from public.shift_nozzle_tanks z where z.shift_id = sh.id;
  _snap := jsonb_array_length(alloc) > 0;
  if not _snap then
    select coalesce(jsonb_agg(jsonb_build_object('nozzle_id', x.nozzle_id, 'tank_id', x.tank_id, 'pct', x.allocation_pct) order by x.nozzle_id, x.tank_id), '[]'::jsonb)
      into alloc from public.nozzle_tank_assignments x join public.shift_nozzles sn on sn.nozzle_id = x.nozzle_id and sn.shift_id = sh.id
     where x.effective_from <= sh.opened_at and (x.effective_to is null or x.effective_to > sh.opened_at);
  end if;

  for nz in select n.id, n.code, n.rollover_modulus, n.product_id, p.code as product_code, p.name as product_name, pu.code as pump_code
              from public.shift_nozzles sn join public.nozzles n on n.id = sn.nozzle_id join public.fuel_products p on p.id = n.product_id join public.pumps pu on pu.id = n.pump_id
             where sn.shift_id = sh.id order by pu.code, n.code loop
    select count(*) filter (where kind = 'closing'), max(taken_at) filter (where kind = 'closing'), count(*) filter (where kind <> 'opening')
      into _nclose, _tclose, _n from public.pump_readings where shift_id = sh.id and nozzle_id = nz.id;
    if _nclose = 0 then raise exception 'Closing meter reading is missing for nozzle %', nz.code; end if;
    if _tclose < sh.opened_at then raise exception 'The closing reading of nozzle % is earlier than the opening of the shift', nz.code; end if;
    if exists (select 1 from public.pump_readings where shift_id = sh.id and nozzle_id = nz.id and kind = 'checkpoint' and taken_at > _tclose) then
      raise exception 'A checkpoint reading of nozzle % is later than its closing reading', nz.code; end if;
    if exists (select 1 from public.non_sale_dispensing d where d.shift_id = sh.id and d.nozzle_id = nz.id and d.voided_at is null and (d.occurred_at > _tclose or d.occurred_at < sh.opened_at)) then
      raise exception 'A non-sale entry of nozzle % is timed outside the shift (after its closing reading or before its opening)', nz.code; end if;
    if exists (select 1 from public.fuel_prices pr where pr.station_id = sh.station_id and pr.product_id = nz.product_id and pr.effective_from > sh.opened_at and pr.effective_from <= _tclose
                 and not exists (select 1 from public.pump_readings r where r.shift_id = sh.id and r.nozzle_id = nz.id and r.kind = 'checkpoint' and r.fuel_price_id = pr.id)) then
      raise exception 'The price of % changed during this shift; record a checkpoint meter reading for nozzle % at the price change', nz.product_name, nz.code; end if;
    select price_per_litre into _price from public.fuel_prices pr where pr.station_id = sh.station_id and pr.product_id = nz.product_id
       and pr.effective_from <= sh.opened_at and (pr.effective_to is null or pr.effective_to > sh.opened_at);
    if _price is null then raise exception 'No selling price was in effect for % when the shift opened', nz.product_name; end if;

    segs := '[]'::jsonb; g_tot := 0; ns_tot := 0; sale_tot := 0; val_tot := 0; i := 0;
    for rd in select * from public.pump_readings where shift_id = sh.id and nozzle_id = nz.id
               order by taken_at, case kind when 'opening' then 0 when 'checkpoint' then 1 else 2 end, recorded_at loop
      if rd.kind = 'opening' then prev := rd; continue; end if;
      i := i + 1; _evtype := null;
      select count(*) into _ec from public.meter_events e where e.nozzle_id = nz.id and e.status = 'approved' and e.event_type in ('rollover', 'reset', 'replacement')
         and e.occurred_at > prev.taken_at and e.occurred_at <= rd.taken_at;
      if _ec = 0 then
        g := rd.reading - prev.reading;
        if g < 0 then raise exception 'The reading of nozzle % went down from % to %; a rollover, reset or replacement must be recorded and approved first', nz.code, prev.reading, rd.reading; end if;
      elsif _ec = 1 then
        select * into ev from public.meter_events e where e.nozzle_id = nz.id and e.status = 'approved' and e.event_type in ('rollover', 'reset', 'replacement')
           and e.occurred_at > prev.taken_at and e.occurred_at <= rd.taken_at;
        _evtype := ev.event_type;
        if ev.event_type = 'rollover' then
          if nz.rollover_modulus is null then raise exception 'Rollover is not configured for nozzle %', nz.code; end if;
          g := rd.reading - prev.reading + nz.rollover_modulus;
          if rd.reading >= prev.reading or g < 0 or g >= nz.rollover_modulus then raise exception 'The rollover recorded for nozzle % does not match its readings', nz.code; end if;
        else
          if ev.previous_reading < prev.reading or rd.reading < ev.new_reading then raise exception 'The meter event readings of nozzle % are not continuous with its shift readings', nz.code; end if;
          g := (ev.previous_reading - prev.reading) + (rd.reading - ev.new_reading);
        end if;
      else
        raise exception 'Nozzle % has more than one meter event between two readings; record a checkpoint reading between them', nz.code;
      end if;
      select coalesce(sum(litres), 0) into ns from public.non_sale_dispensing d where d.shift_id = sh.id and d.nozzle_id = nz.id and d.voided_at is null
         and (i = 1 or d.occurred_at > prev.taken_at) and (i = _n or d.occurred_at <= rd.taken_at);
      sale := g - ns;
      if sale < 0 then raise exception 'Non-sale dispensing (% L) is greater than the litres dispensed (% L) on nozzle %', ns, g, nz.code; end if;
      val := round(sale * _price, 2);
      segs := segs || jsonb_build_object('from_reading', prev.reading::text, 'to_reading', rd.reading::text, 'from_at', prev.taken_at, 'to_at', rd.taken_at, 'to_kind', rd.kind,
        'meter_event', _evtype, 'gross_litres', g::text, 'non_sale_litres', ns::text, 'saleable_litres', sale::text, 'price', _price::text, 'value', val::text);
      g_tot := g_tot + g; ns_tot := ns_tot + ns; sale_tot := sale_tot + sale; val_tot := val_tot + val;
      if rd.fuel_price_id is not null then select price_per_litre into _price from public.fuel_prices where id = rd.fuel_price_id; end if;
      prev := rd;
    end loop;

    select count(*) into _na from jsonb_array_elements(alloc) x where x->>'nozzle_id' = nz.id::text;
    if _na = 0 then raise exception 'Nozzle % was not connected to a tank when this shift opened', nz.code; end if;
    if (select sum((x->>'pct')::numeric) from jsonb_array_elements(alloc) x where x->>'nozzle_id' = nz.id::text) <> 100 then
      raise exception 'The tank shares recorded for nozzle % do not total 100 percent', nz.code; end if;
    _left := g_tot; _k := 0;
    for asg in select (x->>'tank_id')::uuid as tank_id, (x->>'pct')::numeric as allocation_pct from jsonb_array_elements(alloc) x where x->>'nozzle_id' = nz.id::text order by x->>'tank_id' loop
      _k := _k + 1;
      q := case when _k = _na then _left else round(g_tot * asg.allocation_pct / 100, 3) end;   -- the last tank takes the remainder, so the litres are conserved exactly
      _left := _left - q;
      tank_disp := jsonb_set(tank_disp, array[asg.tank_id::text], to_jsonb(coalesce((tank_disp->>asg.tank_id::text)::numeric, 0) + q));
    end loop;
    for asg in select d.returned_to_tank_id as tank_id, sum(d.litres) as litres from public.non_sale_dispensing d
                where d.shift_id = sh.id and d.nozzle_id = nz.id and d.voided_at is null and d.kind = 'test_returned' group by 1 loop
      tank_ret := jsonb_set(tank_ret, array[asg.tank_id::text], to_jsonb(coalesce((tank_ret->>asg.tank_id::text)::numeric, 0) + asg.litres));
    end loop;
    pk := nz.product_id::text;
    prods := jsonb_set(prods, array[pk], jsonb_build_object('product_id', nz.product_id, 'code', nz.product_code, 'name', nz.product_name,
      'gross', coalesce((prods->pk->>'gross')::numeric, 0) + g_tot, 'non_sale', coalesce((prods->pk->>'non_sale')::numeric, 0) + ns_tot,
      'saleable', coalesce((prods->pk->>'saleable')::numeric, 0) + sale_tot, 'value', coalesce((prods->pk->>'value')::numeric, 0) + val_tot));
    nozzles := nozzles || jsonb_build_object('nozzle_id', nz.id, 'code', nz.code, 'pump_code', nz.pump_code, 'product_id', nz.product_id, 'product_code', nz.product_code,
      'gross_litres', g_tot::text, 'non_sale_litres', ns_tot::text, 'saleable_litres', sale_tot::text, 'expected_sales', val_tot::text, 'segments', segs,
      'tank_shares', (select jsonb_agg(jsonb_build_object('tank_id', x->>'tank_id', 'pct', x->>'pct') order by x->>'tank_id') from jsonb_array_elements(alloc) x where x->>'nozzle_id' = nz.id::text),
      'non_sale', (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from (select d.kind k, sum(d.litres)::text v from public.non_sale_dispensing d
                    where d.shift_id = sh.id and d.nozzle_id = nz.id and d.voided_at is null group by d.kind) z));
    t_gross := t_gross + g_tot; t_ns := t_ns + ns_tot; t_sale := t_sale + sale_tot; t_val := t_val + val_tot;
  end loop;
  if jsonb_array_length(nozzles) = 0 then raise exception 'This shift has no nozzles'; end if;

  -- ---------- verification per source: evidence counts only when it is attached to that source's own record
  _ver_meter := case when not exists (select 1 from public.pump_readings r where r.shift_id = sh.id and r.kind = 'closing' and not public.ops_has_evidence('pump_reading', r.id))
                     then 'evidence_attached' else 'manager_reported' end;
  _ver_cash := case when public.ops_has_evidence('cash_count', sh.id) then 'evidence_attached' else 'manager_reported' end;
  _ver_fiscal := case when public.ops_has_evidence('fiscal_report', sh.id) then 'evidence_attached' else 'manager_reported' end;
  _ver_tender := case when exists (select 1 from public.shift_money_records x where x.shift_id = sh.id and x.voided_at is null and x.decision is distinct from 'rejected' and x.category like 'sale\_%' and x.category <> 'sale_cash')
                       and not exists (select 1 from public.shift_money_records x where x.shift_id = sh.id and x.voided_at is null and x.decision is distinct from 'rejected' and x.category like 'sale\_%' and x.category <> 'sale_cash'
                                         and not public.ops_has_evidence('money_record', x.id))
                      then 'evidence_attached' else 'manager_reported' end;

  -- ---------- tanks: book expectation against the physical reading; the book is never overwritten
  for tk in select t.* from public.tanks t where t.station_id = sh.station_id
              and (tank_disp ? t.id::text or tank_ret ? t.id::text or exists (select 1 from public.tank_readings r where r.shift_id = sh.id and r.tank_id = t.id and r.kind = 'closing'))
             order by t.code loop
    disp := coalesce((tank_disp->>tk.id::text)::numeric, 0); ret := coalesce((tank_ret->>tk.id::text)::numeric, 0);
    select r.id, r.volume_litres, r.taken_at, r.method, r.dip_mm, r.above_safe_capacity into ph from public.tank_readings r where r.shift_id = sh.id and r.tank_id = tk.id and r.kind = 'closing';
    if not found then raise exception 'Closing physical reading is missing for tank %', tk.code; end if;
    if ph.taken_at < sh.opened_at then raise exception 'The closing reading of tank % is earlier than the opening of the shift', tk.code; end if;
    select coalesce(sum(x.quantity) filter (where x.occurred_at <= sh.opened_at), 0) as opening_book,
           coalesce(sum(x.quantity) filter (where x.occurred_at > sh.opened_at and x.movement_type = 'delivery'), 0) as received,
           coalesce(sum(x.quantity) filter (where x.occurred_at > sh.opened_at and x.movement_type = 'transfer_in'), 0) as transfer_in,
           coalesce(sum(x.quantity) filter (where x.occurred_at > sh.opened_at and x.movement_type = 'transfer_out'), 0) as transfer_out,
           coalesce(sum(x.quantity) filter (where x.occurred_at > sh.opened_at and x.movement_type in ('adjustment', 'opening_balance')), 0) as adjustments,
           coalesce(sum(x.quantity) filter (where x.occurred_at > sh.opened_at and x.movement_type in ('reversal', 'dispensing', 'return_to_tank')), 0) as other
      into mv from public.stock_movements x
     where x.tank_id = tk.id and x.occurred_at <= ph.taken_at
       and not (x.source_type = 'shift' and x.source_id = sh.id)
       and not exists (select 1 from public.stock_movements o where o.id = x.reverses_movement_id and o.source_type = 'shift' and o.source_id = sh.id);
    _win := mv.received + mv.transfer_in + mv.transfer_out + mv.adjustments + mv.other;
    _expected := mv.opening_book + _win - disp + ret;
    _var := ph.volume_litres - _expected;
    _tol := greatest(_abs_l, round(_pct_l / 100 * disp, 3));
    _st := public.ops_status(_var, _tol, _mult);
    if _st <> 'reconciled' then _disc_flag := true; end if;
    if _var < 0 then t_short := t_short + _var; else t_surplus := t_surplus + _var; end if;
    -- the gap this tank already carried when the shift opened, and how much it moved during the shift
    select r.volume_litres into _oph from public.tank_readings r where r.shift_id = sh.id and r.tank_id = tk.id and r.kind = 'opening';
    _ogap := _oph - mv.opening_book; _chg := _var - _ogap;
    -- is physical-against-book a valid comparison for this tank and this shift?
    _est := exists (select 1 from jsonb_array_elements(alloc) x where x->>'tank_id' = tk.id::text and (x->>'pct')::numeric < 100);
    select max(r.taken_at) into _mclose from public.pump_readings r where r.shift_id = sh.id and r.kind = 'closing'
       and r.nozzle_id in (select (x->>'nozzle_id')::uuid from jsonb_array_elements(alloc) x where x->>'tank_id' = tk.id::text);
    _cmp := case
      when exists (select 1 from public.shift_nozzle_tanks z join public.shifts o on o.id = z.shift_id
                    where z.tank_id = tk.id and o.id <> sh.id and o.opened_at < ph.taken_at and coalesce(o.closed_at, 'infinity'::timestamptz) > sh.opened_at
                      and (o.status in ('open', 'closing', 'correction_requested') or o.closed_at > ph.taken_at)) then 'overlapping_shift'
      when _est then 'estimated_allocation'
      when _mclose is not null and abs(extract(epoch from (ph.taken_at - _mclose))) > 1800 then 'cutoff_misaligned'
      else 'valid' end;
    _ver_tank := case when public.ops_has_evidence('tank_reading', ph.id) then 'evidence_attached' else 'manager_reported' end;
    tanks := tanks || jsonb_build_object('tank_id', tk.id, 'code', tk.code, 'product_id', tk.product_id,
      'opening_book', mv.opening_book::text, 'received', mv.received::text, 'transfer_in', mv.transfer_in::text, 'transfer_out', mv.transfer_out::text,
      'adjustments', mv.adjustments::text, 'other_movements', mv.other::text, 'gross_dispensed', disp::text, 'returned_to_tank', ret::text,
      'expected_book', _expected::text, 'physical', ph.volume_litres::text, 'physical_at', ph.taken_at, 'method', ph.method, 'dip_mm', ph.dip_mm::text,
      'above_safe_capacity', ph.above_safe_capacity, 'book_negative', _expected < 0, 'variance', _var::text, 'tolerance', _tol::text, 'throughput', disp::text,
      'variance_pct', case when disp > 0 then round(_var / disp * 100, 3)::text end, 'status', _st,
      'opening_physical', _oph::text, 'opening_gap', _ogap::text, 'change_in_shift', _chg::text,
      'allocation_basis', case when _est then 'estimated_share' else 'single_tank' end, 'share_source', case when _snap then 'snapshot_at_opening' else 'assignment_at_opening' end,
      'meter_cutoff_at', _mclose, 'comparison', _cmp);
    results := results || jsonb_build_object('source', 'fuel_stock', 'tank_id', tk.id, 'verification', _ver_tank, 'status', _st, 'unit', 'L', 'expected', _expected, 'actual', ph.volume_litres,
      'variance', _var, 'tolerance', _tol, 'denominator', disp, 'variance_pct', case when disp > 0 then round(_var / disp * 100, 4) end,
      'comparison', _cmp, 'opening_gap', _ogap, 'change_in_shift', _chg,
      'note', 'Gap at closing: physical closing stock minus expected book stock. A gap is a balance carried from reading to reading, not a new loss each shift; the change during this shift is shown beside it. Percentage of litres dispensed from this tank in the shift.'
        || case _cmp when 'estimated_allocation' then ' The litres drawn from this tank are an estimate from the configured shares of a nozzle supplied by several tanks, not a measurement.'
                     when 'overlapping_shift' then ' Another shift drew from this tank during the same period and its litres are not in the book at this cutoff, so this comparison is not valid on its own.'
                     when 'cutoff_misaligned' then ' The tank reading and the closing meter readings were taken more than 30 minutes apart, so the comparison is approximate.'
                     else '' end);
  end loop;

  -- ---------- money: tender allocation, cash custody and fiscal comparison are three separate comparisons
  -- a rejected declaration is left out; a declaration nobody has decided yet is counted and reported as undecided
  select coalesce(jsonb_object_agg(c.category, coalesce(s.total, 0)), '{}'::jsonb) into m
    from (select unnest(array['sale_cash','sale_mobile_money','sale_card','sale_bank_transfer','sale_credit','sale_other','sale_discount','debtor_collection_cash','prepayment_cash',
            'cash_transfer_in','cash_expense','cash_deposit','cash_transfer_out','cash_refund','debtor_collection_electronic','prepayment_electronic']) as category) c
    left join (select category, sum(amount) total from public.shift_money_records where shift_id = sh.id and voided_at is null and decision is distinct from 'rejected' group by category) s using (category);
  select count(*) filter (where decision is null), coalesce(sum(amount) filter (where decision is null and category = 'sale_discount'), 0),
         coalesce(sum(amount) filter (where decision is null and category in ('cash_expense', 'cash_refund')), 0),
         count(*) filter (where decision = 'approved'), count(*) filter (where decision = 'rejected')
    into _und, _und_disc, _und_cash, _appr, _rej
    from public.shift_money_records where shift_id = sh.id and voided_at is null and category in ('sale_discount', 'cash_expense', 'cash_refund');
  _declared := (m->>'sale_cash')::numeric + (m->>'sale_mobile_money')::numeric + (m->>'sale_card')::numeric + (m->>'sale_bank_transfer')::numeric + (m->>'sale_credit')::numeric + (m->>'sale_other')::numeric;
  _disc := (m->>'sale_discount')::numeric;
  _net := t_val - _disc;
  _gap := _declared - _net;
  _elec := (m->>'sale_mobile_money')::numeric + (m->>'sale_card')::numeric + (m->>'sale_bank_transfer')::numeric;
  _await := _elec + (m->>'cash_deposit')::numeric + (m->>'debtor_collection_electronic')::numeric + (m->>'prepayment_electronic')::numeric;
  if sh.counted_cash is null then raise exception 'Enter the closing cash count'; end if;
  _exp_cash := sh.opening_float + (m->>'sale_cash')::numeric + (m->>'debtor_collection_cash')::numeric + (m->>'prepayment_cash')::numeric + (m->>'cash_transfer_in')::numeric
             - (m->>'cash_expense')::numeric - (m->>'cash_deposit')::numeric - (m->>'cash_transfer_out')::numeric - (m->>'cash_refund')::numeric;
  _cash_var := sh.counted_cash - _exp_cash;

  results := results || jsonb_build_object('source', 'meter_sales', 'verification', _ver_meter, 'status', 'reconciled', 'unit', 'TZS', 'expected', t_val, 'actual', t_val, 'variance', 0, 'tolerance', 0,
    'note', 'Expected sales from meter movement at the prices in effect; the basis for the other comparisons');
  _st := public.ops_status(_gap, _abs_sales, _mult);
  if _st <> 'reconciled' then _disc_flag := true; end if;
  results := results || jsonb_build_object('source', 'tender_allocation', 'verification', _ver_tender, 'status', _st, 'unit', 'TZS', 'expected', _net, 'actual', _declared, 'variance', _gap, 'tolerance', _abs_sales,
    'note', 'Declared sales by payment type minus expected sales net of declared discounts'
      || case when _und_disc > 0 then '. Discounts of ' || _und_disc::numeric(20,2) || ' were declared but not approved by an authorised person.' else '' end);
  _st := public.ops_status(_cash_var, _abs_cash, _mult);
  if _st <> 'reconciled' then _disc_flag := true; end if;
  results := results || jsonb_build_object('source', 'cash', 'verification', _ver_cash, 'status', _st, 'unit', 'TZS', 'expected', _exp_cash, 'actual', sh.counted_cash, 'variance', _cash_var, 'tolerance', _abs_cash,
    'note', 'Counted closing cash minus expected closing cash'
      || case when _und_cash > 0 then '. Expenses and refunds of ' || _und_cash::numeric(20,2) || ' were declared but not approved by an authorised person.' else '' end);
  if sh.fiscal_total is null then
    results := results || jsonb_build_object('source', 'fiscal', 'verification', 'unavailable', 'status', 'unavailable', 'unit', 'TZS', 'expected', _net,
      'note', 'No fiscal total was recorded for this shift, so no fiscal comparison was made');
  else
    _fgap := sh.fiscal_total - _net;
    _st := public.ops_status(_fgap, _abs_sales, _mult);
    if _st <> 'reconciled' then _disc_flag := true; end if;
    results := results || jsonb_build_object('source', 'fiscal', 'verification', case when _st = 'reconciled' then _ver_fiscal else 'inconsistent' end, 'status', _st, 'unit', 'TZS',
      'expected', _net, 'actual', sh.fiscal_total, 'variance', _fgap, 'tolerance', _abs_sales,
      'note', 'Fiscal total entered by the station (reference ' || coalesce(sh.fiscal_reference, '-') || ') minus expected net sales; an independent comparison, never added to sales');
  end if;
  if _await > 0 then
    results := results || jsonb_build_object('source', 'settlement', 'verification', 'awaiting_verification', 'status', 'pending_verification', 'unit', 'TZS', 'expected', _await,
      'note', 'Electronic sales, bank deposits, and debt collections and prepayments paid electronically, as reported by the station. Each amount appears once. Bank and mobile money statements are not connected, so none of it is independently verified; an attached slip is evidence of a claim, not proof of payment.');
  end if;

  select case when bool_or(e->>'status' = 'critical_exception') then 'critical_exception'
              when bool_or(e->>'status' = 'unresolved_discrepancy') then 'unresolved_discrepancy'
              when bool_or(e->>'status' in ('pending_verification', 'unavailable')) then 'pending_verification'
              else 'reconciled' end into _overall from jsonb_array_elements(results) e;

  return jsonb_build_object(
    'ok', true, 'formula_version', 'gofuel-verify-2',
    'shift', jsonb_build_object('id', sh.id, 'name', sh.name, 'business_date', sh.business_date, 'opened_at', sh.opened_at, 'report_version', sh.report_version, 'station_id', sh.station_id),
    'nozzles', nozzles,
    'products', (select coalesce(jsonb_agg(jsonb_build_object('product_id', v->>'product_id', 'code', v->>'code', 'name', v->>'name', 'gross_litres', v->>'gross',
                   'non_sale_litres', v->>'non_sale', 'saleable_litres', v->>'saleable', 'expected_sales', v->>'value') order by v->>'code'), '[]'::jsonb) from jsonb_each(prods) as x(k, v)),
    'tanks', tanks,
    'money', (select jsonb_object_agg(k, (v #>> '{}')::numeric(20,2)::text) from jsonb_each(m) as x(k, v)) || jsonb_build_object(
      'opening_float', sh.opening_float::text, 'declared_sales', _declared::numeric(20,2)::text, 'discounts', _disc::numeric(20,2)::text, 'expected_net_sales', _net::numeric(20,2)::text,
      'sales_gap', _gap::numeric(20,2)::text, 'electronic_total', _elec::numeric(20,2)::text, 'expected_cash', _exp_cash::numeric(20,2)::text, 'counted_cash', sh.counted_cash::text,
      'cash_variance', _cash_var::numeric(20,2)::text, 'fiscal_total', sh.fiscal_total::text, 'fiscal_gap', _fgap::numeric(20,2)::text, 'fiscal_reference', sh.fiscal_reference,
      'discounts_declared_not_approved', _und_disc::numeric(20,2)::text, 'cash_out_declared_not_approved', _und_cash::numeric(20,2)::text, 'awaiting_settlement', _await::numeric(20,2)::text),
    'declarations', jsonb_build_object('undecided', _und, 'approved', _appr, 'rejected', _rej,
      'note', 'Discounts, cash expenses and refunds are declarations by the person who recorded them until another signed-in person with the approval right approves or rejects each one.'),
    'totals', jsonb_build_object('gross_litres', t_gross::numeric(20,3)::text, 'non_sale_litres', t_ns::numeric(20,3)::text, 'saleable_litres', t_sale::numeric(20,3)::text,
      'expected_sales', t_val::numeric(20,2)::text, 'declared_sales', _declared::numeric(20,2)::text, 'sales_gap', _gap::numeric(20,2)::text,
      'expected_cash', _exp_cash::numeric(20,2)::text, 'counted_cash', sh.counted_cash::text, 'cash_variance', _cash_var::numeric(20,2)::text,
      'fuel_shortage_litres', t_short::numeric(20,3)::text, 'fuel_surplus_litres', t_surplus::numeric(20,3)::text),
    'tolerances', jsonb_build_object('fuel_abs_litres', _abs_l::text, 'fuel_pct_of_throughput', _pct_l::text, 'cash_abs', _abs_cash::text, 'sales_abs', _abs_sales::text, 'critical_multiplier', _mult::text),
    'results', (select jsonb_agg(e || jsonb_build_object('expected', (e->>'expected'), 'actual', (e->>'actual'), 'variance', (e->>'variance'), 'tolerance', (e->>'tolerance'),
                  'denominator', (e->>'denominator'), 'variance_pct', (e->>'variance_pct'), 'opening_gap', (e->>'opening_gap'), 'change_in_shift', (e->>'change_in_shift'))) from jsonb_array_elements(results) e),
    'overall_status', _overall, 'has_discrepancy', _disc_flag);
end $$;

-- ============ DISCREPANCY CASES: original figure, current figure, history of every run (finding 4) ============
alter table public.discrepancy_cases
  add column original_amount numeric(20,2), add column original_litres numeric(14,3), add column original_severity text,
  add column current_state text not null default 'outstanding' check (current_state in ('outstanding', 'within_tolerance', 'source_unavailable', 'stale')),
  add column current_run_id uuid references public.reconciliation_runs (id) on delete restrict,
  add column current_verification text, add column current_checked_at timestamptz,
  add column reopened_count integer not null default 0, add column last_reopened_at timestamptz;
create index discrepancy_cases_current_run_idx on public.discrepancy_cases (current_run_id);
alter table public.discrepancy_cases drop constraint discrepancy_cases_status_check;
alter table public.discrepancy_cases add constraint discrepancy_cases_status_check check (status in ('open', 'assigned', 'awaiting_closure', 'closed'));
alter table public.discrepancy_cases drop constraint discrepancy_cases_resolution_check;
alter table public.discrepancy_cases add constraint discrepancy_cases_resolution_check check (resolution in ('explained', 'approved_adjustment', 'no_action_needed', 'escalated', 'corrected_at_source'));
alter table public.discrepancy_case_events drop constraint discrepancy_case_events_event_type_check;
alter table public.discrepancy_case_events add constraint discrepancy_case_events_event_type_check
  check (event_type in ('opened', 'updated', 'assigned', 'comment', 'evidence', 'closed', 'reopened', 'recalculated', 'awaiting_closure', 'carried', 'stale'));
comment on column public.discrepancy_cases.amount is 'Current outstanding amount. The figure the case was opened with is original_amount and never changes.';
comment on column public.discrepancy_cases.litres is 'Current outstanding litres. The figure the case was opened with is original_litres and never changes.';

create function public.discrepancy_case_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then raise exception 'Discrepancy cases cannot be deleted'; end if;
  if (old.original_severity is not null and (new.original_amount is distinct from old.original_amount or new.original_litres is distinct from old.original_litres
        or new.original_severity is distinct from old.original_severity))
     or new.source_type <> old.source_type or new.source_id <> old.source_id or new.source_key <> old.source_key or new.case_type <> old.case_type
     or new.station_id <> old.station_id or new.opened_at <> old.opened_at or new.opened_by is distinct from old.opened_by then
    raise exception 'The original figures and source of a case cannot be changed';
  end if;
  return new;
end $$;
create trigger discrepancy_cases_guard before update or delete on public.discrepancy_cases for each row execute function public.discrepancy_case_guard();

-- Opens one case per source and type (deliveries, transfers, stock, safety). A retry finds the same case.
create or replace function public.ops_open_case(_s public.stations, _type text, _severity text, _source_type text, _source_id uuid, _source_key text,
  _title text, _summary text, _amount numeric default null, _litres numeric default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases; _hours int; a uuid := public.ops_actor();
begin
  select * into c from public.discrepancy_cases where station_id = _s.id and case_type = _type and source_type = _source_type and source_key = _source_key for update;
  if found then
    if c.amount is distinct from _amount or c.litres is distinct from _litres or c.severity <> _severity then
      update public.discrepancy_cases set amount = _amount, litres = _litres, severity = _severity, summary = _summary, current_checked_at = now(), row_version = row_version + 1 where id = c.id;
      insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
      values (_s.organization_id, _s.id, c.id, 'updated', a, 'Figures changed after the source was recalculated',
              jsonb_build_object('amount', _amount::text, 'litres', _litres::text, 'severity', _severity));
    end if;
    return c.id;
  end if;
  select coalesce((select case_response_hours from public.station_settings where station_id = _s.id), 48) into _hours;
  insert into public.discrepancy_cases (organization_id, legal_entity_id, station_id, case_type, severity, source_type, source_id, source_key, title, summary, amount, litres, opened_by, response_due_at,
    original_amount, original_litres, original_severity, current_checked_at)
  values (_s.organization_id, _s.legal_entity_id, _s.id, _type, _severity, _source_type, _source_id, _source_key, _title, _summary, _amount, _litres, a,
          now() + make_interval(hours => case when _severity = 'critical' then least(_hours, 4) else _hours end), _amount, _litres, _severity, now())
  returning * into c;
  insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note)
  values (_s.organization_id, _s.id, c.id, 'opened', a, _summary);
  return c.id;
end $$;

-- Brings the case of one comparison of a shift in line with a new reconciliation run.
--   _state: 'discrepancy' (beyond tolerance), 'within' (zero or within tolerance), 'unavailable' (the source cannot be compared).
-- The original figures never change; the current figures, the run they come from and one history entry per run are recorded.
-- A case is never closed here: a corrected case waits for an independent reviewer; a closed case reopens when a
-- discrepancy beyond tolerance comes back.
create function public.ops_case_sync(_s public.stations, _sh public.shifts, _type text, _key text, _title text, _summary text, _state text, _severity text,
  _amount numeric, _litres numeric, _run uuid, _run_version integer, _verification text) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases; _hours int; a uuid := public.ops_actor(); _status text; _cur text; _note text; _reopened boolean := false;
begin
  select coalesce((select case_response_hours from public.station_settings where station_id = _s.id), 48) into _hours;
  select * into c from public.discrepancy_cases where station_id = _s.id and case_type = _type and source_type = 'shift' and source_key = _key for update;
  if not found then
    if _state <> 'discrepancy' then return null; end if;
    insert into public.discrepancy_cases (organization_id, legal_entity_id, station_id, case_type, severity, source_type, source_id, source_key, title, summary, amount, litres, opened_by, response_due_at,
      original_amount, original_litres, original_severity, current_state, current_run_id, current_verification, current_checked_at)
    values (_s.organization_id, _s.legal_entity_id, _s.id, _type, _severity, 'shift', _sh.id, _key, _title, _summary, _amount, _litres, a,
            now() + make_interval(hours => case when _severity = 'critical' then least(_hours, 4) else _hours end), _amount, _litres, _severity, 'outstanding', _run, _verification, now())
    returning * into c;
    insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
    values (_s.organization_id, _s.id, c.id, 'opened', a, _summary, jsonb_build_object('run_id', _run, 'run_version', _run_version, 'report_version', _sh.report_version,
      'amount', _amount::text, 'litres', _litres::text, 'severity', _severity));
    return c.id;
  end if;
  if c.current_run_id = _run then return c.id; end if;      -- the same run again: nothing to record
  _status := c.status;
  if _state = 'discrepancy' then
    _cur := 'outstanding';
    if c.status = 'closed' then
      _status := 'open'; _reopened := true;
      _note := 'A difference beyond tolerance came back when the report was recalculated (run ' || _run_version || '). The case is reopened for an independent reviewer; its earlier closure stays in the history.';
    elsif c.status = 'awaiting_closure' then
      _status := case when c.assigned_to is not null then 'assigned' else 'open' end;
      _note := 'A difference beyond tolerance is present again in run ' || _run_version || '. The case is no longer awaiting closure.';
    else
      _note := 'Recalculated in run ' || _run_version || '; the difference is still beyond tolerance.';
    end if;
  elsif _state = 'within' then
    _cur := 'within_tolerance';
    if c.status in ('open', 'assigned') then
      _status := 'awaiting_closure';
      _note := 'Run ' || _run_version || ' no longer shows a difference beyond tolerance. The case now waits for an independent reviewer to close it. This is a corrected record; it is not recovered money or fuel.';
    else
      _note := 'Recalculated in run ' || _run_version || '; the difference is zero or within tolerance.';
    end if;
  else
    _cur := 'source_unavailable';
    _note := 'In run ' || _run_version || ' this comparison could not be made because its source is not available. Nothing is resolved by that; the case stays as it was and keeps its last known figure.';
  end if;
  update public.discrepancy_cases set
    amount = case when _state = 'unavailable' then amount else _amount end, litres = case when _state = 'unavailable' then litres else _litres end,
    severity = case when _state = 'discrepancy' then _severity else severity end, summary = case when _state = 'discrepancy' then _summary else summary end,
    status = _status, current_state = _cur, current_run_id = _run, current_verification = _verification, current_checked_at = now(),
    closed_by = case when _reopened then null else closed_by end, closed_at = case when _reopened then null else closed_at end,
    closure_reason = case when _reopened then null else closure_reason end, resolution = case when _reopened then null else resolution end,
    reopened_count = reopened_count + case when _reopened then 1 else 0 end, last_reopened_at = case when _reopened then now() else last_reopened_at end,
    response_due_at = case when _reopened then now() + make_interval(hours => case when _severity = 'critical' then least(_hours, 4) else _hours end) else response_due_at end,
    row_version = row_version + 1
   where id = c.id;
  insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
  values (_s.organization_id, _s.id, c.id, case when _reopened then 'reopened' when _status = 'awaiting_closure' and c.status <> 'awaiting_closure' then 'awaiting_closure' else 'recalculated' end, a, _note,
    jsonb_build_object('run_id', _run, 'run_version', _run_version, 'report_version', _sh.report_version, 'state', _cur, 'automatic', true,
      'amount', case when _state = 'unavailable' then null else _amount::text end, 'litres', case when _state = 'unavailable' then null else _litres::text end,
      'previous_amount', c.amount::text, 'previous_litres', c.litres::text, 'previous_status', c.status, 'status', _status));
  return c.id;
end $$;

-- Marks the open cases of a shift as stale: their figures are from a report that is being corrected or must be reconciled again.
create function public.ops_cases_stale(_shift uuid, _note text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases;
begin
  for c in select * from public.discrepancy_cases x where x.source_type = 'shift' and x.source_id = _shift and x.status <> 'closed' and x.current_state <> 'stale' for update loop
    update public.discrepancy_cases set current_state = 'stale', current_checked_at = now(), row_version = row_version + 1 where id = c.id;
    insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
    values (c.organization_id, c.station_id, c.id, 'stale', public.ops_actor(), _note, jsonb_build_object('automatic', true, 'previous_state', c.current_state));
  end loop;
end $$;

create or replace function public.ops_write_run(_sh public.shifts, _calc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare _run uuid; _rv integer; s public.stations; e jsonb; tkj jsonb; _sev text; _state text; tkcode text; c public.discrepancy_cases; _carried uuid; _key text; _seen text[] := '{}';
begin
  select * into s from public.stations where id = _sh.station_id;
  update public.reconciliation_runs set is_current = false where shift_id = _sh.id and is_current;
  _rv := coalesce((select max(run_version) from public.reconciliation_runs where shift_id = _sh.id), 0) + 1;
  insert into public.reconciliation_runs (organization_id, legal_entity_id, station_id, shift_id, business_date, report_version, run_version, formula_version, computed_by, result, overall_status)
  values (_sh.organization_id, _sh.legal_entity_id, _sh.station_id, _sh.id, _sh.business_date, _sh.report_version, _rv, _calc->>'formula_version', public.ops_actor(), _calc, _calc->>'overall_status')
  returning id into _run;
  insert into public.reconciliation_results (organization_id, station_id, run_id, source, tank_id, verification, status, unit, expected, actual, variance, tolerance, denominator, variance_pct, note)
  select _sh.organization_id, _sh.station_id, _run, x->>'source', (x->>'tank_id')::uuid, x->>'verification', x->>'status', x->>'unit', (x->>'expected')::numeric, (x->>'actual')::numeric,
         (x->>'variance')::numeric, (x->>'tolerance')::numeric, (x->>'denominator')::numeric, (x->>'variance_pct')::numeric, x->>'note'
    from jsonb_array_elements(_calc->'results') x;

  for e in select * from jsonb_array_elements(_calc->'results') loop
    continue when e->>'source' not in ('fuel_stock', 'cash', 'tender_allocation', 'fiscal');
    _state := case when e->>'status' in ('unresolved_discrepancy', 'critical_exception') then 'discrepancy'
                   when e->>'status' in ('reconciled', 'reconciled_with_approved_adjustment') then 'within' else 'unavailable' end;
    _sev := case when e->>'status' = 'critical_exception' then 'critical' else 'high' end;
    if e->>'source' = 'fuel_stock' then
      _key := _sh.id::text || ':tank:' || (e->>'tank_id');
      select code into tkcode from public.tanks where id = (e->>'tank_id')::uuid;
      -- A gap that was already there when the shift opened, and did not move beyond tolerance during it, is the same
      -- shortage or surplus as before: it is carried on the case that already tracks this tank, not opened a second time.
      _carried := null;
      if not exists (select 1 from public.discrepancy_cases x where x.station_id = s.id and x.case_type = 'fuel_variance' and x.source_type = 'shift' and x.source_key = _key)
         and (_state = 'within' or (_state = 'discrepancy' and (e->>'change_in_shift') is not null and abs((e->>'change_in_shift')::numeric) <= (e->>'tolerance')::numeric)) then
        select x.id into _carried from public.discrepancy_cases x join public.shifts o on o.id = x.source_id
         where x.station_id = s.id and x.case_type = 'fuel_variance' and x.source_type = 'shift' and x.source_key like '%:tank:' || (e->>'tank_id')
           and x.status <> 'closed' and o.opened_at < _sh.opened_at order by o.opened_at desc limit 1;
      end if;
      if _carried is not null and _state = 'discrepancy' then
        update public.discrepancy_cases set litres = (e->>'variance')::numeric, current_state = 'outstanding', current_checked_at = now(), current_verification = e->>'verification',
          status = case when status = 'awaiting_closure' then case when assigned_to is not null then 'assigned' else 'open' end else status end, row_version = row_version + 1 where id = _carried;
        insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
        values (s.organization_id, s.id, _carried, 'carried', public.ops_actor(),
          'The gap in tank ' || tkcode || ' was still present at the close of shift ' || _sh.name || ' ' || _sh.business_date::text || ': ' || (e->>'variance') || ' L, changed by ' || (e->>'change_in_shift')
            || ' L during that shift. It is the same gap carried forward, not an additional one.',
          jsonb_build_object('automatic', true, 'shift_id', _sh.id, 'run_id', _run, 'run_version', _rv, 'litres', e->>'variance', 'change_in_shift', e->>'change_in_shift'));
      elsif _carried is not null then
        -- the tank is back within tolerance at a later close: the earlier case waits for an independent reviewer, it is not closed here
        update public.discrepancy_cases set litres = (e->>'variance')::numeric, current_state = 'within_tolerance', current_checked_at = now(), current_verification = e->>'verification',
          status = case when status in ('open', 'assigned') then 'awaiting_closure' else status end, row_version = row_version + 1 where id = _carried;
        insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
        values (s.organization_id, s.id, _carried, 'awaiting_closure', public.ops_actor(),
          'At the close of shift ' || _sh.name || ' ' || _sh.business_date::text || ' the gap in tank ' || tkcode || ' is ' || (e->>'variance') || ' L, within tolerance. The case now waits for an independent reviewer to close it. This is a corrected or changed record; it is not recovered fuel.',
          jsonb_build_object('automatic', true, 'shift_id', _sh.id, 'run_id', _run, 'run_version', _rv, 'litres', e->>'variance', 'state', 'within_tolerance'));
      else
        perform public.ops_case_sync(s, _sh, 'fuel_variance', _key, 'Fuel variance in tank ' || tkcode || ' — ' || _sh.name || ' ' || _sh.business_date::text,
          'Physical closing stock is ' || (e->>'actual') || ' L against ' || (e->>'expected') || ' L expected by the book (' || (e->>'variance') || ' L, tolerance ' || (e->>'tolerance')
            || ' L). The gap when the shift opened was ' || coalesce(e->>'opening_gap', 'not known') || ' L and it changed by ' || coalesce(e->>'change_in_shift', 'an unknown amount') || ' L during the shift.'
            || ' This is a difference to explain, not a conclusion: check readings, calibration, deliveries, timing and temperature before anything else. If a leak is suspected, report it as a safety incident.',
          _state, _sev, null, (e->>'variance')::numeric, _run, _rv, e->>'verification');
      end if;
      _seen := _seen || ('fuel_variance|' || _key);
    elsif e->>'source' = 'cash' then
      perform public.ops_case_sync(s, _sh, 'cash_variance', _sh.id::text, 'Cash variance — ' || _sh.name || ' ' || _sh.business_date::text,
        'Counted cash is ' || (e->>'actual') || ' against ' || (e->>'expected') || ' expected (' || (e->>'variance') || ', tolerance ' || (e->>'tolerance') || '). Review the cash records, deposits and expenses of the shift.',
        _state, _sev, (e->>'variance')::numeric, null, _run, _rv, e->>'verification');
      _seen := _seen || ('cash_variance|' || _sh.id::text);
    elsif e->>'source' = 'tender_allocation' then
      perform public.ops_case_sync(s, _sh, 'sales_gap', _sh.id::text, 'Sales allocation gap — ' || _sh.name || ' ' || _sh.business_date::text,
        'Sales declared by payment type total ' || (e->>'actual') || ' against ' || (e->>'expected') || ' expected from the meters (' || (e->>'variance') || ', tolerance ' || (e->>'tolerance') || ').',
        _state, _sev, (e->>'variance')::numeric, null, _run, _rv, e->>'verification');
      _seen := _seen || ('sales_gap|' || _sh.id::text);
    else
      perform public.ops_case_sync(s, _sh, 'fiscal_mismatch', _sh.id::text, 'Fiscal total differs — ' || _sh.name || ' ' || _sh.business_date::text,
        'The fiscal total entered is ' || coalesce(e->>'actual', 'not available') || ' against ' || (e->>'expected') || ' expected from the meters (' || coalesce(e->>'variance', 'no comparison') || ').',
        _state, _sev, (e->>'variance')::numeric, null, _run, _rv, e->>'verification');
      _seen := _seen || ('fiscal_mismatch|' || _sh.id::text);
    end if;
  end loop;
  -- a case of this shift whose comparison is no longer in the calculation at all: the source is unavailable, not resolved
  for c in select * from public.discrepancy_cases x where x.source_type = 'shift' and x.source_id = _sh.id and x.case_type in ('fuel_variance', 'cash_variance', 'sales_gap', 'fiscal_mismatch')
              and not (x.case_type || '|' || x.source_key = any(_seen)) loop
    perform public.ops_case_sync(s, _sh, c.case_type, c.source_key, c.title, c.summary, 'unavailable', c.severity, null, null, _run, _rv, 'unavailable');
  end loop;
  -- safety: a closing reading above the safe working capacity is escalated, never treated as normal
  for tkj in select * from jsonb_array_elements(_calc->'tanks') loop
    if (tkj->>'above_safe_capacity')::boolean then
      perform public.ops_open_case(s, 'tank_over_safe_capacity', 'critical', 'shift', _sh.id, _sh.id::text || ':tank:' || (tkj->>'tank_id'),
        'Tank ' || (tkj->>'code') || ' is above its safe working capacity',
        'The closing reading of tank ' || (tkj->>'code') || ' (' || (tkj->>'physical') || ' L) is above its safe working capacity. Follow the site emergency procedure now and arrange an inspection by a qualified person. GoFuel AI does not conclude what caused it.',
        null, (tkj->>'physical')::numeric);
    end if;
    if (tkj->>'book_negative')::boolean then
      perform public.ops_open_case(s, 'negative_book_stock', 'high', 'shift', _sh.id, _sh.id::text || ':tank:' || (tkj->>'tank_id'),
        'Book stock of tank ' || (tkj->>'code') || ' is below zero',
        'The book expects ' || (tkj->>'expected_book') || ' L in tank ' || (tkj->>'code') || ' at the close of shift ' || _sh.name || ' ' || _sh.business_date::text
          || '. A tank cannot hold less than nothing, so a delivery, transfer, opening balance or reading is missing or wrong. Review the records; this is not a conclusion about anyone.',
        null, (tkj->>'expected_book')::numeric);
    end if;
  end loop;
  return _run;
end $$;

-- ============ CASE WORK: only people who may see that kind of case, never the person whose report raised it ============
create or replace function public.case_assign(_case uuid, _assignee uuid, _due timestamptz default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases; s public.stations;
begin
  select * into c from public.discrepancy_cases where id = _case;
  s := public.ops_station(c.station_id, array['assurance.update', 'operations.approve']);
  perform public.ops_require(s.id, public.case_view_perms(c.case_type), 'Your role does not allow working on this kind of case');
  if c.status = 'closed' then raise exception 'This case is closed'; end if;
  if not exists (select 1 from public.organization_members m where m.user_id = _assignee and m.organization_id = c.organization_id and m.status = 'active') then
    raise exception 'The reviewer must be an active member of this organization'; end if;
  if not (public.user_can(_assignee, s.id, array['assurance.update', 'operations.approve']) and public.user_can(_assignee, s.id, public.case_view_perms(c.case_type))) then
    raise exception 'The reviewer must be someone who may review this kind of case at this station'; end if;
  update public.discrepancy_cases set assigned_to = _assignee, status = case when status = 'awaiting_closure' then status else 'assigned' end,
    response_due_at = coalesce(_due, response_due_at), row_version = row_version + 1 where id = c.id;
  insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, data)
  values (c.organization_id, c.station_id, c.id, 'assigned', public.ops_actor(), jsonb_build_object('assigned_to', _assignee, 'response_due_at', coalesce(_due, c.response_due_at)));
end $$;

create or replace function public.case_comment(_case uuid, _note text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases; s public.stations;
begin
  select * into c from public.discrepancy_cases where id = _case;
  s := public.ops_station(c.station_id, array['assurance.update', 'operations.approve', 'operations.update', 'inventory.update', 'cash.update', 'sales.update']);
  perform public.ops_require(s.id, public.case_view_perms(c.case_type), 'Your role does not allow working on this kind of case');
  if nullif(btrim(_note), '') is null then raise exception 'Write a note'; end if;
  insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note)
  values (c.organization_id, c.station_id, c.id, 'comment', public.ops_actor(), btrim(_note));
end $$;

create or replace function public.case_close(_case uuid, _resolution text, _reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases; s public.stations; a uuid := public.ops_actor();
begin
  select * into c from public.discrepancy_cases where id = _case for update;
  s := public.ops_station(c.station_id, array['assurance.update', 'operations.approve']);
  perform public.ops_require(s.id, public.case_view_perms(c.case_type), 'Your role does not allow working on this kind of case');
  if c.status = 'closed' then raise exception 'This case is already closed'; end if;
  if c.opened_by = a or (c.source_type = 'shift' and exists (select 1 from public.shifts x where x.id = c.source_id and x.submitted_by = a)) then
    raise exception 'You cannot close a case raised by your own report'; end if;
  if _resolution is null or _resolution not in ('explained', 'approved_adjustment', 'no_action_needed', 'escalated', 'corrected_at_source') then raise exception 'Choose how the case was resolved'; end if;
  if _resolution = 'corrected_at_source' and c.current_state <> 'within_tolerance' then
    raise exception 'This case still shows a difference beyond tolerance, or its figures are not current; it cannot be closed as corrected'; end if;
  if nullif(btrim(_reason), '') is null then raise exception 'Give the reason for closing'; end if;
  update public.discrepancy_cases set status = 'closed', closed_by = a, closed_at = now(), closure_reason = btrim(_reason), resolution = _resolution, row_version = row_version + 1 where id = c.id;
  insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
  values (c.organization_id, c.station_id, c.id, 'closed', a, btrim(_reason),
    jsonb_build_object('resolution', _resolution, 'state_at_closure', c.current_state, 'amount_at_closure', c.amount::text, 'litres_at_closure', c.litres::text, 'previous_status', c.status));
end $$;

create or replace function public.case_reopen(_case uuid, _reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases; s public.stations;
begin
  select * into c from public.discrepancy_cases where id = _case for update;
  s := public.ops_station(c.station_id, array['assurance.update', 'operations.approve']);
  perform public.ops_require(s.id, public.case_view_perms(c.case_type), 'Your role does not allow working on this kind of case');
  if c.status <> 'closed' then raise exception 'This case is not closed'; end if;
  if nullif(btrim(_reason), '') is null then raise exception 'Give the reason for reopening'; end if;
  update public.discrepancy_cases set status = 'open', closed_by = null, closed_at = null, closure_reason = null, resolution = null,
    reopened_count = reopened_count + 1, last_reopened_at = now(), row_version = row_version + 1 where id = c.id;
  insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
  values (c.organization_id, c.station_id, c.id, 'reopened', public.ops_actor(), btrim(_reason), jsonb_build_object('automatic', false));
end $$;

-- ============ SUBMIT, REVIEW, REOPEN, RE-RECONCILE (findings 3, 5, 6) ============
create or replace function public.shift_submit(_shift uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations; calc jsonb; _run uuid; _closed timestamptz; e jsonb; tz text; _start time; _late_h int; r record; _ver text; _st uuid;
begin
  select station_id into _st from public.shifts where id = _shift;
  s := public.ops_station(_st, array['operations.submit']);
  perform public.ops_lock_station(s.id);
  select * into sh from public.shifts where id = _shift for update;
  if sh.status in ('submitted', 'under_review', 'approved', 'locked') then
    select id into _run from public.reconciliation_runs where shift_id = sh.id and is_current;
    return _run;                                             -- a retry returns the same result and writes nothing
  end if;
  calc := public.shift_calc(sh.id);
  if (calc->>'has_discrepancy')::boolean and nullif(btrim(sh.variance_explanation), '') is null then raise exception 'Explain the variances before submitting'; end if;
  for r in select n.code, c.reading as closing, (select o.reading from public.pump_readings o join public.shifts x on x.id = o.shift_id
                    where o.nozzle_id = n.id and o.kind = 'opening' and x.id <> sh.id and x.opened_at > sh.opened_at order by x.opened_at limit 1) as later
             from public.shift_nozzles sn join public.nozzles n on n.id = sn.nozzle_id
             join public.pump_readings c on c.shift_id = sn.shift_id and c.nozzle_id = sn.nozzle_id and c.kind = 'closing' where sn.shift_id = sh.id loop
    if r.later is not null and r.later <> r.closing then
      raise exception 'The closing reading of nozzle % is the opening reading (%) of a later shift and cannot change; record a meter event instead', r.code, r.later; end if;
  end loop;
  select greatest((select max(taken_at) from public.pump_readings where shift_id = sh.id and kind = 'closing'),
                  (select max(taken_at) from public.tank_readings where shift_id = sh.id and kind = 'closing')) into _closed;
  _ver := 'v' || sh.report_version || ':';
  for e in select * from jsonb_array_elements(calc->'tanks') loop
    if (e->>'gross_dispensed')::numeric > 0 then
      perform public.ops_move((e->>'tank_id')::uuid, 'dispensing', -(e->>'gross_dispensed')::numeric, _closed, 'shift', sh.id, _ver || 'disp', 'Gross litres dispensed in shift ' || sh.name);
    end if;
    if (e->>'returned_to_tank')::numeric > 0 then
      perform public.ops_move((e->>'tank_id')::uuid, 'return_to_tank', (e->>'returned_to_tank')::numeric, _closed, 'shift', sh.id, _ver || 'ret', 'Test fuel returned to tank in shift ' || sh.name);
    end if;
  end loop;
  select o.timezone, coalesce(st.business_day_start, time '00:00'), coalesce(st.late_report_hours, 12) into tz, _start, _late_h
    from public.organizations o left join public.station_settings st on st.station_id = sh.station_id where o.id = sh.organization_id;
  update public.shifts set status = 'submitted', submitted_at = now(), submitted_by = public.ops_actor(), closed_at = _closed, reviewed_by = null, reviewed_at = null, needs_rereconciliation = false,
    is_late = now() > ((sh.business_date + 1 + _start) at time zone tz) + make_interval(hours => _late_h)
   where id = sh.id;
  update public.shift_nozzles set is_active = false where shift_id = sh.id;
  perform public.ops_history(sh, 'submitted');
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id)
  values (sh.organization_id, sh.legal_entity_id, sh.station_id, 'shift', sh.id, 'submitted', public.ops_actor());
  _run := public.ops_write_run(sh, calc);
  return _run;
end $$;

-- Sends a report back for correction. Its stock movements are reversed, its queued accounting events are superseded
-- (kept, never deleted), a new report version starts, and every later report at the station is made to depend on the
-- correction: an approval given to a later report is withdrawn and its accounting events superseded, so that no active
-- event can point at figures that are no longer current. A later report that is locked blocks the correction.
create or replace function public.ops_reopen(_sh public.shifts, _reason text) returns void
language plpgsql security definer set search_path = public as $$
declare x public.shifts;
begin
  if exists (select 1 from public.shifts l where l.station_id = _sh.station_id and l.opened_at > _sh.opened_at and l.status = 'locked') then
    raise exception 'A later shift report at this station is locked in an approved daily report; this correction needs the controlled late-correction workflow, which is not available yet'; end if;
  perform public.ops_reverse_source('shift', _sh.id, 'v' || _sh.report_version || ':', 'Report sent back for correction: ' || _reason);
  update public.pending_posting_events set status = 'superseded', superseded_at = now(), superseded_reason = _reason
   where source_type = 'shift' and source_id = _sh.id and status = 'awaiting_accounting';
  update public.shifts set status = 'correction_requested', report_version = report_version + 1, approved_at = null where id = _sh.id;
  update public.shift_nozzles sn set is_active = true where sn.shift_id = _sh.id
     and not exists (select 1 from public.shift_nozzles o join public.shifts y on y.id = o.shift_id where o.nozzle_id = sn.nozzle_id and y.id <> _sh.id and y.opened_at > _sh.opened_at);
  perform public.ops_history(_sh, 'correction_requested', _reason);
  perform public.ops_cases_stale(_sh.id, 'The report this case comes from was sent back for correction. Its figures are not current until the corrected report is submitted.');
  for x in select * from public.shifts l where l.station_id = _sh.station_id and l.opened_at > _sh.opened_at and l.status in ('submitted', 'under_review', 'approved') order by l.opened_at for update loop
    if x.status = 'approved' then
      update public.pending_posting_events set status = 'superseded', superseded_at = now(),
        superseded_reason = 'Approval withdrawn: the earlier shift ' || _sh.name || ' ' || _sh.business_date::text || ' was sent back for correction'
       where source_type = 'shift' and source_id = x.id and status = 'awaiting_accounting';
      update public.shifts set status = 'submitted', approved_at = null, reviewed_by = null, reviewed_at = null, needs_rereconciliation = true where id = x.id;
      perform public.ops_history(x, 'submitted', 'Approval withdrawn automatically: the earlier shift ' || _sh.name || ' ' || _sh.business_date::text || ' was sent back for correction. Reconcile this report again and approve it again.');
      insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
      values (x.organization_id, x.legal_entity_id, x.station_id, 'shift', x.id, 'override', public.ops_actor(), 'Approval withdrawn: an earlier shift was sent back for correction');
    else
      update public.shifts set needs_rereconciliation = true where id = x.id;
    end if;
    perform public.ops_cases_stale(x.id, 'An earlier shift was sent back for correction. This report must be reconciled again before its figures are current.');
  end loop;
end $$;

create or replace function public.shift_review(_shift uuid, _decision text, _reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations; a uuid := public.ops_actor(); run public.reconciliation_runs; ref text; calc jsonb; _st uuid;
begin
  select station_id into _st from public.shifts where id = _shift;
  s := public.ops_station(_st, array['operations.approve']);
  perform public.ops_lock_station(s.id);
  select * into sh from public.shifts where id = _shift for update;
  if sh.status not in ('submitted', 'under_review') then raise exception 'Only a submitted report can be reviewed'; end if;
  if sh.submitted_by = a then raise exception 'You cannot review a report you submitted'; end if;
  if _decision = 'approve' then
    if sh.needs_rereconciliation then raise exception 'An earlier shift was corrected; reconcile this report again before approving it'; end if;
    if exists (select 1 from public.shifts e where e.station_id = sh.station_id and e.opened_at < sh.opened_at and e.status = 'correction_requested') then
      raise exception 'An earlier shift at this station is being corrected; approve this report after that correction is submitted'; end if;
    select * into run from public.reconciliation_runs where shift_id = sh.id and is_current;
    if run.id is null or run.report_version <> sh.report_version then raise exception 'This report has no current reconciliation; reconcile it again before approving it'; end if;
    -- approval covers exactly the figures on record: if anything they depend on has moved since, the report is reconciled again first
    calc := public.shift_calc(sh.id);
    if (calc->'results') is distinct from (run.result->'results') or (calc->'totals') is distinct from (run.result->'totals') or (calc->'money') is distinct from (run.result->'money')
       or (calc->>'formula_version') is distinct from run.formula_version then
      raise exception 'The figures behind this report have changed since it was reconciled; reconcile it again before approving it'; end if;
    if nullif(btrim(_reason), '') is null and (run.overall_status in ('unresolved_discrepancy', 'critical_exception')) then
      raise exception 'This report has unresolved discrepancies; give your reason for approving it'; end if;
    if nullif(btrim(_reason), '') is null and coalesce((run.result->'declarations'->>'undecided')::int, 0) > 0 then
      raise exception 'This report contains discounts, expenses or refunds that were declared but not approved by an authorised person; give your reason for approving it'; end if;
    update public.shifts set status = 'approved', approved_at = now(), reviewed_by = a, reviewed_at = now() where id = sh.id;
    perform public.ops_history(sh, 'approved', _reason);
    insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
    values (sh.organization_id, sh.legal_entity_id, sh.station_id, 'shift', sh.id, 'approved', a, nullif(btrim(_reason), ''));
    -- operationally approved, awaiting accounting. One reference per report version and run, so a report that is
    -- reconciled and approved again gets new events while the superseded ones stay on record.
    ref := 'shift:' || sh.id::text || ':v' || sh.report_version || ':r' || run.run_version;
    perform public.ops_outbox(s, 'fuel_sales', 'shift', sh.id, ref || ':fuel_sales', sh.business_date,
      jsonb_build_object('reconciliation_run_id', run.id, 'report_version', sh.report_version, 'run_version', run.run_version,
        'products', run.result->'products', 'tenders', run.result->'money', 'totals', run.result->'totals', 'declarations', run.result->'declarations',
        'note', 'Operational figures. Revenue, tax and cost of sales are recognised only when Phase 3 posting templates and costing are approved.'));
    perform public.ops_outbox(s, 'cash_custody', 'shift', sh.id, ref || ':cash_custody', sh.business_date,
      jsonb_build_object('reconciliation_run_id', run.id, 'report_version', sh.report_version, 'run_version', run.run_version, 'money', run.result->'money', 'declarations', run.result->'declarations'));
    if (run.result->'totals'->>'non_sale_litres')::numeric > 0 then
      perform public.ops_outbox(s, 'non_sale_dispensing', 'shift', sh.id, ref || ':non_sale_dispensing', sh.business_date,
        jsonb_build_object('reconciliation_run_id', run.id, 'report_version', sh.report_version, 'run_version', run.run_version,
          'nozzles', (select jsonb_agg(jsonb_build_object('nozzle_id', n->>'nozzle_id', 'code', n->>'code', 'product_id', n->>'product_id', 'non_sale_litres', n->>'non_sale_litres', 'non_sale', n->'non_sale'))
                        from jsonb_array_elements(run.result->'nozzles') n where (n->>'non_sale_litres')::numeric > 0)));
    end if;
  elsif _decision = 'request_correction' then
    if nullif(btrim(_reason), '') is null then raise exception 'Say what needs to be corrected'; end if;
    insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
    values (sh.organization_id, sh.legal_entity_id, sh.station_id, 'shift', sh.id, 'correction_requested', a, btrim(_reason));
    perform public.ops_reopen(sh, btrim(_reason));
  else
    raise exception 'Unknown decision';
  end if;
end $$;

create or replace function public.approve_shift_reopen(_shift uuid, _reason text) returns void
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations; a uuid := public.ops_actor(); req public.approvals; _st uuid;
begin
  select station_id into _st from public.shifts where id = _shift;
  s := public.ops_station(_st, array['operations.approve']);
  perform public.ops_lock_station(s.id);
  select * into sh from public.shifts where id = _shift for update;
  if sh.status = 'locked' then raise exception 'A locked report cannot be reopened; record an approved adjustment instead'; end if;
  if sh.status <> 'approved' then raise exception 'Only an approved report can be reopened'; end if;
  select * into req from public.approvals x where x.subject_type = 'shift' and x.subject_id = sh.id and x.action = 'reopen_requested' and x.created_at >= sh.approved_at
     and not exists (select 1 from public.approvals y where y.subject_type = 'shift' and y.subject_id = sh.id and y.action = 'reopened' and y.created_at >= x.created_at)
   order by x.created_at desc limit 1;
  if not found then raise exception 'There is no reopening request for this report'; end if;
  if req.actor_id = a then raise exception 'You cannot approve your own reopening request'; end if;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
  values (sh.organization_id, sh.legal_entity_id, sh.station_id, 'shift', sh.id, 'reopened', a, coalesce(nullif(btrim(_reason), ''), req.reason));
  perform public.ops_reopen(sh, req.reason);
end $$;

-- A new reconciliation version for a report that is handed in but not yet approved. An approved report is never
-- recalculated in place: it is reopened, corrected, reconciled and approved again, which supersedes its accounting events.
create or replace function public.shift_rereconcile(_shift uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations; _run uuid; _st uuid;
begin
  select station_id into _st from public.shifts where id = _shift;
  s := public.ops_station(_st, array['operations.submit', 'operations.approve']);
  perform public.ops_lock_station(s.id);
  select * into sh from public.shifts where id = _shift for update;
  if sh.status = 'approved' then
    raise exception 'An approved report cannot be reconciled again in place; request a reopening so that it is corrected, reconciled and approved again'; end if;
  if sh.status = 'locked' then raise exception 'A locked report cannot be reconciled again'; end if;
  if sh.status not in ('submitted', 'under_review') then raise exception 'Only a submitted report can be reconciled again'; end if;
  if exists (select 1 from public.shifts e where e.station_id = sh.station_id and e.opened_at < sh.opened_at and e.status = 'correction_requested') then
    raise exception 'An earlier shift at this station is being corrected; reconcile this report again after that correction is submitted'; end if;
  _run := public.ops_write_run(sh, public.shift_calc(sh.id));
  update public.shifts set needs_rereconciliation = false where id = sh.id;
  return _run;
end $$;

-- ============ DAILY STATION REPORT (finding 5) ============
create or replace function public.daily_report_refresh(_station uuid, _date date) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; _out uuid; _tot jsonb; _missing jsonb; _n int; _appr int; _late int; _src jsonb;
begin
  s := public.ops_station(_station, array['operations.submit', 'operations.approve']);
  perform public.ops_lock_station(s.id);
  if _date is null then raise exception 'Choose the business date'; end if;
  if exists (select 1 from public.daily_station_reports d where d.station_id = s.id and d.business_date = _date and d.status = 'approved') then
    raise exception 'This daily report is approved and locked'; end if;
  -- every handed-in shift of the day counts exactly once, through its current reconciliation run
  select count(*), count(*) filter (where sh.status in ('approved', 'locked')), count(*) filter (where sh.is_late),
         jsonb_build_object(
           'gross_litres', coalesce(sum((r.result->'totals'->>'gross_litres')::numeric), 0)::numeric(20,3)::text,
           'non_sale_litres', coalesce(sum((r.result->'totals'->>'non_sale_litres')::numeric), 0)::numeric(20,3)::text,
           'saleable_litres', coalesce(sum((r.result->'totals'->>'saleable_litres')::numeric), 0)::numeric(20,3)::text,
           'expected_sales', coalesce(sum((r.result->'totals'->>'expected_sales')::numeric), 0)::numeric(20,2)::text,
           'declared_sales', coalesce(sum((r.result->'totals'->>'declared_sales')::numeric), 0)::numeric(20,2)::text,
           'sales_gap', coalesce(sum((r.result->'totals'->>'sales_gap')::numeric), 0)::numeric(20,2)::text,
           'sales_gap_under', coalesce(sum(least((r.result->'totals'->>'sales_gap')::numeric, 0)), 0)::numeric(20,2)::text,
           'sales_gap_over', coalesce(sum(greatest((r.result->'totals'->>'sales_gap')::numeric, 0)), 0)::numeric(20,2)::text,
           'cash_variance', coalesce(sum((r.result->'totals'->>'cash_variance')::numeric), 0)::numeric(20,2)::text,
           'cash_shortage', coalesce(sum(least((r.result->'totals'->>'cash_variance')::numeric, 0)), 0)::numeric(20,2)::text,
           'cash_surplus', coalesce(sum(greatest((r.result->'totals'->>'cash_variance')::numeric, 0)), 0)::numeric(20,2)::text,
           'cash_deposits', coalesce(sum((r.result->'money'->>'cash_deposit')::numeric), 0)::numeric(20,2)::text,
           'cash_expenses', coalesce(sum((r.result->'money'->>'cash_expense')::numeric), 0)::numeric(20,2)::text,
           'credit_sales', coalesce(sum((r.result->'money'->>'sale_credit')::numeric), 0)::numeric(20,2)::text,
           'electronic_sales', coalesce(sum((r.result->'money'->>'electronic_total')::numeric), 0)::numeric(20,2)::text,
           'cash_sales', coalesce(sum((r.result->'money'->>'sale_cash')::numeric), 0)::numeric(20,2)::text,
           'worst_status', case when bool_or(r.overall_status = 'critical_exception') then 'critical_exception' when bool_or(r.overall_status = 'unresolved_discrepancy') then 'unresolved_discrepancy'
                                when bool_or(r.overall_status = 'pending_verification') then 'pending_verification' when count(*) > 0 then 'reconciled' end,
           'last_submitted_at', max(sh.submitted_at)),
         coalesce(jsonb_agg(jsonb_build_object('shift_id', sh.id, 'name', sh.name, 'status', sh.status, 'report_version', sh.report_version, 'run_id', r.id, 'run_version', r.run_version,
           'formula_version', r.formula_version) order by sh.opened_at), '[]'::jsonb)
    into _n, _appr, _late, _tot, _src
    from public.shifts sh join public.reconciliation_runs r on r.shift_id = sh.id and r.is_current
   where sh.station_id = s.id and sh.business_date = _date and sh.status in ('submitted', 'under_review', 'approved', 'locked');
  select coalesce(jsonb_agg(x), '[]'::jsonb) into _missing from (
    select jsonb_build_object('kind', 'no_report', 'name', t.name) x from public.shift_templates t
     where t.station_id = s.id and t.is_active and not exists (select 1 from public.shifts sh where sh.station_id = s.id and sh.business_date = _date and (sh.template_id = t.id or lower(sh.name) = lower(t.name)))
    union all
    select jsonb_build_object('kind', 'not_submitted', 'name', sh.name, 'status', sh.status, 'shift_id', sh.id) from public.shifts sh
     where sh.station_id = s.id and sh.business_date = _date and sh.status in ('open', 'closing', 'correction_requested')
    union all
    select jsonb_build_object('kind', 'needs_rereconciliation', 'name', sh.name, 'status', sh.status, 'shift_id', sh.id) from public.shifts sh
     where sh.station_id = s.id and sh.business_date = _date and sh.needs_rereconciliation and sh.status in ('submitted', 'under_review', 'approved')) q;
  -- fuel stock is a balance, not a flow: the day carries each tank's gap at its last valid reading, never a sum of shift gaps
  _tot := _tot || jsonb_build_object('stock_gap', public.ops_tank_gaps(array[s.id], _date, _date)->'totals');
  insert into public.daily_station_reports (organization_id, legal_entity_id, station_id, business_date, shift_count, approved_shift_count, late_shift_count, missing, totals, source_runs, generated_by)
  values (s.organization_id, s.legal_entity_id, s.id, _date, _n, _appr, _late, _missing, _tot, _src, public.ops_actor())
  on conflict (station_id, business_date) do update set version = public.daily_station_reports.version + 1, shift_count = excluded.shift_count, approved_shift_count = excluded.approved_shift_count,
    late_shift_count = excluded.late_shift_count, missing = excluded.missing, totals = excluded.totals, source_runs = excluded.source_runs, generated_at = now(), generated_by = excluded.generated_by
  returning id into _out;
  return _out;
end $$;

create or replace function public.daily_report_approve(_station uuid, _date date) returns void
language plpgsql security definer set search_path = public as $$
declare s public.stations; d public.daily_station_reports; a uuid := public.ops_actor(); sh public.shifts;
begin
  s := public.ops_station(_station, array['operations.approve']);
  perform public.ops_lock_station(s.id);
  -- a repeated request finds the day already approved and changes nothing
  if exists (select 1 from public.daily_station_reports x where x.station_id = s.id and x.business_date = _date and x.status = 'approved') then return; end if;
  if _date is null or _date > public.ops_business_date(s.id, now()) then raise exception 'A day that has not started cannot be approved'; end if;
  perform public.daily_report_refresh(_station, _date);
  select * into d from public.daily_station_reports where station_id = s.id and business_date = _date for update;
  if d.shift_count = 0 and jsonb_array_length(d.missing) = 0 then raise exception 'There are no submitted shifts for this day'; end if;
  if exists (select 1 from jsonb_array_elements(d.missing) m where m->>'kind' = 'needs_rereconciliation') then
    raise exception 'A shift of this day must be reconciled again before the day can be approved'; end if;
  if jsonb_array_length(d.missing) > 0 then raise exception 'Some shifts of this day are missing or not submitted'; end if;
  if d.shift_count = 0 then raise exception 'There are no submitted shifts for this day'; end if;
  if d.approved_shift_count <> d.shift_count then raise exception 'Every shift of the day must be approved first'; end if;
  if exists (select 1 from public.shifts x where x.station_id = s.id and x.business_date < _date and x.status not in ('approved', 'locked')) then
    raise exception 'An earlier day still has shift reports that are not approved; approve the days in order'; end if;
  if exists (select 1 from public.shifts x where x.station_id = s.id and x.business_date = _date and x.submitted_by = a) then
    raise exception 'You cannot approve a daily report that contains a shift you submitted'; end if;
  -- nothing dated in this day may still be waiting for a decision, because a locked day cannot take the result
  if exists (select 1 from public.stock_adjustments x where x.station_id = s.id and x.status = 'pending' and public.ops_business_date(s.id, x.occurred_at) = _date)
     or exists (select 1 from public.fuel_deliveries x where x.station_id = s.id and x.status = 'recorded' and public.ops_business_date(s.id, coalesce(x.finished_at, x.recorded_at)) = _date)
     or exists (select 1 from public.meter_events x where x.station_id = s.id and x.status = 'pending' and public.ops_business_date(s.id, x.occurred_at) = _date) then
    raise exception 'A delivery, stock adjustment or meter event dated on this day is still waiting for a decision; decide it before the day is approved'; end if;
  -- every approved shift must stand on its current run and on accounting events made from that run
  if exists (select 1 from public.shifts x left join public.reconciliation_runs r on r.shift_id = x.id and r.is_current
              where x.station_id = s.id and x.business_date = _date
                and (r.id is null or r.report_version <> x.report_version
                     or not exists (select 1 from public.pending_posting_events e where e.source_type = 'shift' and e.source_id = x.id and e.status = 'awaiting_accounting'
                                      and e.event_type = 'fuel_sales' and e.payload->>'reconciliation_run_id' = r.id::text)
                     or exists (select 1 from public.pending_posting_events e where e.source_type = 'shift' and e.source_id = x.id and e.status = 'awaiting_accounting'
                                  and e.payload->>'reconciliation_run_id' <> r.id::text))) then
    raise exception 'A shift of this day has accounting events that do not match its current reconciliation; reopen and approve that report again'; end if;
  update public.daily_station_reports set status = 'approved', approved_by = a, approved_at = now() where id = d.id;
  for sh in select * from public.shifts x where x.station_id = s.id and x.business_date = _date and x.status = 'approved' loop
    update public.shifts set status = 'locked' where id = sh.id;
    perform public.ops_history(sh, 'locked', 'Daily report approved');
  end loop;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id)
  values (s.organization_id, s.legal_entity_id, s.id, 'daily_report', d.id, 'approved', a);
end $$;

-- Daily reports of a station with the money totals removed for people who may not see them.
create function public.daily_report_list(_station uuid, _date date default null, _limit integer default 30) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.stations; _sales boolean; _cash boolean;
begin
  s := public.ops_station(_station, array['operations.view', 'sales.view', 'cash.view', 'assurance.view', 'inventory.view']);
  _sales := public.ops_can(s.id, array['sales.view', 'assurance.view']); _cash := public.ops_can(s.id, array['cash.view', 'assurance.view']);
  return (select coalesce(jsonb_agg(q.x), '[]'::jsonb) from (
    select jsonb_build_object('id', d.id, 'business_date', d.business_date, 'version', d.version, 'status', d.status, 'shift_count', d.shift_count, 'approved_shift_count', d.approved_shift_count,
             'late_shift_count', d.late_shift_count, 'missing', d.missing, 'generated_at', d.generated_at, 'approved_by', d.approved_by, 'approved_at', d.approved_at, 'source_runs', d.source_runs,
             'redacted', jsonb_build_object('sales', not _sales, 'cash', not _cash),
             'totals', d.totals
               - case when _sales then '{}'::text[] else array['expected_sales', 'declared_sales', 'sales_gap', 'sales_gap_under', 'sales_gap_over', 'credit_sales', 'electronic_sales'] end
               - case when _cash then '{}'::text[] else array['cash_variance', 'cash_shortage', 'cash_surplus', 'cash_deposits', 'cash_expenses'] end
               - case when _sales or _cash then '{}'::text[] else array['cash_sales', 'worst_status'] end) x
      from public.daily_station_reports d where d.station_id = s.id and (_date is null or d.business_date = _date)
     order by d.business_date desc limit least(greatest(coalesce(_limit, 30), 1), 366)) q);
end $$;

-- ============ PRIVILEGES ============
revoke execute on function public.ops_day_lock_guard(), public.fuel_price_time_guard(), public.non_sale_time_guard(), public.daily_report_guard(), public.discrepancy_case_guard(),
  public.ops_has_evidence(text, uuid), public.ops_cases_stale(uuid, text),
  public.ops_case_sync(public.stations, public.shifts, text, text, text, text, text, text, numeric, numeric, uuid, integer, text),
  public.station_business_day(uuid), public.daily_report_list(uuid, date, integer) from public, anon, authenticated;
grant execute on function public.station_business_day(uuid), public.daily_report_list(uuid, date, integer) to authenticated, service_role;
