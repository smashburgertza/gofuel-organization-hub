-- Phase 2 (3 of 5): shifts and everything recorded during a shift.

create or replace function public.ops_reverse_source(_source_type text, _source_id uuid, _line_prefix text, _reason text) returns integer
language plpgsql security definer set search_path = public as $$
declare m record; n int := 0;
begin
  -- a reversal carries the time of the movement it cancels, so stock "as at" any moment reflects the correction
  for m in select sm.* from public.stock_movements sm
            where sm.source_type = _source_type and sm.source_id = _source_id and sm.source_line like _line_prefix || '%' and sm.movement_type <> 'reversal'
              and not exists (select 1 from public.stock_movements r where r.reverses_movement_id = sm.id) order by sm.created_at loop
    perform public.ops_move(m.tank_id, 'reversal', -m.quantity, m.occurred_at, 'reversal', m.id, '', _reason, m.id);
    n := n + 1;
  end loop;
  return n;
end $$;

create table public.shifts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  business_date date not null,
  template_id uuid references public.shift_templates (id) on delete restrict,
  name text not null check (length(btrim(name)) between 1 and 60),
  status text not null default 'open' check (status in ('open', 'closing', 'submitted', 'under_review', 'correction_requested', 'approved', 'locked')),
  opened_at timestamptz not null, opened_by uuid not null,
  closing_started_at timestamptz, closed_at timestamptz,
  submitted_at timestamptz, submitted_by uuid,
  reviewed_by uuid, reviewed_at timestamptz, approved_at timestamptz,
  opening_float numeric(20,2) not null check (opening_float >= 0), float_note text,
  counted_cash numeric(20,2) check (counted_cash >= 0),
  fiscal_total numeric(20,2) check (fiscal_total >= 0), fiscal_reference text,
  variance_explanation text, opening_notes text,
  report_version integer not null default 1,
  needs_rereconciliation boolean not null default false,
  is_late boolean not null default false,
  row_version integer not null default 1,
  idempotency_key text not null,
  unique (station_id, idempotency_key), unique (station_id, id),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create unique index shifts_one_per_name_and_date on public.shifts (station_id, business_date, lower(name));
create index shifts_station_status_idx on public.shifts (station_id, status, business_date desc);
create index shifts_template_idx on public.shifts (template_id);
alter table public.tank_readings add constraint tank_readings_shift_fkey foreign key (shift_id) references public.shifts (id) on delete restrict;

create table public.shift_nozzles (
  shift_id uuid not null, nozzle_id uuid not null,
  organization_id uuid not null, station_id uuid not null,
  is_active boolean not null default true,
  primary key (shift_id, nozzle_id),
  foreign key (station_id, shift_id) references public.shifts (station_id, id) on delete restrict,
  foreign key (station_id, nozzle_id) references public.nozzles (station_id, id) on delete restrict
);
create unique index nozzle_in_one_active_shift on public.shift_nozzles (nozzle_id) where is_active;
create index shift_nozzles_station_idx on public.shift_nozzles (station_id);

create table public.shift_assignments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, station_id uuid not null, shift_id uuid not null,
  member_id uuid, person_name text not null check (length(btrim(person_name)) > 0),
  duty text not null default 'attendant' check (duty in ('supervisor', 'cashier', 'attendant', 'other')),
  nozzle_id uuid,
  foreign key (station_id, shift_id) references public.shifts (station_id, id) on delete restrict,
  foreign key (organization_id, member_id) references public.organization_members (organization_id, id) on delete restrict
);
create index shift_assignments_shift_idx on public.shift_assignments (shift_id);
create index shift_assignments_station_idx on public.shift_assignments (station_id);

create table public.pump_readings (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  shift_id uuid not null, nozzle_id uuid not null,
  kind text not null check (kind in ('opening', 'checkpoint', 'closing')),
  reading numeric(14,3) not null check (reading >= 0),
  taken_at timestamptz not null,
  fuel_price_id uuid references public.fuel_prices (id) on delete restrict,
  carried_from text,
  provenance text not null default 'manager_reported' check (provenance in ('manager_reported', 'evidence_attached', 'independently_verified', 'hardware_sourced')),
  recorded_by uuid, recorded_at timestamptz not null default now(),
  foreign key (shift_id, nozzle_id) references public.shift_nozzles (shift_id, nozzle_id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create unique index pump_readings_one_open_close on public.pump_readings (shift_id, nozzle_id, kind) where kind in ('opening', 'closing');
create index pump_readings_nozzle_idx on public.pump_readings (nozzle_id, taken_at desc);
create index pump_readings_station_idx on public.pump_readings (station_id, taken_at desc);

create table public.non_sale_dispensing (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  shift_id uuid not null, nozzle_id uuid not null,
  kind text not null check (kind in ('test_returned', 'test_not_returned', 'internal_use', 'other_authorized')),
  litres numeric(14,3) not null check (litres > 0),
  returned_to_tank_id uuid,
  occurred_at timestamptz not null,
  reason text not null check (length(btrim(reason)) > 0),
  authorized_by_name text not null check (length(btrim(authorized_by_name)) > 0),
  provenance text not null default 'manager_reported' check (provenance in ('manager_reported', 'evidence_attached', 'independently_verified', 'hardware_sourced')),
  recorded_by uuid, recorded_at timestamptz not null default now(),
  voided_at timestamptz, voided_by uuid, void_reason text,
  idempotency_key text not null,
  check ((kind = 'test_returned') = (returned_to_tank_id is not null)),
  unique (shift_id, idempotency_key),
  foreign key (shift_id, nozzle_id) references public.shift_nozzles (shift_id, nozzle_id) on delete restrict,
  foreign key (station_id, returned_to_tank_id) references public.tanks (station_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index non_sale_dispensing_station_idx on public.non_sale_dispensing (station_id);

create table public.shift_money_records (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  shift_id uuid not null,
  category text not null check (category in (
    'sale_cash', 'sale_mobile_money', 'sale_card', 'sale_bank_transfer', 'sale_credit', 'sale_other', 'sale_discount',
    'debtor_collection_cash', 'prepayment_cash', 'cash_transfer_in', 'cash_expense', 'cash_deposit', 'cash_transfer_out', 'cash_refund',
    'debtor_collection_electronic', 'prepayment_electronic')),
  amount numeric(20,2) not null check (amount > 0),
  counterparty text, reference text, note text, authorized_by_name text,
  product_id uuid, litres numeric(14,3) check (litres > 0),
  verification text not null default 'manager_reported' check (verification in ('manager_reported', 'evidence_attached', 'awaiting_verification')),
  recorded_by uuid, recorded_at timestamptz not null default now(),
  voided_at timestamptz, voided_by uuid, void_reason text,
  idempotency_key text not null,
  unique (shift_id, idempotency_key),
  foreign key (station_id, shift_id) references public.shifts (station_id, id) on delete restrict,
  foreign key (organization_id, product_id) references public.fuel_products (organization_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index shift_money_records_shift_idx on public.shift_money_records (shift_id);
create index shift_money_records_station_idx on public.shift_money_records (station_id);

create table public.operational_incidents (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  shift_id uuid references public.shifts (id) on delete restrict,
  kind text not null check (kind in ('equipment', 'safety', 'suspected_leak', 'security', 'other')),
  severity text not null check (severity in ('low', 'medium', 'high', 'critical')),
  description text not null check (length(btrim(description)) > 0),
  occurred_at timestamptz not null,
  recorded_by uuid, recorded_at timestamptz not null default now(),
  idempotency_key text not null,
  unique (station_id, idempotency_key),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index operational_incidents_shift_idx on public.operational_incidents (shift_id);
create trigger operational_incidents_immutable before update or delete on public.operational_incidents for each row execute function public.ops_immutable();

create table public.shift_status_history (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, station_id uuid not null, shift_id uuid not null,
  from_status text, to_status text not null, report_version integer not null,
  actor_id uuid, reason text, created_at timestamptz not null default now(),
  foreign key (station_id, shift_id) references public.shifts (station_id, id) on delete restrict
);
create index shift_status_history_shift_idx on public.shift_status_history (shift_id, created_at);
create index shift_status_history_station_idx on public.shift_status_history (station_id);
create trigger shift_status_history_immutable before update or delete on public.shift_status_history for each row execute function public.ops_immutable();

-- Records of a report that has been handed in cannot change until a reviewer sends it back.
create function public.shift_child_guard() returns trigger language plpgsql set search_path = public as $$
declare _st text; _sid uuid;
begin
  if tg_op = 'DELETE' then _sid := old.shift_id; else _sid := new.shift_id; end if;
  if _sid is not null then
    select status into _st from public.shifts where id = _sid;
    if _st in ('submitted', 'under_review', 'approved', 'locked') then
      raise exception 'This shift report is % and its records cannot be changed', replace(_st, '_', ' ');
    end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
create trigger pump_readings_guard before insert or update or delete on public.pump_readings for each row execute function public.shift_child_guard();
create trigger non_sale_dispensing_guard before insert or update or delete on public.non_sale_dispensing for each row execute function public.shift_child_guard();
create trigger shift_money_records_guard before insert or update or delete on public.shift_money_records for each row execute function public.shift_child_guard();
create trigger tank_readings_guard before insert or update or delete on public.tank_readings for each row execute function public.shift_child_guard();
create trigger shift_assignments_guard before insert or update or delete on public.shift_assignments for each row execute function public.shift_child_guard();

create function public.shift_header_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then raise exception 'Shifts cannot be deleted'; end if;
  if old.status in ('approved', 'locked') and (
       new.opening_float is distinct from old.opening_float or new.counted_cash is distinct from old.counted_cash or new.fiscal_total is distinct from old.fiscal_total
       or new.business_date <> old.business_date or new.opened_at <> old.opened_at or new.variance_explanation is distinct from old.variance_explanation
       or new.station_id <> old.station_id or new.submitted_by is distinct from old.submitted_by)
     and new.status = old.status then
    raise exception 'An approved shift report cannot be edited';
  end if;
  if old.status = 'locked' and new.status <> 'locked' then raise exception 'A locked shift report cannot be reopened'; end if;
  new.row_version := old.row_version + 1;
  return new;
end $$;
create trigger shifts_guard before update or delete on public.shifts for each row execute function public.shift_header_guard();
create trigger audit_shifts after insert or update or delete on public.shifts for each row execute function public.audit_row();

-- ============ GRANTS, RLS ============
grant select on public.shifts, public.shift_nozzles, public.shift_assignments, public.pump_readings, public.non_sale_dispensing, public.shift_money_records,
  public.operational_incidents, public.shift_status_history to authenticated;
grant all on public.shifts, public.shift_nozzles, public.shift_assignments, public.pump_readings, public.non_sale_dispensing, public.shift_money_records,
  public.operational_incidents, public.shift_status_history to service_role;
do $$
declare t text;
begin
  foreach t in array array['shifts','shift_nozzles','shift_assignments','pump_readings','non_sale_dispensing','shift_money_records','operational_incidents','shift_status_history'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format($p$create policy %I on public.%I for select to authenticated using (station_id in (select public.perm_any_station_ids(array['operations.view','sales.view','cash.view','assurance.view'])))$p$, t || '_select', t);
  end loop;
end $$;

-- ============ HELPERS ============
-- The reading a nozzle must open at: the latest accepted closing reading or approved meter event.
create function public.nozzle_current_reading(_nozzle uuid, out reading numeric, out source text, out at timestamptz)
language sql stable security definer set search_path = public as $$
  select q.reading, q.source, q.at from (
    select r.reading, 'Closing reading of shift "' || sh.name || '" on ' || sh.business_date::text as source, r.taken_at as at
      from public.pump_readings r join public.shifts sh on sh.id = r.shift_id
     where r.nozzle_id = _nozzle and r.kind = 'closing' and sh.status in ('submitted', 'under_review', 'approved', 'locked')
    union all
    select e.new_reading, 'Approved meter ' || e.event_type || ' event', e.occurred_at
      from public.meter_events e where e.nozzle_id = _nozzle and e.status = 'approved'
  ) q order by q.at desc limit 1
$$;

create function public.ops_history(_sh public.shifts, _to text, _reason text default null) returns void
language sql security definer set search_path = public as $$
  insert into public.shift_status_history (organization_id, station_id, shift_id, from_status, to_status, report_version, actor_id, reason)
  values (_sh.organization_id, _sh.station_id, _sh.id, _sh.status, _to, _sh.report_version, public.ops_actor(), _reason)
$$;

-- Loads a shift for change: the caller needs one of the permissions and the report must still be editable.
create function public.shift_editable(_shift uuid, _perms text[]) returns public.shifts
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations;
begin
  select * into sh from public.shifts where id = _shift for update;
  s := public.ops_station(sh.station_id, _perms);
  if sh.status not in ('open', 'closing', 'correction_requested') then
    raise exception 'This shift report is % and can no longer be changed', replace(sh.status, '_', ' ');
  end if;
  return sh;
end $$;

-- ============ OPEN A SHIFT ============
create function public.open_shift(_station uuid, _business_date date, _name text, _template uuid, _nozzles jsonb, _tanks jsonb, _float numeric,
  _float_note text, _staff jsonb, _notes text, _idempotency_key text, _opened_at timestamptz default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; a uuid := public.ops_actor(); _id uuid := gen_random_uuid(); _at timestamptz := coalesce(_opened_at, now()); _existing uuid;
  tz text; _local date; el jsonb; n public.nozzles; cur record; _std numeric; t record; _given numeric;
begin
  s := public.ops_station(_station, array['operations.create']);
  select id into _existing from public.shifts where station_id = s.id and idempotency_key = _idempotency_key;
  if _existing is not null then return _existing; end if;
  if nullif(btrim(_idempotency_key), '') is null then raise exception 'Missing request key'; end if;
  if nullif(btrim(_name), '') is null then raise exception 'Name the shift'; end if;
  if auth.uid() is not null and (_at > now() + interval '5 minutes' or _at < now() - interval '24 hours') then raise exception 'The opening time must be within the last 24 hours'; end if;
  select timezone into tz from public.organizations where id = s.organization_id;
  _local := (_at at time zone tz)::date;
  if _business_date is null or _business_date > _local or _business_date < _local - 1 then raise exception 'The business date must be the opening day or the day before'; end if;
  if exists (select 1 from public.shifts x where x.station_id = s.id and x.business_date = _business_date and lower(x.name) = lower(btrim(_name))) then
    raise exception 'A shift with this name already exists for this business date'; end if;
  if _template is not null and not exists (select 1 from public.shift_templates x where x.id = _template and x.station_id = s.id) then raise exception 'Shift template does not belong to this station'; end if;
  if _nozzles is null or jsonb_typeof(_nozzles) <> 'array' or jsonb_array_length(_nozzles) = 0 then raise exception 'Choose at least one nozzle for this shift'; end if;
  if _float is null or _float < 0 then raise exception 'Enter the opening cash float'; end if;
  select coalesce((select standard_float from public.station_settings where station_id = s.id), 0) into _std;
  if _float <> _std and nullif(btrim(_float_note), '') is null then raise exception 'Explain why the opening float differs from the standard float of %', _std; end if;
  if _staff is null or jsonb_typeof(_staff) <> 'array' or not exists (select 1 from jsonb_array_elements(_staff) e where nullif(btrim(e->>'person_name'), '') is not null) then
    raise exception 'Confirm at least one person on duty'; end if;

  insert into public.shifts (id, organization_id, legal_entity_id, station_id, business_date, template_id, name, opened_at, opened_by, opening_float, float_note, opening_notes, idempotency_key)
  values (_id, s.organization_id, s.legal_entity_id, s.id, _business_date, _template, btrim(_name), _at, a, _float, nullif(btrim(_float_note), ''), nullif(btrim(_notes), ''), _idempotency_key);
  insert into public.shift_status_history (organization_id, station_id, shift_id, from_status, to_status, report_version, actor_id) values (s.organization_id, s.id, _id, null, 'open', 1, a);

  for el in select * from jsonb_array_elements(_nozzles) loop
    select * into n from public.nozzles where id = (el->>'nozzle_id')::uuid and station_id = s.id;
    if not found then raise exception 'Nozzle does not belong to this station'; end if;
    if n.status <> 'active' then raise exception 'Nozzle % is inactive', n.code; end if;
    if exists (select 1 from public.shift_nozzles x where x.nozzle_id = n.id and x.is_active) then raise exception 'Nozzle % is already in an open shift', n.code; end if;
    if not exists (select 1 from public.nozzle_tank_assignments x where x.nozzle_id = n.id and x.effective_from <= _at and (x.effective_to is null or x.effective_to > _at)) then
      raise exception 'Nozzle % is not connected to a tank', n.code; end if;
    if not exists (select 1 from public.fuel_prices p where p.station_id = s.id and p.product_id = n.product_id and p.effective_from <= _at and (p.effective_to is null or p.effective_to > _at)) then
      raise exception 'No selling price is in effect for the product of nozzle %', n.code; end if;
    select * into cur from public.nozzle_current_reading(n.id);
    if cur.reading is null then raise exception 'Nozzle % has no approved opening meter reading', n.code; end if;
    _given := (el->>'reading')::numeric;
    if _given is not null and _given <> cur.reading then
      raise exception 'Opening reading for nozzle % must be the carried-forward reading %; record a meter event and have it approved to change it', n.code, cur.reading; end if;
    insert into public.shift_nozzles (shift_id, nozzle_id, organization_id, station_id) values (_id, n.id, s.organization_id, s.id);
    insert into public.pump_readings (organization_id, legal_entity_id, station_id, shift_id, nozzle_id, kind, reading, taken_at, carried_from, recorded_by)
    values (s.organization_id, s.legal_entity_id, s.id, _id, n.id, 'opening', cur.reading, _at, cur.source, a);
  end loop;

  for t in select distinct tk.id, tk.code from public.shift_nozzles sn
            join public.nozzle_tank_assignments x on x.nozzle_id = sn.nozzle_id and x.effective_from <= _at and (x.effective_to is null or x.effective_to > _at)
            join public.tanks tk on tk.id = x.tank_id where sn.shift_id = _id loop
    select e into el from jsonb_array_elements(coalesce(_tanks, '[]'::jsonb)) e where (e->>'tank_id')::uuid = t.id limit 1;
    if el is null then raise exception 'Enter the opening reading for tank %', t.code; end if;
    perform public.ops_tank_reading(t.id, 'opening', el || jsonb_build_object('taken_at', coalesce(el->>'taken_at', _at::text)), _id);
  end loop;

  insert into public.shift_assignments (organization_id, station_id, shift_id, member_id, person_name, duty, nozzle_id)
  select s.organization_id, s.id, _id, (e->>'member_id')::uuid, btrim(e->>'person_name'), coalesce(e->>'duty', 'attendant'), (e->>'nozzle_id')::uuid
    from jsonb_array_elements(_staff) e where nullif(btrim(e->>'person_name'), '') is not null;
  return _id;
end $$;

-- ============ DURING THE SHIFT ============
create function public.ops_mark_closing(_sh public.shifts) returns void
language plpgsql security definer set search_path = public as $$
begin
  if _sh.status = 'open' then
    update public.shifts set status = 'closing', closing_started_at = now() where id = _sh.id;
    perform public.ops_history(_sh, 'closing');
  end if;
end $$;

create function public.record_pump_reading(_shift uuid, _nozzle uuid, _kind text, _reading numeric, _taken_at timestamptz default null, _fuel_price_id uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; n public.nozzles; _out uuid; _at timestamptz := coalesce(_taken_at, now()); _later numeric;
begin
  sh := public.shift_editable(_shift, array['operations.update', 'operations.create']);
  if _kind not in ('checkpoint', 'closing') then raise exception 'Opening readings are carried forward and cannot be entered'; end if;
  select n2.* into n from public.nozzles n2 join public.shift_nozzles sn on sn.nozzle_id = n2.id where sn.shift_id = sh.id and n2.id = _nozzle;
  if not found then raise exception 'This nozzle is not part of the shift'; end if;
  if _reading is null or _reading < 0 then raise exception 'Enter the meter reading'; end if;
  if _reading <> round(_reading, n.meter_decimals) then raise exception 'The reading has more decimals than the meter of nozzle % shows', n.code; end if;
  if _at < sh.opened_at or _at > now() + interval '5 minutes' then raise exception 'The reading time must be during the shift'; end if;
  if _fuel_price_id is not null then
    if _kind <> 'checkpoint' then raise exception 'A price change is recorded with a checkpoint reading'; end if;
    if not exists (select 1 from public.fuel_prices p where p.id = _fuel_price_id and p.station_id = sh.station_id and p.product_id = n.product_id and p.effective_from > sh.opened_at) then
      raise exception 'That price does not apply to this nozzle during this shift'; end if;
    select p.effective_from into _at from public.fuel_prices p where p.id = _fuel_price_id;
    if _at > now() + interval '5 minutes' then raise exception 'That price is not in effect yet'; end if;
  end if;
  if _kind = 'closing' then
    -- a later shift already opened at this reading: it cannot move without a controlled meter correction
    select r.reading into _later from public.pump_readings r join public.shifts x on x.id = r.shift_id
     where r.nozzle_id = n.id and r.kind = 'opening' and x.id <> sh.id and x.opened_at > sh.opened_at order by x.opened_at limit 1;
    if _later is not null and _later <> _reading then
      raise exception 'The closing reading of nozzle % is the opening reading (%) of a later shift and cannot change; record a meter event instead', n.code, _later; end if;
    insert into public.pump_readings (organization_id, legal_entity_id, station_id, shift_id, nozzle_id, kind, reading, taken_at, recorded_by)
    values (sh.organization_id, sh.legal_entity_id, sh.station_id, sh.id, n.id, 'closing', _reading, _at, public.ops_actor())
    on conflict (shift_id, nozzle_id, kind) where kind in ('opening', 'closing')
    do update set reading = excluded.reading, taken_at = excluded.taken_at, recorded_by = excluded.recorded_by, recorded_at = now()
    returning id into _out;
    perform public.ops_mark_closing(sh);
  else
    insert into public.pump_readings (organization_id, legal_entity_id, station_id, shift_id, nozzle_id, kind, reading, taken_at, fuel_price_id, recorded_by)
    values (sh.organization_id, sh.legal_entity_id, sh.station_id, sh.id, n.id, 'checkpoint', _reading, _at, _fuel_price_id, public.ops_actor()) returning id into _out;
  end if;
  return _out;
end $$;

create function public.record_shift_tank_reading(_shift uuid, _tank uuid, _reading jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; r public.tank_readings;
begin
  sh := public.shift_editable(_shift, array['operations.update', 'operations.create', 'inventory.create']);
  if not exists (select 1 from public.tanks t where t.id = _tank and t.station_id = sh.station_id) then raise exception 'Tank does not belong to this station'; end if;
  delete from public.tank_readings where shift_id = sh.id and tank_id = _tank and kind = 'closing';
  r := public.ops_tank_reading(_tank, 'closing', _reading, sh.id);
  perform public.ops_mark_closing(sh);
  return r.volume_litres::text;
end $$;

create function public.record_non_sale(_shift uuid, _nozzle uuid, _kind text, _litres numeric, _reason text, _authorized_by_name text, _returned_to_tank uuid,
  _occurred_at timestamptz, _idempotency_key text) returns uuid
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; n public.nozzles; _out uuid;
begin
  sh := public.shift_editable(_shift, array['operations.update', 'operations.create']);
  select id into _out from public.non_sale_dispensing where shift_id = sh.id and idempotency_key = _idempotency_key;
  if _out is not null then return _out; end if;
  select n2.* into n from public.nozzles n2 join public.shift_nozzles sn on sn.nozzle_id = n2.id where sn.shift_id = sh.id and n2.id = _nozzle;
  if not found then raise exception 'This nozzle is not part of the shift'; end if;
  if _kind not in ('test_returned', 'test_not_returned', 'internal_use', 'other_authorized') then raise exception 'Unknown type of non-sale dispensing'; end if;
  if _litres is null or _litres <= 0 then raise exception 'Enter the litres dispensed'; end if;
  if nullif(btrim(_reason), '') is null then raise exception 'Give the reason'; end if;
  if nullif(btrim(_authorized_by_name), '') is null then raise exception 'Name the person who authorized this'; end if;
  if _kind = 'test_returned' then
    if _returned_to_tank is null then raise exception 'Choose the tank the fuel was returned to'; end if;
    if not exists (select 1 from public.tanks t where t.id = _returned_to_tank and t.station_id = sh.station_id and t.product_id = n.product_id) then
      raise exception 'Fuel can only be returned to a tank of the same product at this station'; end if;
  elsif _returned_to_tank is not null then raise exception 'Only a returned test goes back to a tank';
  end if;
  insert into public.non_sale_dispensing (organization_id, legal_entity_id, station_id, shift_id, nozzle_id, kind, litres, returned_to_tank_id, occurred_at, reason, authorized_by_name, recorded_by, idempotency_key)
  values (sh.organization_id, sh.legal_entity_id, sh.station_id, sh.id, n.id, _kind, round(_litres, 3), _returned_to_tank, coalesce(_occurred_at, now()), btrim(_reason), btrim(_authorized_by_name), public.ops_actor(), _idempotency_key)
  returning id into _out;
  return _out;
end $$;

create function public.record_shift_money(_shift uuid, _category text, _amount numeric, _details jsonb, _idempotency_key text) returns uuid
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; _out uuid; d jsonb := coalesce(_details, '{}'::jsonb);
begin
  sh := public.shift_editable(_shift, array['operations.update', 'operations.create', 'cash.create', 'sales.create']);
  select id into _out from public.shift_money_records where shift_id = sh.id and idempotency_key = _idempotency_key;
  if _out is not null then return _out; end if;
  if nullif(btrim(_idempotency_key), '') is null then raise exception 'Missing request key'; end if;
  if _amount is null or _amount <= 0 or _amount <> round(_amount, 2) then raise exception 'Enter an amount greater than zero with at most two decimals'; end if;
  if _category in ('sale_credit', 'debtor_collection_cash', 'debtor_collection_electronic', 'prepayment_cash', 'prepayment_electronic') and nullif(btrim(d->>'counterparty'), '') is null then
    raise exception 'Name the customer'; end if;
  if _category in ('cash_expense', 'cash_refund', 'sale_discount') and (nullif(btrim(d->>'authorized_by_name'), '') is null or nullif(btrim(d->>'note'), '') is null) then
    raise exception 'Describe this entry and name the person who approved it'; end if;
  if _category in ('cash_deposit', 'cash_transfer_in', 'cash_transfer_out') and nullif(btrim(d->>'reference'), '') is null then raise exception 'Enter the deposit slip or transfer reference'; end if;
  if (d->>'product_id') is not null and not exists (select 1 from public.fuel_products p where p.id = (d->>'product_id')::uuid and p.organization_id = sh.organization_id) then
    raise exception 'Product does not belong to this organization'; end if;
  insert into public.shift_money_records (organization_id, legal_entity_id, station_id, shift_id, category, amount, counterparty, reference, note, authorized_by_name, product_id, litres, verification, recorded_by, idempotency_key)
  values (sh.organization_id, sh.legal_entity_id, sh.station_id, sh.id, _category, _amount, nullif(btrim(d->>'counterparty'), ''), nullif(btrim(d->>'reference'), ''), nullif(btrim(d->>'note'), ''),
          nullif(btrim(d->>'authorized_by_name'), ''), (d->>'product_id')::uuid, (d->>'litres')::numeric,
          case when _category in ('sale_mobile_money', 'sale_card', 'sale_bank_transfer', 'cash_deposit', 'debtor_collection_electronic', 'prepayment_electronic') then 'awaiting_verification' else 'manager_reported' end,
          public.ops_actor(), _idempotency_key)
  returning id into _out;
  return _out;
end $$;

create function public.void_shift_record(_kind text, _id uuid, _reason text) returns void
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; _shift uuid;
begin
  if _kind = 'money' then select shift_id into _shift from public.shift_money_records where id = _id and voided_at is null;
  elsif _kind = 'non_sale' then select shift_id into _shift from public.non_sale_dispensing where id = _id and voided_at is null;
  else raise exception 'Unknown record type'; end if;
  sh := public.shift_editable(_shift, array['operations.update', 'operations.create', 'cash.create', 'sales.create']);
  if nullif(btrim(_reason), '') is null then raise exception 'Give the reason for removing this entry'; end if;
  if _kind = 'money' then update public.shift_money_records set voided_at = now(), voided_by = public.ops_actor(), void_reason = btrim(_reason) where id = _id;
  else update public.non_sale_dispensing set voided_at = now(), voided_by = public.ops_actor(), void_reason = btrim(_reason) where id = _id; end if;
end $$;

create function public.set_shift_closing(_shift uuid, _counted_cash numeric, _fiscal_total numeric, _fiscal_reference text, _variance_explanation text) returns void
language plpgsql security definer set search_path = public as $$
declare sh public.shifts;
begin
  sh := public.shift_editable(_shift, array['operations.update', 'operations.create', 'cash.create']);
  if _counted_cash is not null and (_counted_cash < 0 or _counted_cash <> round(_counted_cash, 2)) then raise exception 'Enter the counted cash with at most two decimals'; end if;
  if _fiscal_total is not null and _fiscal_total < 0 then raise exception 'The fiscal total cannot be negative'; end if;
  if _fiscal_total is not null and nullif(btrim(_fiscal_reference), '') is null then raise exception 'Enter the fiscal report reference'; end if;
  update public.shifts set counted_cash = _counted_cash, fiscal_total = _fiscal_total, fiscal_reference = nullif(btrim(_fiscal_reference), ''),
    variance_explanation = nullif(btrim(_variance_explanation), '') where id = sh.id;
  perform public.ops_mark_closing(sh);
end $$;

create function public.record_incident(_station uuid, _shift uuid, _kind text, _severity text, _description text, _occurred_at timestamptz, _idempotency_key text) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; _out uuid; _sev text := _severity;
begin
  s := public.ops_station(_station, array['operations.update', 'operations.create', 'inventory.create']);
  select id into _out from public.operational_incidents where station_id = s.id and idempotency_key = _idempotency_key;
  if _out is not null then return _out; end if;
  if _shift is not null and not exists (select 1 from public.shifts x where x.id = _shift and x.station_id = s.id) then raise exception 'Shift does not belong to this station'; end if;
  if nullif(btrim(_description), '') is null then raise exception 'Describe what happened'; end if;
  if _kind = 'suspected_leak' then _sev := 'critical'; end if;
  insert into public.operational_incidents (organization_id, legal_entity_id, station_id, shift_id, kind, severity, description, occurred_at, recorded_by, idempotency_key)
  values (s.organization_id, s.legal_entity_id, s.id, _shift, _kind, _sev, btrim(_description), coalesce(_occurred_at, now()), public.ops_actor(), _idempotency_key) returning id into _out;
  if _kind = 'suspected_leak' then
    perform public.ops_open_case(s, 'safety_escalation', 'critical', 'incident', _out, _out::text, 'Suspected leak reported at ' || s.name,
      'A suspected leak was reported: ' || btrim(_description) || ' — Follow the site emergency procedure immediately, stop affected equipment if it is safe to do so, and arrange an inspection by a qualified person. GoFuel AI does not conclude whether this is a leak or a loss; a qualified person must decide.');
  end if;
  return _out;
end $$;

revoke execute on function public.shift_child_guard(), public.shift_header_guard(), public.nozzle_current_reading(uuid), public.ops_history(public.shifts, text, text),
  public.shift_editable(uuid, text[]), public.ops_mark_closing(public.shifts),
  public.open_shift(uuid, date, text, uuid, jsonb, jsonb, numeric, text, jsonb, text, text, timestamptz),
  public.record_pump_reading(uuid, uuid, text, numeric, timestamptz, uuid), public.record_shift_tank_reading(uuid, uuid, jsonb),
  public.record_non_sale(uuid, uuid, text, numeric, text, text, uuid, timestamptz, text), public.record_shift_money(uuid, text, numeric, jsonb, text),
  public.void_shift_record(text, uuid, text), public.set_shift_closing(uuid, numeric, numeric, text, text),
  public.record_incident(uuid, uuid, text, text, text, timestamptz, text) from public, anon, authenticated;
grant execute on function public.open_shift(uuid, date, text, uuid, jsonb, jsonb, numeric, text, jsonb, text, text, timestamptz),
  public.record_pump_reading(uuid, uuid, text, numeric, timestamptz, uuid), public.record_shift_tank_reading(uuid, uuid, jsonb),
  public.record_non_sale(uuid, uuid, text, numeric, text, text, uuid, timestamptz, text), public.record_shift_money(uuid, text, numeric, jsonb, text),
  public.void_shift_record(text, uuid, text), public.set_shift_closing(uuid, numeric, numeric, text, text),
  public.record_incident(uuid, uuid, text, text, text, timestamptz, text) to authenticated, service_role;
