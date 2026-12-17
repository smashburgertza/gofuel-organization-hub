-- Phase 2 (2 of 5): discrepancy cases, accounting hand-off queue, stock movement ledger, book balances,
-- tank readings, stock adjustments, fuel deliveries and transfers.

-- ============ DISCREPANCY CASES ============
create table public.discrepancy_cases (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  case_type text not null check (case_type in ('sales_gap', 'cash_variance', 'fuel_variance', 'fiscal_mismatch', 'delivery_variance', 'delivery_unverified',
    'transfer_mismatch', 'negative_book_stock', 'tank_over_safe_capacity', 'safety_escalation', 'late_report')),
  severity text not null check (severity in ('low', 'medium', 'high', 'critical')),
  source_type text not null, source_id uuid not null, source_key text not null,
  title text not null, summary text not null,
  amount numeric(20,2), litres numeric(14,3),
  status text not null default 'open' check (status in ('open', 'assigned', 'closed')),
  assigned_to uuid, response_due_at timestamptz,
  opened_by uuid, opened_at timestamptz not null default now(),
  closed_by uuid, closed_at timestamptz, closure_reason text,
  resolution text check (resolution in ('explained', 'approved_adjustment', 'no_action_needed', 'escalated')),
  row_version integer not null default 1,
  unique (station_id, case_type, source_type, source_key), unique (station_id, id),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index discrepancy_cases_status_idx on public.discrepancy_cases (station_id, status, opened_at desc);
create index discrepancy_cases_source_idx on public.discrepancy_cases (source_type, source_id);

create table public.discrepancy_case_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, station_id uuid not null, case_id uuid not null,
  event_type text not null check (event_type in ('opened', 'updated', 'assigned', 'comment', 'evidence', 'closed', 'reopened')),
  actor_id uuid, note text, data jsonb, created_at timestamptz not null default now(),
  foreign key (station_id, case_id) references public.discrepancy_cases (station_id, id) on delete restrict
);
create index discrepancy_case_events_case_idx on public.discrepancy_case_events (case_id, created_at);
create trigger discrepancy_case_events_immutable before update or delete on public.discrepancy_case_events for each row execute function public.ops_immutable();

-- Opens one case per source and type. A retry or a re-run finds the same case and only records what changed.
create function public.ops_open_case(_s public.stations, _type text, _severity text, _source_type text, _source_id uuid, _source_key text,
  _title text, _summary text, _amount numeric default null, _litres numeric default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases; _hours int; a uuid := public.ops_actor();
begin
  select * into c from public.discrepancy_cases where station_id = _s.id and case_type = _type and source_type = _source_type and source_key = _source_key for update;
  if found then
    if c.amount is distinct from _amount or c.litres is distinct from _litres or c.severity <> _severity then
      update public.discrepancy_cases set amount = _amount, litres = _litres, severity = _severity, summary = _summary, row_version = row_version + 1 where id = c.id;
      insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
      values (_s.organization_id, _s.id, c.id, 'updated', a, 'Figures changed after the source was recalculated',
              jsonb_build_object('amount', _amount::text, 'litres', _litres::text, 'severity', _severity));
    end if;
    return c.id;
  end if;
  select coalesce((select case_response_hours from public.station_settings where station_id = _s.id), 48) into _hours;
  insert into public.discrepancy_cases (organization_id, legal_entity_id, station_id, case_type, severity, source_type, source_id, source_key, title, summary, amount, litres, opened_by, response_due_at)
  values (_s.organization_id, _s.legal_entity_id, _s.id, _type, _severity, _source_type, _source_id, _source_key, _title, _summary, _amount, _litres, a,
          now() + make_interval(hours => case when _severity = 'critical' then least(_hours, 4) else _hours end))
  returning * into c;
  insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note)
  values (_s.organization_id, _s.id, c.id, 'opened', a, _summary);
  return c.id;
end $$;

create function public.case_assign(_case uuid, _assignee uuid, _due timestamptz default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases; s public.stations;
begin
  select * into c from public.discrepancy_cases where id = _case;
  s := public.ops_station(c.station_id, array['assurance.update', 'operations.approve']);
  if c.status = 'closed' then raise exception 'This case is closed'; end if;
  if not exists (select 1 from public.organization_members m where m.user_id = _assignee and m.organization_id = c.organization_id and m.status = 'active') then
    raise exception 'The reviewer must be an active member of this organization'; end if;
  update public.discrepancy_cases set assigned_to = _assignee, status = 'assigned', response_due_at = coalesce(_due, response_due_at), row_version = row_version + 1 where id = c.id;
  insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, data)
  values (c.organization_id, c.station_id, c.id, 'assigned', public.ops_actor(), jsonb_build_object('assigned_to', _assignee, 'response_due_at', coalesce(_due, c.response_due_at)));
end $$;

create function public.case_comment(_case uuid, _note text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases; s public.stations;
begin
  select * into c from public.discrepancy_cases where id = _case;
  s := public.ops_station(c.station_id, array['assurance.update', 'operations.approve', 'operations.update', 'inventory.update']);
  if nullif(btrim(_note), '') is null then raise exception 'Write a note'; end if;
  insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note)
  values (c.organization_id, c.station_id, c.id, 'comment', public.ops_actor(), btrim(_note));
end $$;

create function public.case_close(_case uuid, _resolution text, _reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases; s public.stations; a uuid := public.ops_actor();
begin
  select * into c from public.discrepancy_cases where id = _case;
  s := public.ops_station(c.station_id, array['assurance.update', 'operations.approve']);
  if c.status = 'closed' then raise exception 'This case is already closed'; end if;
  if c.opened_by = a then raise exception 'You cannot close a case raised by your own report'; end if;
  if _resolution not in ('explained', 'approved_adjustment', 'no_action_needed', 'escalated') then raise exception 'Choose how the case was resolved'; end if;
  if nullif(btrim(_reason), '') is null then raise exception 'Give the reason for closing'; end if;
  update public.discrepancy_cases set status = 'closed', closed_by = a, closed_at = now(), closure_reason = btrim(_reason), resolution = _resolution, row_version = row_version + 1 where id = c.id;
  insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note, data)
  values (c.organization_id, c.station_id, c.id, 'closed', a, btrim(_reason), jsonb_build_object('resolution', _resolution));
end $$;

create function public.case_reopen(_case uuid, _reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.discrepancy_cases; s public.stations;
begin
  select * into c from public.discrepancy_cases where id = _case;
  s := public.ops_station(c.station_id, array['assurance.update', 'operations.approve']);
  if c.status <> 'closed' then raise exception 'This case is not closed'; end if;
  if nullif(btrim(_reason), '') is null then raise exception 'Give the reason for reopening'; end if;
  update public.discrepancy_cases set status = 'open', closed_by = null, closed_at = null, closure_reason = null, resolution = null, row_version = row_version + 1 where id = c.id;
  insert into public.discrepancy_case_events (organization_id, station_id, case_id, event_type, actor_id, note)
  values (c.organization_id, c.station_id, c.id, 'reopened', public.ops_actor(), btrim(_reason));
end $$;

-- ============ ACCOUNTING HAND-OFF QUEUE (consumed once by Phase 3) ============
create table public.pending_posting_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  event_type text not null check (event_type in ('fuel_sales', 'cash_custody', 'non_sale_dispensing', 'fuel_delivery', 'stock_adjustment', 'stock_opening_balance', 'stock_transfer')),
  source_type text not null, source_id uuid not null,
  source_ref text not null,
  business_date date not null,
  payload jsonb not null,
  status text not null default 'awaiting_accounting' check (status in ('awaiting_accounting', 'superseded')),
  superseded_at timestamptz, superseded_reason text,
  created_by uuid, created_at timestamptz not null default now(),
  unique (legal_entity_id, event_type, source_ref),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index pending_posting_events_station_idx on public.pending_posting_events (station_id, business_date);
create index pending_posting_events_source_idx on public.pending_posting_events (source_type, source_id);

create function public.pending_posting_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then raise exception 'pending_posting_events is append-only'; end if;
  if old.status <> 'awaiting_accounting' or new.status <> 'superseded'
     or (to_jsonb(new) - 'status' - 'superseded_at' - 'superseded_reason') <> (to_jsonb(old) - 'status' - 'superseded_at' - 'superseded_reason') then
    raise exception 'A queued accounting event can only be marked as superseded';
  end if;
  return new;
end $$;
create trigger pending_posting_events_guard before update or delete on public.pending_posting_events for each row execute function public.pending_posting_guard();

create function public.ops_outbox(_s public.stations, _event_type text, _source_type text, _source_id uuid, _source_ref text, _date date, _payload jsonb) returns void
language sql security definer set search_path = public as $$
  insert into public.pending_posting_events (organization_id, legal_entity_id, station_id, event_type, source_type, source_id, source_ref, business_date, payload, created_by)
  values (_s.organization_id, _s.legal_entity_id, _s.id, _event_type, _source_type, _source_id, _source_ref, _date, _payload, public.ops_actor())
  on conflict (legal_entity_id, event_type, source_ref) do nothing
$$;

-- ============ STOCK MOVEMENT LEDGER (quantities only; append-only) ============
create table public.stock_movements (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  tank_id uuid not null, product_id uuid not null,
  movement_type text not null check (movement_type in ('opening_balance', 'delivery', 'dispensing', 'return_to_tank', 'transfer_out', 'transfer_in', 'adjustment', 'reversal')),
  quantity numeric(14,3) not null check (quantity <> 0),
  occurred_at timestamptz not null, business_date date not null,
  source_type text not null, source_id uuid not null, source_line text not null default '',
  reverses_movement_id uuid unique references public.stock_movements (id) on delete restrict,
  reason text,
  balance_after numeric(14,3) not null,
  created_by uuid, created_at timestamptz not null default now(),
  check ((movement_type in ('opening_balance', 'delivery', 'return_to_tank', 'transfer_in') and quantity > 0)
      or (movement_type in ('dispensing', 'transfer_out') and quantity < 0)
      or movement_type in ('adjustment', 'reversal')),
  unique (tank_id, source_type, source_id, source_line),
  foreign key (station_id, product_id, tank_id) references public.tanks (station_id, product_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index stock_movements_tank_idx on public.stock_movements (tank_id, occurred_at);
create index stock_movements_station_idx on public.stock_movements (station_id, business_date);
create index stock_movements_source_idx on public.stock_movements (source_type, source_id);
create trigger stock_movements_immutable before update or delete on public.stock_movements for each row execute function public.ops_immutable();

create table public.tank_book_balances (
  tank_id uuid primary key references public.tanks (id) on delete restrict,
  organization_id uuid not null, station_id uuid not null,
  quantity numeric(14,3) not null default 0,
  movement_count integer not null default 0,
  last_movement_at timestamptz, updated_at timestamptz not null default now()
);
create index tank_book_balances_station_idx on public.tank_book_balances (station_id);

-- The only writer of the stock ledger. Same source line twice = one movement.
create function public.ops_move(_tank uuid, _type text, _qty numeric, _at timestamptz, _source_type text, _source_id uuid, _line text, _reason text default null, _reverses uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare t public.tanks; s public.stations; _id uuid; _bal numeric; _new numeric; _policy text;
begin
  select id into _id from public.stock_movements where tank_id = _tank and source_type = _source_type and source_id = _source_id and source_line = coalesce(_line, '');
  if _id is not null then return _id; end if;
  select * into t from public.tanks where id = _tank;
  if not found then raise exception 'Tank not found'; end if;
  select * into s from public.stations where id = t.station_id;
  if _qty is null or _qty = 0 then raise exception 'A stock movement needs a quantity'; end if;
  insert into public.tank_book_balances (tank_id, organization_id, station_id) values (t.id, t.organization_id, t.station_id) on conflict (tank_id) do nothing;
  select quantity into _bal from public.tank_book_balances where tank_id = t.id for update;
  -- a concurrent caller may have written the same line while we waited for the lock
  select id into _id from public.stock_movements where tank_id = _tank and source_type = _source_type and source_id = _source_id and source_line = coalesce(_line, '');
  if _id is not null then return _id; end if;
  _new := _bal + round(_qty, 3);
  if _new < 0 then
    select coalesce((select negative_stock_policy from public.station_settings where station_id = t.station_id), 'block') into _policy;
    if _policy = 'block' then
      raise exception 'This movement would make the book stock of tank % negative (% L)', t.code, _new;
    end if;
    perform public.ops_open_case(s, 'negative_book_stock', 'high', _source_type, _source_id, _source_id::text || ':' || t.id::text,
      'Book stock below zero in tank ' || t.code,
      'A recorded movement took the book stock of tank ' || t.code || ' to ' || _new || ' L. Book stock cannot really be negative: a delivery, opening balance or reading is missing or wrong. Review the source records.',
      null, _new);
  end if;
  insert into public.stock_movements (organization_id, legal_entity_id, station_id, tank_id, product_id, movement_type, quantity, occurred_at, business_date,
    source_type, source_id, source_line, reverses_movement_id, reason, balance_after, created_by)
  values (t.organization_id, t.legal_entity_id, t.station_id, t.id, t.product_id, _type, round(_qty, 3), _at, public.ops_business_date(t.station_id, _at),
    _source_type, _source_id, coalesce(_line, ''), _reverses, _reason, _new, public.ops_actor())
  returning id into _id;
  update public.tank_book_balances set quantity = _new, movement_count = movement_count + 1, last_movement_at = greatest(coalesce(last_movement_at, _at), _at), updated_at = now() where tank_id = t.id;
  return _id;
end $$;

-- Signed reversals of every not-yet-reversed movement of a source whose line starts with a prefix.
create function public.ops_reverse_source(_source_type text, _source_id uuid, _line_prefix text, _reason text) returns integer
language plpgsql security definer set search_path = public as $$
declare m record; n int := 0;
begin
  for m in select sm.* from public.stock_movements sm
            where sm.source_type = _source_type and sm.source_id = _source_id and sm.source_line like _line_prefix || '%' and sm.movement_type <> 'reversal'
              and not exists (select 1 from public.stock_movements r where r.reverses_movement_id = sm.id) order by sm.created_at loop
    perform public.ops_move(m.tank_id, 'reversal', -m.quantity, now(), 'reversal', m.id, '', _reason, m.id);
    n := n + 1;
  end loop;
  return n;
end $$;

-- ============ TANK READINGS ============
create table public.tank_readings (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  tank_id uuid not null,
  shift_id uuid, delivery_id uuid,
  kind text not null check (kind in ('opening', 'closing', 'delivery_before', 'delivery_after', 'spot')),
  method text not null check (method in ('dip', 'volume_entry')),
  dip_mm numeric(10,2) check (dip_mm >= 0), water_mm numeric(10,2) check (water_mm >= 0), temperature_c numeric(5,2),
  chart_id uuid references public.tank_calibration_charts (id) on delete restrict,
  volume_litres numeric(14,3) not null check (volume_litres >= 0),
  above_safe_capacity boolean not null default false,
  taken_at timestamptz not null,
  provenance text not null default 'manager_reported' check (provenance in ('manager_reported', 'evidence_attached', 'independently_verified', 'hardware_sourced')),
  recorded_by uuid, recorded_at timestamptz not null default now(),
  check ((method = 'dip' and dip_mm is not null and chart_id is not null) or method = 'volume_entry'),
  foreign key (station_id, tank_id) references public.tanks (station_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index tank_readings_tank_idx on public.tank_readings (tank_id, taken_at desc);
create index tank_readings_shift_idx on public.tank_readings (shift_id);
create index tank_readings_station_idx on public.tank_readings (station_id, taken_at desc);
create unique index tank_readings_shift_kind on public.tank_readings (shift_id, tank_id, kind) where shift_id is not null;

-- Converts a dip through the approved chart, or accepts a direct volume only where the tank is configured for it.
create function public.ops_tank_reading(_tank uuid, _kind text, _reading jsonb, _shift uuid default null, _delivery uuid default null) returns public.tank_readings
language plpgsql security definer set search_path = public as $$
declare t public.tanks; r public.tank_readings; _dip numeric := (_reading->>'dip_mm')::numeric; _vol numeric := (_reading->>'volume_litres')::numeric;
  _chart uuid; _method text; _at timestamptz := coalesce((_reading->>'taken_at')::timestamptz, now());
begin
  select * into t from public.tanks where id = _tank;
  if not found then raise exception 'Tank not found'; end if;
  if _at > now() + interval '5 minutes' then raise exception 'A reading cannot be taken in the future'; end if;
  if _dip is not null then
    select id into _chart from public.tank_calibration_charts where tank_id = t.id and status = 'approved';
    if _chart is null then raise exception 'Tank % has no approved calibration chart', t.code; end if;
    _vol := public.chart_volume(_chart, _dip); _method := 'dip';
  elsif _vol is not null then
    if t.measurement_method <> 'volume_entry' then raise exception 'Tank % is measured by dip; enter the dip height', t.code; end if;
    _method := 'volume_entry';
  else
    raise exception 'Enter the physical reading for tank %', t.code;
  end if;
  if _vol < 0 then raise exception 'A reading cannot be negative'; end if;
  if _vol > t.capacity_litres then raise exception 'Reading for tank % is above the tank capacity', t.code; end if;
  insert into public.tank_readings (organization_id, legal_entity_id, station_id, tank_id, shift_id, delivery_id, kind, method, dip_mm, water_mm, temperature_c, chart_id, volume_litres,
    above_safe_capacity, taken_at, provenance, recorded_by)
  values (t.organization_id, t.legal_entity_id, t.station_id, t.id, _shift, _delivery, _kind, _method, _dip, (_reading->>'water_mm')::numeric, (_reading->>'temperature_c')::numeric, _chart, round(_vol, 3),
    _vol > t.safe_capacity_litres, _at, coalesce(_reading->>'provenance', 'manager_reported'), public.ops_actor())
  returning * into r;
  return r;
end $$;

create function public.record_spot_tank_reading(_tank uuid, _reading jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare t public.tanks; s public.stations; r public.tank_readings;
begin
  select * into t from public.tanks where id = _tank;
  s := public.ops_station(t.station_id, array['inventory.create', 'operations.update']);
  r := public.ops_tank_reading(t.id, 'spot', _reading);
  return r.id;
end $$;

-- ============ STOCK ADJUSTMENTS (including approved opening balances) ============
create table public.stock_adjustments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  tank_id uuid not null,
  adjustment_type text not null check (adjustment_type in ('opening_balance', 'approved_loss', 'approved_gain', 'correction')),
  quantity numeric(14,3) not null check (quantity <> 0),
  occurred_at timestamptz not null,
  reason text not null check (length(btrim(reason)) > 0),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  requested_by uuid not null, requested_at timestamptz not null default now(),
  decided_by uuid, decided_at timestamptz, decision_reason text,
  idempotency_key text not null,
  check ((adjustment_type in ('opening_balance', 'approved_gain') and quantity > 0) or (adjustment_type = 'approved_loss' and quantity < 0) or adjustment_type = 'correction'),
  unique (station_id, idempotency_key),
  foreign key (station_id, tank_id) references public.tanks (station_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index stock_adjustments_tank_idx on public.stock_adjustments (tank_id);

create function public.request_stock_adjustment(_tank uuid, _type text, _quantity numeric, _reason text, _occurred_at timestamptz, _idempotency_key text) returns uuid
language plpgsql security definer set search_path = public as $$
declare t public.tanks; s public.stations; _out uuid; a uuid := public.ops_actor();
begin
  select * into t from public.tanks where id = _tank;
  s := public.ops_station(t.station_id, array['inventory.create', 'inventory.configure']);
  select id into _out from public.stock_adjustments where station_id = t.station_id and idempotency_key = _idempotency_key;
  if _out is not null then return _out; end if;
  if nullif(btrim(_idempotency_key), '') is null then raise exception 'Missing request key'; end if;
  if _type not in ('opening_balance', 'approved_loss', 'approved_gain', 'correction') then raise exception 'Unknown adjustment type'; end if;
  if _quantity is null or _quantity = 0 then raise exception 'Enter the quantity in litres'; end if;
  if nullif(btrim(_reason), '') is null then raise exception 'Give the reason for this adjustment'; end if;
  if _type in ('opening_balance', 'approved_gain') and _quantity < 0 then raise exception 'This adjustment must be a positive quantity'; end if;
  if _type = 'approved_loss' and _quantity > 0 then raise exception 'A loss must be entered as a negative quantity'; end if;
  if _type = 'opening_balance' then
    if exists (select 1 from public.stock_movements m where m.tank_id = t.id)
       or exists (select 1 from public.stock_adjustments x where x.tank_id = t.id and x.adjustment_type = 'opening_balance' and x.status <> 'rejected') then
      raise exception 'This tank already has an opening balance or recorded movements; use an adjustment instead'; end if;
    if _quantity > t.capacity_litres then raise exception 'Opening stock is above the tank capacity'; end if;
  end if;
  insert into public.stock_adjustments (organization_id, legal_entity_id, station_id, tank_id, adjustment_type, quantity, occurred_at, reason, requested_by, idempotency_key)
  values (t.organization_id, t.legal_entity_id, t.station_id, t.id, _type, round(_quantity, 3), coalesce(_occurred_at, now()), btrim(_reason), a, _idempotency_key) returning id into _out;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
  values (t.organization_id, t.legal_entity_id, t.station_id, 'stock_adjustment', _out, 'requested', a, btrim(_reason));
  return _out;
end $$;

create function public.decide_stock_adjustment(_adjustment uuid, _approve boolean, _reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare x public.stock_adjustments; s public.stations; a uuid := public.ops_actor();
begin
  select * into x from public.stock_adjustments where id = _adjustment for update;
  s := public.ops_station(x.station_id, array['inventory.approve']);
  if x.status <> 'pending' then raise exception 'This adjustment has already been decided'; end if;
  if x.requested_by = a then raise exception 'You cannot approve an adjustment you requested'; end if;
  if not _approve and nullif(btrim(_reason), '') is null then raise exception 'Give a reason for rejecting'; end if;
  update public.stock_adjustments set status = case when _approve then 'approved' else 'rejected' end, decided_by = a, decided_at = now(), decision_reason = nullif(btrim(_reason), '') where id = x.id;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
  values (x.organization_id, x.legal_entity_id, x.station_id, 'stock_adjustment', x.id, case when _approve then 'approved' else 'rejected' end, a, nullif(btrim(_reason), ''));
  if _approve then
    perform public.ops_move(x.tank_id, case when x.adjustment_type = 'opening_balance' then 'opening_balance' else 'adjustment' end, x.quantity, x.occurred_at, 'stock_adjustment', x.id, '', x.reason);
    perform public.ops_outbox(s, case when x.adjustment_type = 'opening_balance' then 'stock_opening_balance' else 'stock_adjustment' end, 'stock_adjustment', x.id,
      'stock_adjustment:' || x.id::text, public.ops_business_date(x.station_id, x.occurred_at),
      jsonb_build_object('tank_id', x.tank_id, 'adjustment_type', x.adjustment_type, 'litres', x.quantity::text, 'reason', x.reason, 'valuation', 'pending Phase 3 costing'));
  end if;
end $$;

-- ============ FUEL DELIVERIES ============
create table public.fuel_deliveries (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  tank_id uuid not null, product_id uuid not null,
  delivery_note_number text not null check (length(btrim(delivery_note_number)) > 0),
  supplier_name text not null check (length(btrim(supplier_name)) > 0),
  supplier_reference text, tanker_registration text, driver_name text,
  ordered_litres numeric(14,3) check (ordered_litres > 0),
  declared_litres numeric(14,3) not null check (declared_litres > 0),
  started_at timestamptz, finished_at timestamptz,
  before_reading_id uuid references public.tank_readings (id) on delete restrict,
  after_reading_id uuid references public.tank_readings (id) on delete restrict,
  before_volume numeric(14,3) not null, after_volume numeric(14,3) not null,
  dispensed_during_litres numeric(14,3) not null default 0 check (dispensed_during_litres >= 0),
  outbound_during_litres numeric(14,3) not null default 0 check (outbound_during_litres >= 0),
  other_inbound_litres numeric(14,3) not null default 0 check (other_inbound_litres >= 0),
  returns_during_litres numeric(14,3) not null default 0 check (returns_during_litres >= 0),
  adjustment_litres numeric(14,3) not null default 0, adjustment_reason text,
  measured_litres numeric(14,3) not null check (measured_litres > 0),
  variance_litres numeric(14,3) not null,
  measurement_status text not null check (measurement_status in ('measured', 'unverified')),
  unverified_reason text,
  safety_exception boolean not null default false,
  provenance text not null default 'manager_reported' check (provenance in ('manager_reported', 'evidence_attached', 'independently_verified', 'hardware_sourced')),
  status text not null default 'recorded' check (status in ('recorded', 'approved', 'rejected')),
  recorded_by uuid not null, recorded_at timestamptz not null default now(),
  decided_by uuid, decided_at timestamptz, decision_reason text,
  idempotency_key text not null,
  check (adjustment_litres = 0 or length(btrim(coalesce(adjustment_reason, ''))) > 0),
  unique (station_id, idempotency_key),
  foreign key (station_id, product_id, tank_id) references public.tanks (station_id, product_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create unique index fuel_deliveries_note_unique on public.fuel_deliveries (station_id, lower(delivery_note_number)) where status <> 'rejected';
create index fuel_deliveries_tank_idx on public.fuel_deliveries (tank_id, recorded_at desc);
alter table public.tank_readings add constraint tank_readings_delivery_fkey foreign key (delivery_id) references public.fuel_deliveries (id) on delete restrict;

create function public.record_delivery(_tank uuid, _d jsonb, _idempotency_key text) returns uuid
language plpgsql security definer set search_path = public as $$
declare t public.tanks; s public.stations; _id uuid := gen_random_uuid(); _existing uuid; a uuid := public.ops_actor();
  rb public.tank_readings; ra public.tank_readings; st public.station_settings;
  _started timestamptz := (_d->>'started_at')::timestamptz; _finished timestamptz := (_d->>'finished_at')::timestamptz;
  _declared numeric := (_d->>'declared_litres')::numeric;
  _disp numeric := coalesce((_d->>'dispensed_during_litres')::numeric, 0); _outb numeric := coalesce((_d->>'outbound_during_litres')::numeric, 0);
  _inb numeric := coalesce((_d->>'other_inbound_litres')::numeric, 0); _ret numeric := coalesce((_d->>'returns_during_litres')::numeric, 0);
  _adj numeric := coalesce((_d->>'adjustment_litres')::numeric, 0);
  _measured numeric; _var numeric; _mstatus text := 'measured'; _why text; _tol numeric; _mult numeric;
begin
  select * into t from public.tanks where id = _tank;
  s := public.ops_station(t.station_id, array['inventory.create']);
  select id into _existing from public.fuel_deliveries where station_id = t.station_id and idempotency_key = _idempotency_key;
  if _existing is not null then return _existing; end if;
  if nullif(btrim(_idempotency_key), '') is null then raise exception 'Missing request key'; end if;
  if nullif(btrim(_d->>'delivery_note_number'), '') is null then raise exception 'Enter the delivery note number'; end if;
  if nullif(btrim(_d->>'supplier_name'), '') is null then raise exception 'Enter the supplier name'; end if;
  if _declared is null or _declared <= 0 then raise exception 'Enter the quantity declared on the delivery note'; end if;
  if exists (select 1 from public.fuel_deliveries f where f.station_id = t.station_id and lower(f.delivery_note_number) = lower(btrim(_d->>'delivery_note_number')) and f.status <> 'rejected') then
    raise exception 'A delivery with this delivery note number is already recorded'; end if;
  if _disp < 0 or _outb < 0 or _inb < 0 or _ret < 0 then raise exception 'Quantities during the delivery cannot be negative'; end if;
  if _adj <> 0 and nullif(btrim(_d->>'adjustment_reason'), '') is null then raise exception 'Explain the adjustment'; end if;
  if _d->'before' is null or _d->'after' is null then raise exception 'Enter the tank reading before and after the delivery'; end if;
  rb := public.ops_tank_reading(t.id, 'delivery_before', (_d->'before') || jsonb_build_object('taken_at', coalesce(_d->'before'->>'taken_at', _d->>'started_at')));
  ra := public.ops_tank_reading(t.id, 'delivery_after', (_d->'after') || jsonb_build_object('taken_at', coalesce(_d->'after'->>'taken_at', _d->>'finished_at')));
  -- measured receipt: what entered the tank, after removing every other flow during the measurement window
  _measured := round(ra.volume_litres - rb.volume_litres + _disp + _outb - _inb - _ret + _adj, 3);
  if _measured <= 0 then raise exception 'The measured receipt is not greater than zero; check the readings'; end if;
  if _started is null or _finished is null or (_d->'before'->>'taken_at') is null or (_d->'after'->>'taken_at') is null then
    _mstatus := 'unverified'; _why := 'Measurement times are missing';
  elsif not (rb.taken_at <= _started and _started <= _finished and _finished <= ra.taken_at) then
    _mstatus := 'unverified'; _why := 'The readings were not taken before the start and after the end of the delivery';
  end if;
  _var := round(_measured - _declared, 3);
  insert into public.fuel_deliveries (id, organization_id, legal_entity_id, station_id, tank_id, product_id, delivery_note_number, supplier_name, supplier_reference, tanker_registration, driver_name,
    ordered_litres, declared_litres, started_at, finished_at, before_reading_id, after_reading_id, before_volume, after_volume, dispensed_during_litres, outbound_during_litres,
    other_inbound_litres, returns_during_litres, adjustment_litres, adjustment_reason, measured_litres, variance_litres, measurement_status, unverified_reason, safety_exception, provenance, recorded_by, idempotency_key)
  values (_id, t.organization_id, t.legal_entity_id, t.station_id, t.id, t.product_id, btrim(_d->>'delivery_note_number'), btrim(_d->>'supplier_name'), nullif(btrim(_d->>'supplier_reference'), ''),
    nullif(btrim(_d->>'tanker_registration'), ''), nullif(btrim(_d->>'driver_name'), ''), (_d->>'ordered_litres')::numeric, _declared, _started, _finished, rb.id, ra.id, rb.volume_litres, ra.volume_litres,
    _disp, _outb, _inb, _ret, _adj, nullif(btrim(_d->>'adjustment_reason'), ''), _measured, _var, _mstatus, _why, ra.above_safe_capacity, coalesce(_d->>'provenance', 'manager_reported'), a, _idempotency_key);
  update public.tank_readings set delivery_id = _id where id in (rb.id, ra.id);
  perform public.ops_move(t.id, 'delivery', _measured, coalesce(_finished, ra.taken_at), 'delivery', _id, '', 'Delivery note ' || btrim(_d->>'delivery_note_number'));
  select * into st from public.station_settings where station_id = t.station_id;
  _tol := coalesce(st.delivery_variance_abs_litres, 0); _mult := coalesce(st.critical_multiplier, 5);
  if abs(_var) > _tol then
    perform public.ops_open_case(s, 'delivery_variance', case when abs(_var) > _tol * _mult and _tol > 0 then 'critical' else 'high' end, 'delivery', _id, _id::text,
      'Delivery ' || btrim(_d->>'delivery_note_number') || ': measured differs from declared',
      'Measured receipt ' || _measured || ' L against ' || _declared || ' L declared (' || _var || ' L). The physical reading was not changed to match the delivery note. Review the measurements and the supplier documents.',
      null, _var);
  end if;
  if _mstatus = 'unverified' then
    perform public.ops_open_case(s, 'delivery_unverified', 'medium', 'delivery', _id, _id::text, 'Delivery ' || btrim(_d->>'delivery_note_number') || ': measurement not verified', _why || '. The receipt is recorded but needs review.', null, _measured);
  end if;
  if ra.above_safe_capacity then
    perform public.ops_open_case(s, 'tank_over_safe_capacity', 'critical', 'delivery', _id, _id::text, 'Tank ' || t.code || ' is above its safe working capacity',
      'The reading after delivery (' || ra.volume_litres || ' L) is above the safe working capacity (' || t.safe_capacity_litres || ' L). Follow the site emergency procedure now and arrange an inspection by a qualified person. This record is kept as an exception and cannot be approved.',
      null, round(ra.volume_litres - t.safe_capacity_litres, 3));
  end if;
  return _id;
end $$;

create function public.decide_delivery(_delivery uuid, _approve boolean, _reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare f public.fuel_deliveries; s public.stations; a uuid := public.ops_actor();
begin
  select * into f from public.fuel_deliveries where id = _delivery for update;
  s := public.ops_station(f.station_id, array['inventory.approve']);
  if f.status <> 'recorded' then raise exception 'This delivery has already been decided'; end if;
  if f.recorded_by = a then raise exception 'You cannot approve a delivery you recorded'; end if;
  if _approve and f.safety_exception then raise exception 'This delivery took the tank above its safe working capacity; it stays recorded as an exception and cannot be approved'; end if;
  if nullif(btrim(_reason), '') is null and (not _approve or f.measurement_status = 'unverified') then raise exception 'Give a reason for this decision'; end if;
  update public.fuel_deliveries set status = case when _approve then 'approved' else 'rejected' end, decided_by = a, decided_at = now(), decision_reason = nullif(btrim(_reason), '') where id = f.id;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
  values (f.organization_id, f.legal_entity_id, f.station_id, 'delivery', f.id, case when _approve then 'approved' else 'rejected' end, a, nullif(btrim(_reason), ''));
  if _approve then
    perform public.ops_outbox(s, 'fuel_delivery', 'delivery', f.id, 'delivery:' || f.id::text, public.ops_business_date(f.station_id, coalesce(f.finished_at, f.recorded_at)),
      jsonb_build_object('tank_id', f.tank_id, 'product_id', f.product_id, 'delivery_note_number', f.delivery_note_number, 'supplier_name', f.supplier_name,
        'measured_litres', f.measured_litres::text, 'declared_litres', f.declared_litres::text, 'variance_litres', f.variance_litres::text,
        'measurement_status', f.measurement_status, 'cost', 'pending Phase 4 supplier invoice'));
  else
    perform public.ops_reverse_source('delivery', f.id, '', 'Delivery rejected: ' || btrim(_reason));
  end if;
end $$;

-- ============ STOCK TRANSFERS ============
create table public.stock_transfers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null,
  station_id uuid not null, tank_id uuid not null,
  to_station_id uuid not null, to_tank_id uuid not null,
  product_id uuid not null,
  dispatched_litres numeric(14,3) not null check (dispatched_litres > 0),
  received_litres numeric(14,3) not null default 0 check (received_litres >= 0),
  dispatched_at timestamptz not null, dispatched_by uuid not null,
  closed_at timestamptz, closed_by uuid,
  reference text,
  status text not null default 'in_transit' check (status in ('in_transit', 'received', 'received_with_mismatch')),
  idempotency_key text not null,
  check (tank_id <> to_tank_id and received_litres <= dispatched_litres),
  unique (station_id, idempotency_key),
  foreign key (station_id, product_id, tank_id) references public.tanks (station_id, product_id, id) on delete restrict,
  foreign key (to_station_id, product_id, to_tank_id) references public.tanks (station_id, product_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, to_station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index stock_transfers_to_idx on public.stock_transfers (to_station_id, status);
create index stock_transfers_from_idx on public.stock_transfers (station_id, dispatched_at desc);

create table public.stock_transfer_receipts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, station_id uuid not null,
  transfer_id uuid not null references public.stock_transfers (id) on delete restrict,
  litres numeric(14,3) not null check (litres > 0),
  received_at timestamptz not null, received_by uuid not null,
  idempotency_key text not null,
  unique (transfer_id, idempotency_key)
);
create index stock_transfer_receipts_station_idx on public.stock_transfer_receipts (station_id);
create trigger stock_transfer_receipts_immutable before update or delete on public.stock_transfer_receipts for each row execute function public.ops_immutable();

create function public.dispatch_transfer(_from_tank uuid, _to_tank uuid, _litres numeric, _dispatched_at timestamptz, _reference text, _idempotency_key text) returns uuid
language plpgsql security definer set search_path = public as $$
declare f public.tanks; t public.tanks; s public.stations; _out uuid; _id uuid := gen_random_uuid();
begin
  select * into f from public.tanks where id = _from_tank;
  s := public.ops_station(f.station_id, array['inventory.create']);
  select id into _out from public.stock_transfers where station_id = f.station_id and idempotency_key = _idempotency_key;
  if _out is not null then return _out; end if;
  if nullif(btrim(_idempotency_key), '') is null then raise exception 'Missing request key'; end if;
  select * into t from public.tanks where id = _to_tank and organization_id = f.organization_id;
  if not found then raise exception 'Receiving tank not found in this organization'; end if;
  if t.id = f.id then raise exception 'Choose a different receiving tank'; end if;
  if t.legal_entity_id <> f.legal_entity_id then raise exception 'Transfers between legal entities are not available yet'; end if;
  if t.product_id <> f.product_id then raise exception 'Both tanks must hold the same product'; end if;
  if _litres is null or _litres <= 0 then raise exception 'Enter the quantity dispatched'; end if;
  insert into public.stock_transfers (id, organization_id, legal_entity_id, station_id, tank_id, to_station_id, to_tank_id, product_id, dispatched_litres, dispatched_at, dispatched_by, reference, idempotency_key)
  values (_id, f.organization_id, f.legal_entity_id, f.station_id, f.id, t.station_id, t.id, f.product_id, round(_litres, 3), coalesce(_dispatched_at, now()), public.ops_actor(), nullif(btrim(_reference), ''), _idempotency_key);
  perform public.ops_move(f.id, 'transfer_out', -round(_litres, 3), coalesce(_dispatched_at, now()), 'transfer', _id, 'out', 'Transfer dispatched');
  return _id;
end $$;

create function public.receive_transfer(_transfer uuid, _litres numeric, _received_at timestamptz, _final boolean, _idempotency_key text) returns text
language plpgsql security definer set search_path = public as $$
declare x public.stock_transfers; s public.stations; fs public.stations; t public.tanks; _rid uuid; _total numeric; a uuid := public.ops_actor(); _bal numeric;
begin
  select * into x from public.stock_transfers where id = _transfer for update;
  s := public.ops_station(x.to_station_id, array['inventory.create']);
  if exists (select 1 from public.stock_transfer_receipts r where r.transfer_id = x.id and r.idempotency_key = _idempotency_key) then return x.status; end if;
  if nullif(btrim(_idempotency_key), '') is null then raise exception 'Missing request key'; end if;
  if x.status <> 'in_transit' then raise exception 'This transfer is already closed'; end if;
  if coalesce(_litres, 0) < 0 then raise exception 'Enter the quantity received'; end if;
  if coalesce(_litres, 0) = 0 and not coalesce(_final, false) then raise exception 'Enter the quantity received'; end if;
  _total := x.received_litres + coalesce(_litres, 0);
  if _total > x.dispatched_litres then raise exception 'Received quantity is greater than the quantity still in transit'; end if;
  select * into t from public.tanks where id = x.to_tank_id;
  if coalesce(_litres, 0) > 0 then
    insert into public.stock_transfer_receipts (organization_id, station_id, transfer_id, litres, received_at, received_by, idempotency_key)
    values (x.organization_id, x.to_station_id, x.id, round(_litres, 3), coalesce(_received_at, now()), a, _idempotency_key) returning id into _rid;
    perform public.ops_move(x.to_tank_id, 'transfer_in', round(_litres, 3), coalesce(_received_at, now()), 'transfer_receipt', _rid, '', 'Transfer received');
    select quantity into _bal from public.tank_book_balances where tank_id = t.id;
    if _bal > t.safe_capacity_litres then
      perform public.ops_open_case(s, 'tank_over_safe_capacity', 'critical', 'transfer', x.id, x.id::text, 'Tank ' || t.code || ' book stock is above its safe working capacity',
        'After this receipt the book stock (' || _bal || ' L) is above the safe working capacity (' || t.safe_capacity_litres || ' L). Take a physical reading, follow the site emergency procedure if the tank is overfilled and arrange an inspection by a qualified person.',
        null, round(_bal - t.safe_capacity_litres, 3));
    end if;
  end if;
  if coalesce(_final, false) or _total = x.dispatched_litres then
    update public.stock_transfers set received_litres = _total, status = case when _total = x.dispatched_litres then 'received' else 'received_with_mismatch' end, closed_at = now(), closed_by = a where id = x.id;
    select * into fs from public.stations where id = x.station_id;
    if _total <> x.dispatched_litres then
      perform public.ops_open_case(s, 'transfer_mismatch', 'high', 'transfer', x.id, x.id::text, 'Transfer received short',
        'Dispatched ' || x.dispatched_litres || ' L, received ' || _total || ' L (' || (_total - x.dispatched_litres) || ' L). The missing quantity stays out of both tanks until it is explained and an approved adjustment is recorded.',
        null, round(_total - x.dispatched_litres, 3));
    end if;
    perform public.ops_outbox(fs, 'stock_transfer', 'transfer', x.id, 'transfer:' || x.id::text, public.ops_business_date(x.station_id, x.dispatched_at),
      jsonb_build_object('from_tank_id', x.tank_id, 'to_tank_id', x.to_tank_id, 'to_station_id', x.to_station_id, 'product_id', x.product_id,
        'dispatched_litres', x.dispatched_litres::text, 'received_litres', _total::text, 'valuation', 'pending Phase 3 costing'));
    return case when _total = x.dispatched_litres then 'received' else 'received_with_mismatch' end;
  end if;
  update public.stock_transfers set received_litres = _total where id = x.id;
  return 'in_transit';
end $$;

-- ============ GRANTS, RLS, AUDIT ============
grant select on public.discrepancy_cases, public.discrepancy_case_events, public.pending_posting_events, public.stock_movements, public.tank_book_balances,
  public.tank_readings, public.stock_adjustments, public.fuel_deliveries, public.stock_transfers, public.stock_transfer_receipts to authenticated;
grant all on public.discrepancy_cases, public.discrepancy_case_events, public.pending_posting_events, public.stock_movements, public.tank_book_balances,
  public.tank_readings, public.stock_adjustments, public.fuel_deliveries, public.stock_transfers, public.stock_transfer_receipts to service_role;

do $$
declare t text;
begin
  foreach t in array array['discrepancy_cases','discrepancy_case_events','pending_posting_events','stock_movements','tank_book_balances','tank_readings','stock_adjustments','fuel_deliveries','stock_transfer_receipts'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format($p$create policy %I on public.%I for select to authenticated using (station_id in (select public.perm_any_station_ids(array['operations.view','inventory.view','assurance.view'])))$p$, t || '_select', t);
  end loop;
end $$;
alter table public.stock_transfers enable row level security;
create policy stock_transfers_select on public.stock_transfers for select to authenticated
  using (station_id in (select public.perm_any_station_ids(array['operations.view','inventory.view','assurance.view']))
      or to_station_id in (select public.perm_any_station_ids(array['operations.view','inventory.view','assurance.view'])));

do $$
declare t text;
begin
  foreach t in array array['discrepancy_cases','stock_adjustments','fuel_deliveries','stock_transfers','pending_posting_events'] loop
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_row()', 'audit_' || t, t);
  end loop;
end $$;

revoke execute on function public.ops_open_case(public.stations, text, text, text, uuid, text, text, text, numeric, numeric), public.pending_posting_guard(),
  public.ops_outbox(public.stations, text, text, uuid, text, date, jsonb), public.ops_move(uuid, text, numeric, timestamptz, text, uuid, text, text, uuid),
  public.ops_reverse_source(text, uuid, text, text), public.ops_tank_reading(uuid, text, jsonb, uuid, uuid),
  public.case_assign(uuid, uuid, timestamptz), public.case_comment(uuid, text), public.case_close(uuid, text, text), public.case_reopen(uuid, text),
  public.record_spot_tank_reading(uuid, jsonb), public.request_stock_adjustment(uuid, text, numeric, text, timestamptz, text), public.decide_stock_adjustment(uuid, boolean, text),
  public.record_delivery(uuid, jsonb, text), public.decide_delivery(uuid, boolean, text),
  public.dispatch_transfer(uuid, uuid, numeric, timestamptz, text, text), public.receive_transfer(uuid, numeric, timestamptz, boolean, text) from public, anon, authenticated;
grant execute on function public.case_assign(uuid, uuid, timestamptz), public.case_comment(uuid, text), public.case_close(uuid, text, text), public.case_reopen(uuid, text),
  public.record_spot_tank_reading(uuid, jsonb), public.request_stock_adjustment(uuid, text, numeric, text, timestamptz, text), public.decide_stock_adjustment(uuid, boolean, text),
  public.record_delivery(uuid, jsonb, text), public.decide_delivery(uuid, boolean, text),
  public.dispatch_transfer(uuid, uuid, numeric, timestamptz, text, text), public.receive_transfer(uuid, numeric, timestamptz, boolean, text) to authenticated, service_role;
