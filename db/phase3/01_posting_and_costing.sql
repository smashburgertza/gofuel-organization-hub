-- Phase 3 (1 of 2): accounting settings, account mapping, moving weighted-average stock value and the posting of
-- approved operational records to the ledger.
--   * Nothing is posted automatically. A person with the right to post for the legal entity posts each record, in
--     date order, after the account mapping has been confirmed and the posting start date and tax treatment are set.
--   * post_journal remains the only writer of journals. Every operational record is posted at most once per attempt
--     (source reference "<event id>:<attempt>"); a retry returns the journal already posted.
--   * A posted record can no longer be reopened or replaced by operations: its posting is reversed first, which also
--     takes its stock value back out.
--   * No tax rate, unit cost or supplier price is assumed. Values of opening stock and deliveries are entered by the
--     person who posts them.
-- Existing journals, events and operational records are not rewritten.

-- ============ 1. ACCOUNTS ADDED TO EVERY CHART ============
create function public.seed_chart_phase3(_entity uuid) returns void
language sql security definer set search_path = public as $$
  insert into public.chart_of_accounts (organization_id, legal_entity_id, code, name, account_type, subtype, normal_balance, pl_section)
  select e.organization_id, e.id, v.code, v.name, v.account_type, v.subtype, v.normal_balance, v.pl_section
  from public.legal_entities e, (values
    ('1030','Cash in transit','asset','cash','debit',null),
    ('1160','Card settlement clearing','asset','bank','debit',null),
    ('1170','Bank transfers awaiting confirmation','asset','bank','debit',null),
    ('1180','Other electronic receipts awaiting confirmation','asset','bank','debit',null),
    ('1250','Station differences under review','asset','other','debit',null),
    ('3090','Opening balance equity','equity','capital','credit',null),
    ('4095','Sales discounts and refunds','revenue','fuel_sales','debit','revenue'),
    ('4910','Stock gains','revenue','other_income','credit','other_income'),
    ('6180','Station expenses awaiting classification','expense','operating','debit','operating_expense'),
    ('6190','Internal fuel use and testing','expense','operating','debit','operating_expense')
  ) as v(code, name, account_type, subtype, normal_balance, pl_section)
  where e.id = _entity
  on conflict (legal_entity_id, code) do nothing
$$;
select public.seed_chart_phase3(e.id) from public.legal_entities e;

-- ============ 2. SETTINGS AND ACCOUNT MAPPING ============
create table public.accounting_settings (
  legal_entity_id uuid primary key,
  organization_id uuid not null,
  costing_method text not null default 'moving_weighted_average' check (costing_method = 'moving_weighted_average'),
  sales_tax_policy text not null default 'not_set' check (sales_tax_policy in ('not_set', 'none', 'inclusive')),
  sales_tax_rate_pct numeric(7,4) check (sales_tax_rate_pct > 0 and sales_tax_rate_pct < 100),
  operational_posting_from date,
  mappings_confirmed_at timestamptz, mappings_confirmed_by uuid,
  updated_at timestamptz not null default now(), updated_by uuid,
  check ((sales_tax_policy = 'inclusive') = (sales_tax_rate_pct is not null)),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create index accounting_settings_org_idx on public.accounting_settings (organization_id);

create table public.account_mappings (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null,
  role text not null, product_id uuid, account_id uuid not null,
  updated_at timestamptz not null default now(), updated_by uuid,
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict,
  foreign key (legal_entity_id, account_id) references public.chart_of_accounts (legal_entity_id, id) on delete restrict,
  foreign key (organization_id, product_id) references public.fuel_products (organization_id, id) on delete restrict
);
create unique index account_mappings_one_per_role on public.account_mappings (legal_entity_id, role, coalesce(product_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index account_mappings_account_idx on public.account_mappings (legal_entity_id, account_id);
create index account_mappings_product_idx on public.account_mappings (organization_id, product_id);

-- The fixed list of posting roles. Each one is an account the posting rules need.
create function public.posting_roles() returns table (role text, label text, per_product boolean, default_code text, sort int)
language sql immutable set search_path = public as $$
  select * from (values
    ('station_cash', 'Cash held at the station', false, '1010', 1),
    ('cash_in_transit', 'Cash deposits and transfers on the way', false, '1030', 2),
    ('mobile_money_clearing', 'Mobile money sales awaiting settlement', false, '1150', 3),
    ('card_clearing', 'Card sales awaiting settlement', false, '1160', 4),
    ('bank_transfer_clearing', 'Bank transfer sales awaiting confirmation', false, '1170', 5),
    ('electronic_clearing', 'Other and electronic receipts awaiting confirmation', false, '1180', 6),
    ('receivable', 'Customer debts', false, '1200', 7),
    ('customer_prepayments', 'Customer prepayments', false, '2300', 8),
    ('differences_under_review', 'Shortages and overs under review', false, '1250', 9),
    ('goods_received_not_invoiced', 'Fuel received, supplier invoice awaited', false, '2020', 10),
    ('opening_balance_equity', 'Opening balances', false, '3090', 11),
    ('stock_loss', 'Approved stock losses', false, '6140', 12),
    ('stock_gain', 'Stock gains', false, '4910', 13),
    ('internal_fuel_use', 'Internal fuel use and testing', false, '6190', 14),
    ('sales_discounts', 'Sales discounts', false, '4095', 15),
    ('sales_refunds', 'Sales refunds', false, '4095', 16),
    ('station_expenses', 'Station cash expenses awaiting classification', false, '6180', 17),
    ('sales_tax_payable', 'Tax on sales', false, '2100', 18),
    ('inventory', 'Stock', true, null, 19),
    ('revenue', 'Sales', true, null, 20),
    ('cost_of_sales', 'Cost of sales', true, null, 21)
  ) as v(role, label, per_product, default_code, sort)
$$;

-- Creates the settings row and any missing default mapping. A mapping added after confirmation withdraws the confirmation.
create function public.accounting_settings_ensure(_entity uuid) returns void
language plpgsql security definer set search_path = public as $$
declare _n int;
begin
  insert into public.accounting_settings (legal_entity_id, organization_id)
  select e.id, e.organization_id from public.legal_entities e where e.id = _entity on conflict (legal_entity_id) do nothing;
  with ins as (
    insert into public.account_mappings (organization_id, legal_entity_id, role, product_id, account_id)
    select e.organization_id, e.id, q.role, q.product_id, a.id
    from public.legal_entities e
    join lateral (
      select r.role, null::uuid as product_id, r.default_code as code from public.posting_roles() r where not r.per_product
      union all
      select r.role, p.id,
             case p.code when 'PMS' then case r.role when 'inventory' then '1310' when 'revenue' then '4010' else '5010' end
                         when 'AGO' then case r.role when 'inventory' then '1320' when 'revenue' then '4020' else '5020' end
                         when 'IK'  then case r.role when 'inventory' then '1330' when 'revenue' then '4030' else '5030' end end
      from public.posting_roles() r join public.fuel_products p on p.organization_id = e.organization_id and p.is_active where r.per_product
    ) q on true
    join public.chart_of_accounts a on a.legal_entity_id = e.id and a.code = q.code and a.is_active and a.is_postable
    where e.id = _entity
    on conflict (legal_entity_id, role, coalesce(product_id, '00000000-0000-0000-0000-000000000000'::uuid)) do nothing
    returning 1)
  select count(*) into _n from ins;
  if _n > 0 then
    update public.accounting_settings set mappings_confirmed_at = null, mappings_confirmed_by = null
     where legal_entity_id = _entity and mappings_confirmed_at is not null;
  end if;
end $$;
select public.accounting_settings_ensure(e.id) from public.legal_entities e;

-- The demonstration ledger already covers its operational scenario (journals to 16 December 2026), so the demonstration
-- entities post operational records only from the day after their last existing journal.
update public.accounting_settings s
   set operational_posting_from = q.d + 1
  from (select je.legal_entity_id, max(je.entry_date) d from public.journal_entries je
          join public.organizations o on o.id = je.organization_id and o.is_demo group by 1) q
 where q.legal_entity_id = s.legal_entity_id;

create or replace function public.legal_entity_after_insert() returns trigger
language plpgsql security definer set search_path = public as $$
declare _today date := (now() at time zone 'Africa/Dar_es_Salaam')::date;
begin
  perform public.seed_default_chart(new.id);
  perform public.seed_chart_additions(new.id);
  perform public.seed_chart_phase3(new.id);
  perform public.ensure_periods(new.id, date_trunc('year', _today)::date, (date_trunc('year', _today) + interval '1 year - 1 day')::date);
  perform public.accounting_settings_ensure(new.id);
  return new;
end $$;

create function public.fuel_product_after_insert() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.accounting_settings_ensure(e.id) from public.legal_entities e where e.organization_id = new.organization_id;
  return new;
end $$;
create trigger fuel_products_seed_mappings after insert on public.fuel_products for each row execute function public.fuel_product_after_insert();

-- Account for a posting role; refuses with the role's name when nothing usable is mapped.
create function public.posting_account(_entity uuid, _role text, _product uuid default null) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare _acc uuid; _label text; _per boolean;
begin
  select r.label, r.per_product into _label, _per from public.posting_roles() r where r.role = _role;
  if _label is null then raise exception 'Unknown posting role %', _role; end if;
  select m.account_id into _acc from public.account_mappings m
    join public.chart_of_accounts a on a.id = m.account_id and a.is_active and a.is_postable
   where m.legal_entity_id = _entity and m.role = _role and m.product_id is not distinct from (case when _per then _product end);
  if _acc is null then
    raise exception 'No account is mapped for "%"%', _label,
      case when _per then ' of ' || coalesce((select p.name from public.fuel_products p where p.id = _product), 'this product') else '' end;
  end if;
  return _acc;
end $$;

-- One journal line as a one-element array, or nothing when the amount is zero.
create function public.posting_line(_entity uuid, _role text, _product uuid, _debit numeric, _credit numeric, _station uuid, _qty numeric, _memo text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(_debit, 0) < 0 or coalesce(_credit, 0) < 0 then raise exception 'A posting amount cannot be negative'; end if;
  if coalesce(_debit, 0) = 0 and coalesce(_credit, 0) = 0 then return '[]'::jsonb; end if;
  return jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
    'account_id', public.posting_account(_entity, _role, _product), 'station_id', _station, 'product_id', _product,
    'debit', nullif(round(coalesce(_debit, 0), 2), 0), 'credit', nullif(round(coalesce(_credit, 0), 2), 0), 'quantity', _qty, 'memo', _memo)));
end $$;

-- ============ 3. STOCK VALUE (moving weighted average by station and product) ============
create table public.inventory_cost_balances (
  station_id uuid not null, product_id uuid not null,
  organization_id uuid not null, legal_entity_id uuid not null,
  quantity numeric(20,3) not null default 0 check (quantity >= 0),
  value numeric(20,2) not null default 0 check (value >= 0),
  last_movement_date date,
  updated_at timestamptz not null default now(),
  primary key (station_id, product_id),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict,
  foreign key (organization_id, product_id) references public.fuel_products (organization_id, id) on delete restrict
);
create index inventory_cost_balances_entity_idx on public.inventory_cost_balances (organization_id, legal_entity_id);
create index inventory_cost_balances_product_idx on public.inventory_cost_balances (organization_id, product_id);

create table public.inventory_cost_movements (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity,
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null, product_id uuid not null,
  movement_date date not null,
  kind text not null check (kind in ('opening', 'purchase', 'sale', 'internal_use', 'loss', 'gain', 'transfer_out', 'transfer_in', 'reversal')),
  quantity numeric(20,3) not null, value numeric(20,2) not null, unit_cost numeric(20,6),
  quantity_after numeric(20,3) not null, value_after numeric(20,2) not null,
  journal_entry_id uuid not null references public.journal_entries (id) on delete restrict,
  event_id uuid references public.pending_posting_events (id) on delete restrict,
  reverses_movement_id uuid unique references public.inventory_cost_movements (id) on delete restrict,
  created_by uuid, created_at timestamptz not null default now(),
  foreign key (station_id, product_id) references public.inventory_cost_balances (station_id, product_id) on delete restrict
);
create index inventory_cost_movements_station_idx on public.inventory_cost_movements (station_id, product_id, seq);
create index inventory_cost_movements_journal_idx on public.inventory_cost_movements (journal_entry_id);
create index inventory_cost_movements_event_idx on public.inventory_cost_movements (event_id);
create index inventory_cost_movements_entity_idx on public.inventory_cost_movements (organization_id, legal_entity_id);

create function public.cost_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then raise exception 'Stock value records cannot be deleted'; end if;
  if coalesce(current_setting('app.cost_write', true), '') <> '1' or (tg_table_name = 'inventory_cost_movements' and tg_op = 'UPDATE') then
    raise exception 'Stock value is changed only by posting to the ledger';
  end if;
  return new;
end $$;
create trigger inventory_cost_balances_guard before insert or update or delete on public.inventory_cost_balances for each row execute function public.cost_guard();
create trigger inventory_cost_movements_guard before insert or update or delete on public.inventory_cost_movements for each row execute function public.cost_guard();

-- Value of a quantity taken out at the current average. Refuses when the ledger does not hold that much.
create function public.cost_quote(_station uuid, _product uuid, _qty numeric) returns numeric
language plpgsql security definer set search_path = public as $$
declare b public.inventory_cost_balances;
begin
  if coalesce(_qty, 0) <= 0 then raise exception 'A quantity taken out of stock must be greater than zero'; end if;
  select * into b from public.inventory_cost_balances where station_id = _station and product_id = _product for update;
  if not found or b.quantity < _qty then
    raise exception 'The ledger holds % L of % at % but this record takes out % L. Post the opening stock value or the missing delivery first',
      coalesce(b.quantity, 0), (select p.name from public.fuel_products p where p.id = _product), (select s.name from public.stations s where s.id = _station), _qty;
  end if;
  return case when b.quantity = _qty then b.value else round(_qty * b.value / b.quantity, 2) end;
end $$;

create function public.cost_apply(_station uuid, _product uuid, _date date, _kind text, _qty numeric, _value numeric, _journal uuid, _event uuid, _reverses uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare b public.inventory_cost_balances; _q numeric; _v numeric;
begin
  perform set_config('app.cost_write', '1', true);
  insert into public.inventory_cost_balances (station_id, product_id, organization_id, legal_entity_id)
  select s.id, _product, s.organization_id, s.legal_entity_id from public.stations s where s.id = _station
  on conflict (station_id, product_id) do nothing;
  select * into b from public.inventory_cost_balances where station_id = _station and product_id = _product for update;
  _q := b.quantity + _qty; _v := b.value + _value;
  if _q < 0 or _v < 0 or (_q = 0 and _v <> 0) then
    perform set_config('app.cost_write', '', true);
    raise exception 'Stock value cannot go below zero for % at %', (select p.name from public.fuel_products p where p.id = _product), (select s.name from public.stations s where s.id = _station);
  end if;
  update public.inventory_cost_balances set quantity = _q, value = _v, last_movement_date = greatest(coalesce(last_movement_date, _date), _date), updated_at = now()
   where station_id = _station and product_id = _product;
  insert into public.inventory_cost_movements (organization_id, legal_entity_id, station_id, product_id, movement_date, kind, quantity, value, unit_cost,
    quantity_after, value_after, journal_entry_id, event_id, reverses_movement_id, created_by)
  values (b.organization_id, b.legal_entity_id, _station, _product, _date, _kind, _qty, _value, case when _qty <> 0 then round(_value / _qty, 6) end,
    _q, _v, _journal, _event, _reverses, auth.uid());
  perform set_config('app.cost_write', '', true);
end $$;

-- ============ 4. THE QUEUE OF OPERATIONAL RECORDS: POSTED AND REVERSED STATES ============
-- queue_no gives every record a stable place in the order of arrival; records are posted by business date, then by it.
alter table public.pending_posting_events
  add column queue_no bigint generated always as identity,
  add column journal_entry_id uuid references public.journal_entries (id) on delete restrict,
  add column posted_at timestamptz, add column posted_by uuid, add column posting_note text,
  add column posting_attempt int not null default 0, add column posting_input jsonb,
  add column reversal_journal_entry_id uuid references public.journal_entries (id) on delete restrict,
  add column reversed_at timestamptz, add column reversed_by uuid, add column reversal_reason text;
alter table public.pending_posting_events drop constraint pending_posting_events_status_check;
alter table public.pending_posting_events add constraint pending_posting_events_status_check
  check (status in ('awaiting_accounting', 'superseded', 'posted', 'reversed'));
create index pending_posting_events_journal_idx on public.pending_posting_events (journal_entry_id);
create index pending_posting_events_reversal_idx on public.pending_posting_events (reversal_journal_entry_id);
create index pending_posting_events_entity_idx on public.pending_posting_events (organization_id, legal_entity_id, status, business_date);

create or replace function public.pending_posting_guard() returns trigger language plpgsql set search_path = public as $$
declare _posting text[] := array['journal_entry_id', 'posted_at', 'posted_by', 'posting_note', 'posting_attempt', 'posting_input',
                                 'reversal_journal_entry_id', 'reversed_at', 'reversed_by', 'reversal_reason'];
        _super text[] := array['status', 'superseded_at', 'superseded_reason'];
begin
  if tg_op = 'DELETE' then raise exception 'pending_posting_events is append-only'; end if;
  if old.status = 'posted' and new.status = 'superseded' then
    raise exception 'This record has been posted to the ledger. Its posting must be reversed in accounting before it can be reopened or replaced';
  end if;
  if old.status in ('awaiting_accounting', 'reversed') and new.status = 'superseded' and (to_jsonb(new) - _super) = (to_jsonb(old) - _super) then
    return new;
  end if;
  if coalesce(current_setting('app.posting_write', true), '') = '1'
     and (to_jsonb(new) - _super - _posting) = (to_jsonb(old) - _super - _posting)
     and ((old.status in ('awaiting_accounting', 'reversed') and new.status = 'posted') or (old.status = 'posted' and new.status = 'reversed')) then
    return new;
  end if;
  raise exception 'A queued accounting event can only be marked as superseded';
end $$;

-- A report whose figures are in the ledger cannot leave the approved state: operations would otherwise replace
-- figures that accounting has already recognised.
create function public.shift_posted_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare _n bigint;
begin
  if old.status in ('approved', 'locked') and (new.status not in ('approved', 'locked') or new.report_version <> old.report_version) then
    select je.entry_number into _n from public.pending_posting_events e left join public.journal_entries je on je.id = e.journal_entry_id
     where e.source_type = 'shift' and e.source_id = old.id and e.status = 'posted' order by je.entry_number nulls last limit 1;
    if found then
      raise exception 'The report % of % has been posted to the ledger%. Its posting must be reversed in accounting before it can be reopened or its approval withdrawn',
        old.name, old.business_date, coalesce(' (journal #' || _n || ')', '');
    end if;
    -- a posting that was reversed belongs to the old version of the report and must not be posted again
    update public.pending_posting_events set status = 'superseded', superseded_at = now(),
           superseded_reason = 'The report was reopened after its posting was reversed'
     where source_type = 'shift' and source_id = old.id and status = 'reversed';
  end if;
  return new;
end $$;
create trigger shifts_posted_guard before update on public.shifts for each row execute function public.shift_posted_guard();

-- ============ 5. WHY A RECORD CANNOT BE POSTED YET ============
create function public.posting_block(e public.pending_posting_events, st public.accounting_settings) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare x public.pending_posting_events;
begin
  if e.status not in ('awaiting_accounting', 'reversed') then return null; end if;
  if st.legal_entity_id is null or st.mappings_confirmed_at is null then
    return jsonb_build_object('code', 'mapping', 'message', 'The account mapping of this legal entity has not been confirmed yet');
  end if;
  if st.operational_posting_from is null then
    return jsonb_build_object('code', 'start_date', 'message', 'Set the date from which operational records are posted to the ledger');
  end if;
  if e.business_date < st.operational_posting_from then
    return jsonb_build_object('code', 'before_start', 'message', 'Dated before the posting start date (' || st.operational_posting_from || '); it belongs to the earlier ledger and is not posted');
  end if;
  if e.event_type in ('fuel_sales', 'cash_custody') and coalesce((e.payload->'declarations'->>'undecided')::int, 0) > 0 then
    return jsonb_build_object('code', 'undecided', 'message', 'This report contains discounts, expenses or refunds that nobody has approved or rejected. Reopen it, decide them and approve it again');
  end if;
  if e.event_type in ('fuel_sales', 'cash_custody') and st.sales_tax_policy = 'not_set' then
    return jsonb_build_object('code', 'tax', 'message', 'Choose how tax on sales is treated before posting sales');
  end if;
  select * into x from public.pending_posting_events p
   where p.station_id = e.station_id and p.status in ('awaiting_accounting', 'reversed') and p.business_date >= st.operational_posting_from
     and (p.business_date, p.queue_no) < (e.business_date, e.queue_no)
   order by p.business_date, p.queue_no limit 1;
  if found then
    return jsonb_build_object('code', 'earlier', 'message', 'Post the earlier record of ' || x.business_date || ' first (' || replace(x.event_type, '_', ' ') || ')', 'earlier_id', x.id);
  end if;
  return null;
end $$;

-- ============ 6. POSTING ============
create function public.post_operational_event(_event uuid, _input jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  e public.pending_posting_events; st public.accounting_settings; blk jsonb;
  ent uuid; stn uuid; t jsonb; rec record; p record;
  _lines jsonb := '[]'::jsonb; _cost jsonb := '[]'::jsonb; _je uuid; _num bigint; _desc text; _note text;
  _rate numeric := 0; _amt numeric; _tax numeric; _tax_total numeric := 0; _v numeric; _vr numeric; _val numeric;
  _pid uuid; _litres numeric; _to uuid; _disp numeric; _recv numeric; _sname text; _bal public.inventory_cost_balances;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into e from public.pending_posting_events where id = _event;
  if not found or not public.has_permission(e.organization_id, 'ledger.post', e.legal_entity_id, e.station_id) then
    raise exception 'You are not allowed to post to the ledger of this legal entity';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(e.legal_entity_id::text, 0));
  select * into e from public.pending_posting_events where id = _event for update;
  if e.status = 'posted' then
    return jsonb_build_object('status', 'posted', 'journal_entry_id', e.journal_entry_id, 'already_posted', true);
  end if;
  if e.status = 'superseded' then raise exception 'This record was replaced by a newer version and cannot be posted'; end if;
  select * into st from public.accounting_settings where legal_entity_id = e.legal_entity_id;
  blk := public.posting_block(e, st);
  if blk is not null then raise exception '%', blk->>'message'; end if;

  ent := e.legal_entity_id; stn := e.station_id;
  select s.name into _sname from public.stations s where s.id = stn;
  if st.sales_tax_policy = 'inclusive' then _rate := st.sales_tax_rate_pct; end if;

  if e.event_type in ('stock_opening_balance', 'fuel_delivery') then
    _pid := coalesce((e.payload->>'product_id')::uuid, (select tk.product_id from public.tanks tk where tk.id = (e.payload->>'tank_id')::uuid));
    _litres := coalesce((e.payload->>'measured_litres')::numeric, (e.payload->>'litres')::numeric);
    if coalesce(_litres, 0) <= 0 then raise exception 'This record has no measured quantity to value'; end if;
    if coalesce(_input->>'total_value', '') !~ '^\d{1,16}(\.\d{1,2})?$' or (_input->>'total_value')::numeric <= 0 then
      raise exception 'Enter the total value of this stock, greater than zero, with at most two decimals';
    end if;
    _val := (_input->>'total_value')::numeric;
    if e.event_type = 'stock_opening_balance' then
      _desc := 'Opening stock value — ' || _sname;
      _lines := _lines || public.posting_line(ent, 'inventory', _pid, _val, 0, stn, _litres, 'Opening stock ' || _litres || ' L')
                       || public.posting_line(ent, 'opening_balance_equity', null, 0, _val, stn, null, 'Opening stock value entered at posting');
      _cost := _cost || jsonb_build_object('s', stn, 'p', _pid, 'k', 'opening', 'q', _litres, 'v', _val);
    else
      _desc := 'Fuel delivery ' || coalesce(e.payload->>'delivery_note_number', '') || ' — ' || _sname;
      _lines := _lines || public.posting_line(ent, 'inventory', _pid, _val, 0, stn, _litres, 'Received ' || _litres || ' L from ' || coalesce(e.payload->>'supplier_name', 'supplier'))
                       || public.posting_line(ent, 'goods_received_not_invoiced', null, 0, _val, stn, null,
                            'Delivery note ' || coalesce(e.payload->>'delivery_note_number', '-') || coalesce(', supplier document ' || nullif(btrim(_input->>'supplier_document'), ''), ''));
      _cost := _cost || jsonb_build_object('s', stn, 'p', _pid, 'k', 'purchase', 'q', _litres, 'v', _val);
    end if;

  elsif e.event_type = 'stock_adjustment' then
    _pid := (select tk.product_id from public.tanks tk where tk.id = (e.payload->>'tank_id')::uuid);
    _litres := (e.payload->>'litres')::numeric;
    _desc := 'Stock adjustment (' || replace(e.payload->>'adjustment_type', '_', ' ') || ') — ' || _sname;
    if _litres < 0 then
      _v := public.cost_quote(stn, _pid, -_litres);
      _lines := _lines || public.posting_line(ent, 'stock_loss', null, _v, 0, stn, null, coalesce(e.payload->>'reason', 'Approved stock adjustment'))
                       || public.posting_line(ent, 'inventory', _pid, 0, _v, stn, -_litres, 'Approved adjustment ' || _litres || ' L at average cost');
      _cost := _cost || jsonb_build_object('s', stn, 'p', _pid, 'k', 'loss', 'q', _litres, 'v', -_v);
    else
      select * into _bal from public.inventory_cost_balances where station_id = stn and product_id = _pid for update;
      if not found or _bal.quantity = 0 then
        raise exception 'There is no stock value on record for this product at %, so the adjustment cannot be valued at average cost. Post the opening stock value or a delivery first', _sname;
      end if;
      _v := round(_litres * _bal.value / _bal.quantity, 2);
      _lines := _lines || public.posting_line(ent, 'inventory', _pid, _v, 0, stn, _litres, 'Approved adjustment +' || _litres || ' L at average cost')
                       || public.posting_line(ent, 'stock_gain', null, 0, _v, stn, null, coalesce(e.payload->>'reason', 'Approved stock adjustment'));
      _cost := _cost || jsonb_build_object('s', stn, 'p', _pid, 'k', 'gain', 'q', _litres, 'v', _v);
    end if;

  elsif e.event_type = 'stock_transfer' then
    _pid := (e.payload->>'product_id')::uuid; _to := (e.payload->>'to_station_id')::uuid;
    _disp := (e.payload->>'dispatched_litres')::numeric; _recv := (e.payload->>'received_litres')::numeric;
    _desc := 'Stock transfer ' || _sname || ' to ' || (select s.name from public.stations s where s.id = _to);
    _v := public.cost_quote(stn, _pid, _disp);
    _vr := case when _recv = _disp then _v else round(_v * _recv / _disp, 2) end;
    _lines := _lines || public.posting_line(ent, 'inventory', _pid, _vr, 0, _to, _recv, 'Received ' || _recv || ' L by transfer')
                     || public.posting_line(ent, 'differences_under_review', null, _v - _vr, 0, _to, null, 'Transfer received short by ' || (_disp - _recv) || ' L; under review')
                     || public.posting_line(ent, 'inventory', _pid, 0, _v, stn, _disp, 'Dispatched ' || _disp || ' L by transfer at average cost');
    _cost := _cost || jsonb_build_object('s', stn, 'p', _pid, 'k', 'transfer_out', 'q', -_disp, 'v', -_v);
    if _recv > 0 then _cost := _cost || jsonb_build_object('s', _to, 'p', _pid, 'k', 'transfer_in', 'q', _recv, 'v', _vr); end if;

  elsif e.event_type = 'non_sale_dispensing' then
    _desc := 'Fuel dispensed without a sale — ' || _sname || ' ' || e.business_date;
    for p in select (n->>'product_id')::uuid as pid, sum((kv.value #>> '{}')::numeric) as litres
               from jsonb_array_elements(e.payload->'nozzles') n, jsonb_each(n->'non_sale') kv
              where kv.key <> 'test_returned' group by 1 having sum((kv.value #>> '{}')::numeric) > 0 loop
      _v := public.cost_quote(stn, p.pid, p.litres);
      _lines := _lines || public.posting_line(ent, 'internal_fuel_use', null, _v, 0, stn, null, 'Internal use and tests not returned, ' || p.litres || ' L at average cost')
                       || public.posting_line(ent, 'inventory', p.pid, 0, _v, stn, p.litres, 'Dispensed without a sale');
      _cost := _cost || jsonb_build_object('s', stn, 'p', p.pid, 'k', 'internal_use', 'q', -p.litres, 'v', -_v);
    end loop;
    _note := 'Fuel tested and returned to the tank has no effect on the ledger';

  elsif e.event_type = 'fuel_sales' then
    t := e.payload->'tenders';
    _desc := 'Fuel sales — ' || _sname || ' ' || e.business_date;
    for rec in select * from (values ('sale_cash', 'station_cash', 'Cash sales'), ('sale_mobile_money', 'mobile_money_clearing', 'Mobile money sales, awaiting settlement'),
        ('sale_card', 'card_clearing', 'Card sales, awaiting settlement'), ('sale_bank_transfer', 'bank_transfer_clearing', 'Bank transfer sales, awaiting confirmation'),
        ('sale_credit', 'receivable', 'Credit sales'), ('sale_other', 'electronic_clearing', 'Sales by other payment methods')) v(k, role, memo) loop
      _lines := _lines || public.posting_line(ent, rec.role, null, coalesce((t->>rec.k)::numeric, 0), 0, stn, null, rec.memo);
    end loop;
    _amt := coalesce((t->>'discounts')::numeric, 0);
    _tax := round(_amt * _rate / (100 + _rate), 2);
    _tax_total := -_tax;
    _lines := _lines || public.posting_line(ent, 'sales_discounts', null, _amt - _tax, 0, stn, null, 'Approved discounts');
    for p in select (x->>'product_id')::uuid as pid, (x->>'saleable_litres')::numeric as litres, (x->>'expected_sales')::numeric as val
               from jsonb_array_elements(e.payload->'products') x loop
      _tax := round(p.val * _rate / (100 + _rate), 2);
      _tax_total := _tax_total + _tax;
      _lines := _lines || public.posting_line(ent, 'revenue', p.pid, 0, p.val - _tax, stn, p.litres, 'Sales by meter at the prices in effect');
      if p.litres > 0 then
        _v := public.cost_quote(stn, p.pid, p.litres);
        _lines := _lines || public.posting_line(ent, 'cost_of_sales', p.pid, _v, 0, stn, null, p.litres || ' L at average cost')
                         || public.posting_line(ent, 'inventory', p.pid, 0, _v, stn, p.litres, 'Sold');
        _cost := _cost || jsonb_build_object('s', stn, 'p', p.pid, 'k', 'sale', 'q', -p.litres, 'v', -_v);
      end if;
    end loop;
    _lines := _lines || public.posting_line(ent, 'sales_tax_payable', null, greatest(-_tax_total, 0), greatest(_tax_total, 0), stn, null, 'Tax included in sales at ' || _rate || '%');
    _amt := coalesce((t->>'sales_gap')::numeric, 0);
    _lines := _lines || public.posting_line(ent, 'differences_under_review', null, greatest(-_amt, 0), greatest(_amt, 0), stn, null,
                          'Declared payments differ from sales by meter; under review, not written off');

  elsif e.event_type = 'cash_custody' then
    t := e.payload->'money';
    _desc := 'Cash custody — ' || _sname || ' ' || e.business_date;
    _amt := coalesce((t->>'debtor_collection_cash')::numeric, 0);
    _lines := _lines || public.posting_line(ent, 'station_cash', null, _amt, 0, stn, null, 'Debt collected in cash') || public.posting_line(ent, 'receivable', null, 0, _amt, stn, null, 'Debt collected in cash');
    _amt := coalesce((t->>'debtor_collection_electronic')::numeric, 0);
    _lines := _lines || public.posting_line(ent, 'electronic_clearing', null, _amt, 0, stn, null, 'Debt collected electronically, awaiting confirmation') || public.posting_line(ent, 'receivable', null, 0, _amt, stn, null, 'Debt collected electronically');
    _amt := coalesce((t->>'prepayment_cash')::numeric, 0);
    _lines := _lines || public.posting_line(ent, 'station_cash', null, _amt, 0, stn, null, 'Customer prepayment in cash') || public.posting_line(ent, 'customer_prepayments', null, 0, _amt, stn, null, 'Customer prepayment in cash');
    _amt := coalesce((t->>'prepayment_electronic')::numeric, 0);
    _lines := _lines || public.posting_line(ent, 'electronic_clearing', null, _amt, 0, stn, null, 'Customer prepayment paid electronically, awaiting confirmation') || public.posting_line(ent, 'customer_prepayments', null, 0, _amt, stn, null, 'Customer prepayment paid electronically');
    _amt := coalesce((t->>'cash_deposit')::numeric, 0);
    _lines := _lines || public.posting_line(ent, 'cash_in_transit', null, _amt, 0, stn, null, 'Cash taken to the bank as reported by the station; not confirmed by a bank statement') || public.posting_line(ent, 'station_cash', null, 0, _amt, stn, null, 'Cash taken to the bank');
    _amt := coalesce((t->>'cash_transfer_out')::numeric, 0);
    _lines := _lines || public.posting_line(ent, 'cash_in_transit', null, _amt, 0, stn, null, 'Cash handed over') || public.posting_line(ent, 'station_cash', null, 0, _amt, stn, null, 'Cash handed over');
    _amt := coalesce((t->>'cash_transfer_in')::numeric, 0);
    _lines := _lines || public.posting_line(ent, 'station_cash', null, _amt, 0, stn, null, 'Cash received') || public.posting_line(ent, 'cash_in_transit', null, 0, _amt, stn, null, 'Cash received');
    _amt := coalesce((t->>'cash_expense')::numeric, 0);
    _lines := _lines || public.posting_line(ent, 'station_expenses', null, _amt, 0, stn, null, 'Approved expenses paid from station cash') || public.posting_line(ent, 'station_cash', null, 0, _amt, stn, null, 'Expenses paid from station cash');
    _amt := coalesce((t->>'cash_refund')::numeric, 0);
    _tax := round(_amt * _rate / (100 + _rate), 2);
    _lines := _lines || public.posting_line(ent, 'sales_refunds', null, _amt - _tax, 0, stn, null, 'Approved refunds paid in cash')
                     || public.posting_line(ent, 'sales_tax_payable', null, _tax, 0, stn, null, 'Tax included in refunds at ' || _rate || '%')
                     || public.posting_line(ent, 'station_cash', null, 0, _amt, stn, null, 'Refunds paid in cash');
    _amt := coalesce((t->>'cash_variance')::numeric, 0);
    _lines := _lines || public.posting_line(ent, 'differences_under_review', null, greatest(-_amt, 0), greatest(_amt, 0), stn, null, 'Counted cash differs from expected cash; under review, not written off')
                     || public.posting_line(ent, 'station_cash', null, greatest(_amt, 0), greatest(-_amt, 0), stn, null, 'Counted cash differs from expected cash');
    _note := 'Sales by payment type are in the fuel sales posting of the same report';
  else
    raise exception 'There is no posting rule for this kind of record (%)', e.event_type;
  end if;

  if jsonb_array_length(_lines) > 0 then
    _je := public.post_journal(ent, e.business_date, _desc, 'operational_event', e.id::text || ':' || (e.posting_attempt + 1), _lines, auth.uid(), null, null);
    for rec in select * from jsonb_to_recordset(_cost) as c(s uuid, p uuid, k text, q numeric, v numeric) loop
      perform public.cost_apply(rec.s, rec.p, e.business_date, rec.k, rec.q, rec.v, _je, e.id);
    end loop;
    select entry_number into _num from public.journal_entries where id = _je;
  else
    _note := 'Nothing to record in the ledger. ' || coalesce(_note, '');
  end if;
  perform set_config('app.posting_write', '1', true);
  update public.pending_posting_events
     set status = 'posted', journal_entry_id = _je, posted_at = now(), posted_by = auth.uid(), posting_note = nullif(btrim(_note), ''),
         posting_attempt = posting_attempt + 1, posting_input = nullif(_input, '{}'::jsonb),
         reversal_journal_entry_id = null, reversed_at = null, reversed_by = null, reversal_reason = null
   where id = e.id;
  perform set_config('app.posting_write', '', true);
  return jsonb_build_object('status', 'posted', 'journal_entry_id', _je, 'entry_number', _num, 'already_posted', false, 'note', nullif(btrim(_note), ''));
end $$;

create function public.reverse_operational_posting(_event uuid, _reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e public.pending_posting_events; je public.journal_entries; _lines jsonb; _rev uuid; _date date; m public.inventory_cost_movements; b public.inventory_cost_balances; _num bigint;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into e from public.pending_posting_events where id = _event;
  if not found or not public.has_permission(e.organization_id, 'ledger.reverse', e.legal_entity_id, e.station_id) then
    raise exception 'You are not allowed to reverse postings of this legal entity';
  end if;
  if coalesce(btrim(_reason), '') = '' then raise exception 'A reason is required to reverse a posting'; end if;
  perform pg_advisory_xact_lock(hashtextextended(e.legal_entity_id::text, 0));
  select * into e from public.pending_posting_events where id = _event for update;
  if e.status <> 'posted' then raise exception 'Only a posted record can be reversed'; end if;
  if exists (select 1 from public.pending_posting_events p where p.station_id = e.station_id and p.status = 'posted' and p.journal_entry_id is not null
               and (p.business_date, p.queue_no) > (e.business_date, e.queue_no)) then
    raise exception 'Later records of this station are posted. Reverse them first, latest first, so that stock value stays in date order';
  end if;
  if e.journal_entry_id is not null then
    select * into je from public.journal_entries where id = e.journal_entry_id;
    select case when ap.status = 'open' then je.entry_date else (now() at time zone o.timezone)::date end into _date
      from public.accounting_periods ap join public.organizations o on o.id = ap.organization_id where ap.id = je.period_id;
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('account_id', l.account_id, 'station_id', l.station_id, 'product_id', l.product_id,
             'debit', l.credit, 'credit', l.debit, 'quantity', l.quantity, 'memo', l.memo)) order by l.line_no)
      into _lines from public.journal_lines l where l.journal_entry_id = je.id;
    for m in select * from public.inventory_cost_movements where journal_entry_id = je.id and quantity > 0 loop
      select * into b from public.inventory_cost_balances where station_id = m.station_id and product_id = m.product_id for update;
      if b.quantity < m.quantity or b.value < m.value then
        raise exception 'This posting brought stock into the ledger that later postings have used. Reverse those first';
      end if;
    end loop;
    _rev := public.post_journal(e.legal_entity_id, _date, 'Reversal of journal #' || je.entry_number || ': ' || je.description, 'reversal', je.id::text, _lines, auth.uid(), _reason, je.id);
    for m in select * from public.inventory_cost_movements where journal_entry_id = je.id order by seq desc loop
      perform public.cost_apply(m.station_id, m.product_id, _date, 'reversal', -m.quantity, -m.value, _rev, e.id, m.id);
    end loop;
    select entry_number into _num from public.journal_entries where id = _rev;
  end if;
  perform set_config('app.posting_write', '1', true);
  update public.pending_posting_events set status = 'reversed', reversal_journal_entry_id = _rev, reversed_at = now(), reversed_by = auth.uid(), reversal_reason = btrim(_reason) where id = e.id;
  perform set_config('app.posting_write', '', true);
  return jsonb_build_object('status', 'reversed', 'journal_entry_id', _rev, 'entry_number', _num);
end $$;

-- A journal posted from an operational record is reversed through that record, so that its stock value is corrected too.
create or replace function public.reverse_journal(_entry uuid, _reason text, _date date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare _je public.journal_entries; _lines jsonb;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into _je from public.journal_entries where id = _entry;
  if not found or not public.has_permission(_je.organization_id, 'ledger.reverse', _je.legal_entity_id) then raise exception 'You are not allowed to reverse this journal'; end if;
  if coalesce(btrim(_reason), '') = '' then raise exception 'A reason is required to reverse a journal'; end if;
  if _je.reverses_entry_id is not null then raise exception 'A reversal cannot itself be reversed'; end if;
  if _je.reversed_by_entry_id is not null then raise exception 'This journal has already been reversed'; end if;
  if _je.source_type = 'operational_event' then
    raise exception 'This journal was posted from an operational record. Reverse it from Operational Postings so that its stock value is corrected too';
  end if;
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'account_id', l.account_id, 'station_id', l.station_id, 'product_id', l.product_id,
           'debit', l.credit, 'credit', l.debit, 'quantity', l.quantity, 'memo', l.memo)) order by l.line_no)
    into _lines from public.journal_lines l where l.journal_entry_id = _entry;
  return public.post_journal(_je.legal_entity_id, coalesce(_date, (now() at time zone 'Africa/Dar_es_Salaam')::date),
           'Reversal of journal #' || _je.entry_number || ': ' || _je.description, 'reversal', _entry::text, _lines, auth.uid(), _reason, _entry);
end $$;

-- ============ 7. SETTINGS FUNCTIONS ============
create function public.accounting_entity(_entity uuid, _perm text) returns public.legal_entities
language plpgsql stable security definer set search_path = public as $$
declare e public.legal_entities;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into e from public.legal_entities where id = _entity;
  if not found or not public.has_permission(e.organization_id, _perm, e.id) then raise exception 'You do not have access to this legal entity'; end if;
  return e;
end $$;

create function public.save_accounting_settings(_entity uuid, _tax_policy text, _tax_rate numeric, _posting_from date) returns void
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; st public.accounting_settings;
begin
  e := public.accounting_entity(_entity, 'ledger.configure');
  perform public.accounting_settings_ensure(_entity);
  select * into st from public.accounting_settings where legal_entity_id = _entity for update;
  if _tax_policy not in ('not_set', 'none', 'inclusive') then raise exception 'Choose how tax on sales is treated'; end if;
  if _tax_policy = 'inclusive' and (coalesce(_tax_rate, 0) <= 0 or _tax_rate >= 100) then raise exception 'Enter the tax rate included in prices, between 0 and 100 percent'; end if;
  if _posting_from is distinct from st.operational_posting_from
     and exists (select 1 from public.pending_posting_events p where p.legal_entity_id = _entity and p.posting_attempt > 0) then
    raise exception 'The posting start date cannot be changed after operational records have been posted';
  end if;
  update public.accounting_settings
     set sales_tax_policy = _tax_policy, sales_tax_rate_pct = case when _tax_policy = 'inclusive' then round(_tax_rate, 4) end,
         operational_posting_from = _posting_from, updated_at = now(), updated_by = auth.uid()
   where legal_entity_id = _entity;
end $$;

create function public.set_account_mapping(_entity uuid, _role text, _product uuid, _account uuid) returns void
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; _per boolean;
begin
  e := public.accounting_entity(_entity, 'ledger.configure');
  perform public.accounting_settings_ensure(_entity);
  select r.per_product into _per from public.posting_roles() r where r.role = _role;
  if _per is null then raise exception 'Unknown posting role'; end if;
  if _per and not exists (select 1 from public.fuel_products p where p.id = _product and p.organization_id = e.organization_id) then raise exception 'Choose a product of this organization'; end if;
  if not _per and _product is not null then raise exception 'This role is not set per product'; end if;
  if not exists (select 1 from public.chart_of_accounts a where a.id = _account and a.legal_entity_id = _entity and a.is_active and a.is_postable) then
    raise exception 'Choose an active account of this legal entity';
  end if;
  insert into public.account_mappings (organization_id, legal_entity_id, role, product_id, account_id, updated_by)
  values (e.organization_id, _entity, _role, _product, _account, auth.uid())
  on conflict (legal_entity_id, role, coalesce(product_id, '00000000-0000-0000-0000-000000000000'::uuid))
  do update set account_id = excluded.account_id, updated_at = now(), updated_by = auth.uid();
  update public.accounting_settings set mappings_confirmed_at = null, mappings_confirmed_by = null, updated_at = now(), updated_by = auth.uid() where legal_entity_id = _entity;
end $$;

create function public.confirm_account_mappings(_entity uuid) returns void
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; _missing int;
begin
  e := public.accounting_entity(_entity, 'ledger.configure');
  perform public.accounting_settings_ensure(_entity);
  select count(*) into _missing
    from (select r.role, null::uuid as pid from public.posting_roles() r where not r.per_product
          union all select r.role, p.id from public.posting_roles() r, public.fuel_products p where r.per_product and p.organization_id = e.organization_id and p.is_active) q
   where not exists (select 1 from public.account_mappings m join public.chart_of_accounts a on a.id = m.account_id and a.is_active and a.is_postable
                      where m.legal_entity_id = _entity and m.role = q.role and m.product_id is not distinct from q.pid);
  if _missing > 0 then raise exception '% posting accounts are not mapped yet. Map every account before confirming', _missing; end if;
  update public.accounting_settings set mappings_confirmed_at = now(), mappings_confirmed_by = auth.uid(), updated_at = now(), updated_by = auth.uid() where legal_entity_id = _entity;
end $$;

create function public.accounting_setup(_org uuid, _entity uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; st public.accounting_settings;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, null);
  if _entity is null or not (_entity = any(sc.entity_ids)) then raise exception 'Select a legal entity you can view the ledger of'; end if;
  select * into st from public.accounting_settings where legal_entity_id = _entity;
  return jsonb_build_object(
    'legal_entity_id', _entity,
    'currency', (select e.currency_code from public.legal_entities e where e.id = _entity),
    'can_configure', public.has_permission(_org, 'ledger.configure', _entity),
    'settings', jsonb_build_object('costing_method', st.costing_method, 'sales_tax_policy', st.sales_tax_policy, 'sales_tax_rate_pct', st.sales_tax_rate_pct::text,
       'operational_posting_from', st.operational_posting_from, 'mappings_confirmed_at', st.mappings_confirmed_at,
       'mappings_confirmed_by', (select pr.full_name from public.profiles pr where pr.id = st.mappings_confirmed_by),
       'posted_count', (select count(*) from public.pending_posting_events p where p.legal_entity_id = _entity and p.posting_attempt > 0)),
    'mappings', (select coalesce(jsonb_agg(jsonb_build_object('role', q.role, 'label', q.label, 'product_id', q.pid, 'product_name', q.pname,
                    'account_id', a.id, 'account_code', a.code, 'account_name', a.name, 'usable', coalesce(a.is_active and a.is_postable, false)) order by q.sort, q.pname), '[]'::jsonb)
                 from (select r.role, r.label, r.sort, null::uuid as pid, null::text as pname from public.posting_roles() r where not r.per_product
                       union all select r.role, r.label, r.sort, p.id, p.name from public.posting_roles() r, public.fuel_products p where r.per_product and p.organization_id = _org and p.is_active) q
                 left join public.account_mappings m on m.legal_entity_id = _entity and m.role = q.role and m.product_id is not distinct from q.pid
                 left join public.chart_of_accounts a on a.id = m.account_id),
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name, 'account_type', a.account_type) order by a.code), '[]'::jsonb)
                 from public.chart_of_accounts a where a.legal_entity_id = _entity and a.is_active and a.is_postable));
end $$;

-- ============ 8. THE POSTING QUEUE AS A READ ============
create function public.posting_queue(_org uuid, _entity uuid default null, _station uuid default null, _status text default null, _limit int default 50, _offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, _station);
  return (
    with ev as (
      select e.* from public.pending_posting_events e
       where e.organization_id = _org and (sc.org_wide or e.legal_entity_id = any(sc.entity_ids) or e.station_id = any(sc.station_ids))),
    page as (
      select v.id from ev v where (_status is null or v.status = _status)
       order by (v.status in ('awaiting_accounting', 'reversed')) desc, v.business_date, v.queue_no
       limit least(greatest(coalesce(_limit, 50), 1), 200) offset greatest(coalesce(_offset, 0), 0))
    select jsonb_build_object(
      'counts', (select jsonb_build_object('awaiting_accounting', count(*) filter (where status = 'awaiting_accounting'), 'posted', count(*) filter (where status = 'posted'),
                   'reversed', count(*) filter (where status = 'reversed'), 'superseded', count(*) filter (where status = 'superseded')) from ev),
      'rows', coalesce((select jsonb_agg(jsonb_build_object(
          'id', e.id, 'event_type', e.event_type, 'business_date', e.business_date, 'status', e.status, 'source_type', e.source_type, 'source_id', e.source_id,
          'station_id', e.station_id, 'station_name', s.name, 'legal_entity_name', le.name, 'currency', le.currency_code,
          'block', public.posting_block(e, st),
          'needs_value', e.event_type in ('stock_opening_balance', 'fuel_delivery'),
          'can_post', public.has_permission(_org, 'ledger.post', e.legal_entity_id, e.station_id),
          'can_reverse', public.has_permission(_org, 'ledger.reverse', e.legal_entity_id, e.station_id),
          'litres', case e.event_type
              when 'fuel_sales' then e.payload->'totals'->>'saleable_litres'
              when 'fuel_delivery' then e.payload->>'measured_litres'
              when 'stock_transfer' then e.payload->>'dispatched_litres'
              when 'non_sale_dispensing' then (select sum((n->>'non_sale_litres')::numeric)::numeric(20,3)::text from jsonb_array_elements(e.payload->'nozzles') n)
              when 'cash_custody' then null else e.payload->>'litres' end,
          'amount', case e.event_type when 'fuel_sales' then e.payload->'totals'->>'expected_sales' when 'cash_custody' then e.payload->'money'->>'counted_cash' end,
          'detail', case e.event_type
              when 'fuel_sales' then 'Declared ' || (e.payload->'totals'->>'declared_sales') || ', difference ' || (e.payload->'totals'->>'sales_gap')
              when 'cash_custody' then 'Counted cash; difference ' || (e.payload->'money'->>'cash_variance')
              when 'fuel_delivery' then 'Delivery note ' || coalesce(e.payload->>'delivery_note_number', '-') || ', ' || coalesce(e.payload->>'supplier_name', '')
              when 'stock_transfer' then 'Received ' || (e.payload->>'received_litres') || ' L at ' || coalesce((select x.name from public.stations x where x.id = (e.payload->>'to_station_id')::uuid), 'another station')
              when 'non_sale_dispensing' then 'Tests and internal use'
              else coalesce(e.payload->>'reason', '') end,
          'journal_entry_id', e.journal_entry_id, 'entry_number', je.entry_number, 'posted_at', e.posted_at, 'posted_by', pp.full_name, 'posting_note', e.posting_note,
          'reversal_entry_number', rj.entry_number, 'reversed_at', e.reversed_at, 'reversal_reason', e.reversal_reason, 'superseded_reason', e.superseded_reason)
          order by (e.status in ('awaiting_accounting', 'reversed')) desc, e.business_date, e.queue_no)
        from page pg
        join public.pending_posting_events e on e.id = pg.id
        join public.stations s on s.id = e.station_id
        join public.legal_entities le on le.id = e.legal_entity_id
        left join public.accounting_settings st on st.legal_entity_id = e.legal_entity_id
        left join public.journal_entries je on je.id = e.journal_entry_id
        left join public.journal_entries rj on rj.id = e.reversal_journal_entry_id
        left join public.profiles pp on pp.id = e.posted_by), '[]'::jsonb)));
end $$;

-- ============ 9. GRANTS, RLS, AUDIT ============
revoke all on public.accounting_settings, public.account_mappings, public.inventory_cost_balances, public.inventory_cost_movements from public, anon, authenticated;
grant select on public.accounting_settings, public.account_mappings, public.inventory_cost_balances, public.inventory_cost_movements to authenticated;
grant all on public.accounting_settings, public.account_mappings, public.inventory_cost_balances, public.inventory_cost_movements to service_role;
alter table public.accounting_settings enable row level security;
alter table public.account_mappings enable row level security;
alter table public.inventory_cost_balances enable row level security;
alter table public.inventory_cost_movements enable row level security;
create policy accounting_settings_select on public.accounting_settings for select to authenticated
  using (organization_id in (select public.perm_org_ids('ledger.view')) or legal_entity_id in (select public.perm_entity_ids('ledger.view')));
create policy account_mappings_select on public.account_mappings for select to authenticated
  using (organization_id in (select public.perm_org_ids('ledger.view')) or legal_entity_id in (select public.perm_entity_ids('ledger.view')));
create policy inventory_cost_balances_select on public.inventory_cost_balances for select to authenticated
  using (organization_id in (select public.perm_org_ids('finance.view')) or legal_entity_id in (select public.perm_entity_ids('finance.view')) or station_id in (select public.perm_station_ids('finance.view')));
create policy inventory_cost_movements_select on public.inventory_cost_movements for select to authenticated
  using (organization_id in (select public.perm_org_ids('finance.view')) or legal_entity_id in (select public.perm_entity_ids('finance.view')) or station_id in (select public.perm_station_ids('finance.view')));
create trigger audit_accounting_settings after insert or update or delete on public.accounting_settings for each row execute function public.audit_row();
create trigger audit_account_mappings after insert or update or delete on public.account_mappings for each row execute function public.audit_row();

revoke execute on function public.seed_chart_phase3(uuid), public.posting_roles(), public.accounting_settings_ensure(uuid), public.fuel_product_after_insert(),
  public.posting_account(uuid, text, uuid), public.posting_line(uuid, text, uuid, numeric, numeric, uuid, numeric, text), public.cost_guard(),
  public.cost_quote(uuid, uuid, numeric), public.cost_apply(uuid, uuid, date, text, numeric, numeric, uuid, uuid, uuid), public.shift_posted_guard(),
  public.posting_block(public.pending_posting_events, public.accounting_settings), public.accounting_entity(uuid, text) from public, anon, authenticated;
revoke execute on function public.post_operational_event(uuid, jsonb), public.reverse_operational_posting(uuid, text), public.save_accounting_settings(uuid, text, numeric, date),
  public.set_account_mapping(uuid, text, uuid, uuid), public.confirm_account_mappings(uuid), public.accounting_setup(uuid, uuid),
  public.posting_queue(uuid, uuid, uuid, text, int, int) from public, anon;
grant execute on function public.post_operational_event(uuid, jsonb), public.reverse_operational_posting(uuid, text), public.save_accounting_settings(uuid, text, numeric, date),
  public.set_account_mapping(uuid, text, uuid, uuid), public.confirm_account_mappings(uuid), public.accounting_setup(uuid, uuid),
  public.posting_queue(uuid, uuid, uuid, text, int, int) to authenticated, service_role;
