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
-- Phase 3 (2 of 2): financial statements, journal and account views, chart of accounts maintenance, period list and
-- stock valuation. Every figure is calculated here in NUMERIC from posted journal lines and returned as exact decimal
-- text; every read resolves the caller's scope through finance_scope.

-- ============ 1. JOURNALS ============
create function public.journal_list(_org uuid, _from date default null, _to date default null, _entity uuid default null, _station uuid default null,
  _source text default null, _limit int default 50, _offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, _station);
  return (
    with j as (
      select je.id, je.entry_number, je.entry_date, je.description, je.source_type, je.total_amount, je.currency_code, je.posted_at, je.posted_by,
             je.reverses_entry_id, je.reversed_by_entry_id, je.legal_entity_id
        from public.journal_entries je
       where je.organization_id = _org
         and (sc.org_wide or je.legal_entity_id = any(sc.entity_ids)
              or exists (select 1 from public.journal_lines l where l.journal_entry_id = je.id and l.station_id = any(sc.station_ids)))
         and (_from is null or je.entry_date >= _from) and (_to is null or je.entry_date <= _to)
         and (_source is null or je.source_type = _source))
    select jsonb_build_object('count', (select count(*) from j),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'entry_number', q.entry_number, 'entry_date', q.entry_date, 'description', q.description,
                 'source_type', q.source_type, 'total_amount', public.dec2(q.total_amount), 'currency', q.currency_code, 'posted_at', q.posted_at,
                 'posted_by', pr.full_name, 'legal_entity_name', le.name, 'is_reversal', q.reverses_entry_id is not null, 'is_reversed', q.reversed_by_entry_id is not null)
                 order by q.entry_date desc, q.entry_number desc)
               from (select * from j order by entry_date desc, entry_number desc
                      limit least(greatest(coalesce(_limit, 50), 1), 200) offset greatest(coalesce(_offset, 0), 0)) q
               join public.legal_entities le on le.id = q.legal_entity_id
               left join public.profiles pr on pr.id = q.posted_by), '[]'::jsonb)));
end $$;

create function public.journal_detail(_org uuid, _journal uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; je public.journal_entries; _full boolean;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', null, null);
  select * into je from public.journal_entries where id = _journal and organization_id = _org;
  _full := found and (sc.org_wide or je.legal_entity_id = any(sc.entity_ids));
  if not found or not (_full or exists (select 1 from public.journal_lines l where l.journal_entry_id = je.id and l.station_id = any(sc.station_ids))) then
    raise exception 'Journal not found';
  end if;
  return jsonb_build_object(
    'id', je.id, 'entry_number', je.entry_number, 'entry_date', je.entry_date, 'description', je.description, 'source_type', je.source_type, 'source_id', je.source_id,
    'reason', je.reason, 'total_amount', public.dec2(je.total_amount), 'currency', je.currency_code, 'posted_at', je.posted_at,
    'posted_by', (select pr.full_name from public.profiles pr where pr.id = je.posted_by),
    'legal_entity_name', (select le.name from public.legal_entities le where le.id = je.legal_entity_id),
    'period', (select jsonb_build_object('name', ap.name, 'status', ap.status) from public.accounting_periods ap where ap.id = je.period_id),
    'reverses', (select jsonb_build_object('id', x.id, 'entry_number', x.entry_number) from public.journal_entries x where x.id = je.reverses_entry_id),
    'reversed_by', (select jsonb_build_object('id', x.id, 'entry_number', x.entry_number) from public.journal_entries x where x.id = je.reversed_by_entry_id),
    'event', (select jsonb_build_object('id', e.id, 'event_type', e.event_type, 'business_date', e.business_date, 'source_type', e.source_type, 'source_id', e.source_id,
                       'station_name', (select s.name from public.stations s where s.id = e.station_id), 'status', e.status)
                from public.pending_posting_events e where e.journal_entry_id = je.id or e.reversal_journal_entry_id = je.id limit 1),
    'complete', _full,
    'can_reverse', je.reverses_entry_id is null and je.reversed_by_entry_id is null and je.source_type <> 'operational_event'
                   and public.has_permission(_org, 'ledger.reverse', je.legal_entity_id),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('line_no', l.line_no, 'account_code', a.code, 'account_name', a.name, 'station_name', s.name, 'product_name', p.name,
                'quantity', round(l.quantity, 3)::text, 'debit', public.dec2(l.debit), 'credit', public.dec2(l.credit), 'memo', l.memo) order by l.line_no), '[]'::jsonb)
              from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id
              left join public.stations s on s.id = l.station_id left join public.fuel_products p on p.id = l.product_id
             where l.journal_entry_id = je.id and (_full or l.station_id = any(sc.station_ids))));
end $$;

-- ============ 2. ACCOUNT STATEMENT, TRIAL BALANCE, PROFIT AND LOSS, BALANCE SHEET ============
create function public.account_statement(_org uuid, _code text, _from date, _to date, _entity uuid default null, _station uuid default null,
  _limit int default 100, _offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text; _open numeric;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, _station);
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  select coalesce(sum(fl.debit - fl.credit), 0) into _open from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
   where fl.account_code = _code and fl.entry_date < _from;
  return (
    with l as (
      select je.entry_date, je.entry_number, je.id as journal_entry_id, je.description, jl.memo, s.name as station_name, jl.debit, jl.credit,
             _open + sum(jl.debit - jl.credit) over (order by je.entry_date, je.entry_number, jl.line_no, jl.id) as balance,
             row_number() over (order by je.entry_date, je.entry_number, jl.line_no, jl.id) as rn
        from public.journal_lines jl
        join public.journal_entries je on je.id = jl.journal_entry_id
        join public.chart_of_accounts a on a.id = jl.account_id and a.code = _code
        left join public.stations s on s.id = jl.station_id
       where jl.organization_id = _org and (sc.org_wide or jl.legal_entity_id = any(sc.entity_ids) or jl.station_id = any(sc.station_ids))
         and jl.entry_date between _from and _to)
    select jsonb_build_object('currency', _cur, 'code', _code, 'from', _from, 'to', _to,
      'name', (select string_agg(distinct a.name, ' / ') from public.chart_of_accounts a where a.organization_id = _org and a.code = _code and a.legal_entity_id = any(sc.all_entity_ids)),
      'opening', public.dec2(_open), 'debit', public.dec2(coalesce((select sum(debit) from l), 0)), 'credit', public.dec2(coalesce((select sum(credit) from l), 0)),
      'closing', public.dec2(_open + coalesce((select sum(debit - credit) from l), 0)), 'count', (select count(*) from l),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('entry_date', q.entry_date, 'entry_number', q.entry_number, 'journal_entry_id', q.journal_entry_id,
                 'description', q.description, 'memo', q.memo, 'station_name', q.station_name, 'debit', public.dec2(q.debit), 'credit', public.dec2(q.credit),
                 'balance', public.dec2(q.balance)) order by q.rn)
               from (select * from l order by rn limit least(greatest(coalesce(_limit, 100), 1), 500) offset greatest(coalesce(_offset, 0), 0)) q), '[]'::jsonb)));
end $$;

create function public.trial_balance(_org uuid, _from date, _to date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, _station);
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  return (
    with t as (
      select fl.account_code as code, min(fl.account_name) as name, min(fl.account_type) as account_type,
             coalesce(sum(fl.debit - fl.credit) filter (where fl.entry_date < _from), 0) as opening,
             coalesce(sum(fl.debit) filter (where fl.entry_date >= _from), 0) as debit,
             coalesce(sum(fl.credit) filter (where fl.entry_date >= _from), 0) as credit,
             coalesce(sum(fl.debit - fl.credit), 0) as closing
        from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
       where fl.entry_date <= _to group by fl.account_code)
    select jsonb_build_object('currency', _cur, 'from', _from, 'to', _to, 'whole_books', sc.includes_unallocated,
      'rows', coalesce((select jsonb_agg(jsonb_build_object('code', t.code, 'name', t.name, 'account_type', t.account_type, 'opening', public.dec2(t.opening),
                 'debit', public.dec2(t.debit), 'credit', public.dec2(t.credit), 'closing', public.dec2(t.closing)) order by t.code)
               from t where t.opening <> 0 or t.debit <> 0 or t.credit <> 0), '[]'::jsonb),
      'totals', (select jsonb_build_object('debit', public.dec2(coalesce(sum(t.debit), 0)), 'credit', public.dec2(coalesce(sum(t.credit), 0)),
                   'closing_debit', public.dec2(coalesce(sum(t.closing) filter (where t.closing > 0), 0)),
                   'closing_credit', public.dec2(coalesce(-sum(t.closing) filter (where t.closing < 0), 0)),
                   'difference', public.dec2(coalesce(sum(t.closing), 0)), 'balanced', coalesce(sum(t.closing), 0) = 0) from t)));
end $$;

create function public.profit_and_loss(_org uuid, _from date, _to date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; cmp record; _cur text;
begin
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  select * into sc from public.finance_scope(_org, 'finance.view', _entity, _station);
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  select * into cmp from public.comparison_period(_from, _to);
  return (
    with l as (
      select fl.pl_section as section, fl.account_code as code, min(fl.account_name) as name,
             coalesce(sum(case when fl.pl_section in ('revenue', 'other_income') then fl.credit - fl.debit else fl.debit - fl.credit end) filter (where fl.entry_date between _from and _to), 0) as amount,
             coalesce(sum(case when fl.pl_section in ('revenue', 'other_income') then fl.credit - fl.debit else fl.debit - fl.credit end) filter (where fl.entry_date between cmp.prev_from and cmp.prev_to), 0) as previous
        from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl
       where fl.pl_section is not null and fl.entry_date between least(_from, cmp.prev_from) and _to
       group by fl.pl_section, fl.account_code),
    s as (
      select v.section, v.label, v.ord, coalesce(sum(l.amount), 0) as amount, coalesce(sum(l.previous), 0) as previous,
             coalesce(jsonb_agg(jsonb_build_object('code', l.code, 'name', l.name, 'amount', public.dec2(l.amount), 'previous', public.dec2(l.previous)) order by l.code)
                      filter (where l.code is not null and (l.amount <> 0 or l.previous <> 0)), '[]'::jsonb) as accounts
        from (values ('revenue', 'Revenue', 1), ('cost_of_sales', 'Cost of sales', 2), ('operating_expense', 'Operating expenses', 3), ('other_income', 'Other income', 4),
                     ('other_expense', 'Other expenses', 5), ('financing_expense', 'Financing expenses', 6), ('income_tax', 'Income tax', 7)) v(section, label, ord)
        left join l on l.section = v.section group by v.section, v.label, v.ord),
    x as (
      select sum(amount) filter (where section = 'revenue') rev, sum(amount) filter (where section = 'cost_of_sales') cos, sum(amount) filter (where section = 'operating_expense') opex,
             sum(amount) filter (where section = 'other_income') oinc, sum(amount) filter (where section = 'other_expense') oexp, sum(amount) filter (where section = 'financing_expense') fin,
             sum(amount) filter (where section = 'income_tax') tax,
             sum(previous) filter (where section = 'revenue') prev, sum(previous) filter (where section = 'cost_of_sales') pcos, sum(previous) filter (where section = 'operating_expense') popex,
             sum(previous) filter (where section = 'other_income') poinc, sum(previous) filter (where section = 'other_expense') poexp, sum(previous) filter (where section = 'financing_expense') pfin,
             sum(previous) filter (where section = 'income_tax') ptax from s)
    select jsonb_build_object('currency', _cur, 'from', _from, 'to', _to, 'whole_books', sc.includes_unallocated,
      'comparison', jsonb_build_object('from', cmp.prev_from, 'to', cmp.prev_to, 'basis', cmp.basis),
      'sections', (select jsonb_agg(jsonb_build_object('section', s.section, 'label', s.label, 'amount', public.dec2(s.amount), 'previous', public.dec2(s.previous), 'accounts', s.accounts) order by s.ord) from s),
      'income_tax_recorded', x.tax <> 0,
      'totals', jsonb_build_object(
        'gross_profit', public.dec2(x.rev - x.cos), 'operating_profit', public.dec2(x.rev - x.cos - x.opex),
        'profit_before_tax', public.dec2(x.rev - x.cos - x.opex + x.oinc - x.oexp - x.fin), 'net_profit', public.dec2(x.rev - x.cos - x.opex + x.oinc - x.oexp - x.fin - x.tax),
        'gross_margin_pct', public.ratio_text(x.rev - x.cos, x.rev, 100, 2)),
      'previous', jsonb_build_object(
        'gross_profit', public.dec2(x.prev - x.pcos), 'operating_profit', public.dec2(x.prev - x.pcos - x.popex),
        'profit_before_tax', public.dec2(x.prev - x.pcos - x.popex + x.poinc - x.poexp - x.pfin), 'net_profit', public.dec2(x.prev - x.pcos - x.popex + x.poinc - x.poexp - x.pfin - x.ptax)))
    from x);
end $$;

create function public.balance_sheet(_org uuid, _as_of date, _entity uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text;
begin
  if _as_of is null then raise exception 'A date is required'; end if;
  select * into sc from public.finance_scope(_org, 'finance.view', _entity, null);
  if not sc.includes_unallocated then raise exception 'A balance sheet is prepared for a legal entity, not for a single station'; end if;
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  return (
    with l as (
      select fl.account_type, fl.account_code as code, min(fl.account_name) as name, min(fl.subtype) as subtype,
             sum(case when fl.account_type = 'asset' then fl.debit - fl.credit else fl.credit - fl.debit end) as amount
        from public.finance_lines(_org, sc.org_wide, sc.entity_ids, '{}'::uuid[]) fl
       where fl.entry_date <= _as_of group by fl.account_type, fl.account_code),
    x as (
      select coalesce(sum(amount) filter (where account_type = 'asset'), 0) a, coalesce(sum(amount) filter (where account_type = 'liability'), 0) li,
             coalesce(sum(amount) filter (where account_type = 'equity'), 0) eq,
             coalesce(sum(amount) filter (where account_type in ('revenue', 'cost_of_sales', 'expense')), 0) res from l)
    select jsonb_build_object('currency', _cur, 'as_of', _as_of,
      'groups', (select jsonb_agg(jsonb_build_object('account_type', v.t, 'label', v.label,
                    'total', public.dec2(coalesce((select sum(l.amount) from l where l.account_type = v.t), 0)),
                    'accounts', coalesce((select jsonb_agg(jsonb_build_object('code', l.code, 'name', l.name, 'subtype', l.subtype, 'amount', public.dec2(l.amount)) order by l.code)
                                            from l where l.account_type = v.t and l.amount <> 0), '[]'::jsonb)) order by v.ord)
                   from (values ('asset', 'Assets', 1), ('liability', 'Liabilities', 2), ('equity', 'Equity', 3)) v(t, label, ord)),
      'result_to_date', public.dec2(x.res),
      'totals', jsonb_build_object('assets', public.dec2(x.a), 'liabilities', public.dec2(x.li), 'equity', public.dec2(x.eq),
                  'equity_and_result', public.dec2(x.eq + x.res), 'liabilities_and_equity', public.dec2(x.li + x.eq + x.res),
                  'difference', public.dec2(x.a - x.li - x.eq - x.res), 'balanced', x.a - x.li - x.eq - x.res = 0))
    from x);
end $$;

-- ============ 3. STOCK VALUATION ============
create function public.inventory_valuation(_org uuid, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _cur text;
begin
  select * into sc from public.finance_scope(_org, 'finance.view', _entity, _station);
  _cur := public.scope_currency(_org, sc.all_entity_ids);
  return (
    with k as (
      select s.id as station_id, s.name as station_name, p.id as product_id, p.name as product_name, p.code as product_code,
             b.quantity, b.value, b.last_movement_date,
             (select sum(tb.quantity) from public.tank_book_balances tb join public.tanks t on t.id = tb.tank_id where t.station_id = s.id and t.product_id = p.id) as book
        from public.stations s
        join public.fuel_products p on p.organization_id = s.organization_id
        left join public.inventory_cost_balances b on b.station_id = s.id and b.product_id = p.id
       where s.organization_id = _org and (sc.org_wide or s.legal_entity_id = any(sc.entity_ids) or s.id = any(sc.station_ids))
         and (b.station_id is not null or exists (select 1 from public.tanks t where t.station_id = s.id and t.product_id = p.id)))
    select jsonb_build_object('currency', _cur, 'method', 'moving_weighted_average',
      'rows', coalesce((select jsonb_agg(jsonb_build_object('station_id', k.station_id, 'station_name', k.station_name, 'product_id', k.product_id, 'product_name', k.product_name,
                 'quantity', k.quantity::text, 'value', public.dec2(k.value), 'average_cost', case when k.quantity > 0 then round(k.value / k.quantity, 4)::text end,
                 'book_litres', k.book::numeric(20,3)::text, 'difference_litres', case when k.quantity is not null and k.book is not null then (k.quantity - k.book)::numeric(20,3)::text end,
                 'last_movement_date', k.last_movement_date,
                 'unposted', (select count(*) from public.pending_posting_events e where e.station_id = k.station_id and e.status in ('awaiting_accounting', 'reversed')))
                 order by k.station_name, k.product_code) from k), '[]'::jsonb),
      'total_value', public.dec2(coalesce((select sum(k.value) from k), 0)),
      'ledger_inventory', public.dec2(coalesce((select sum(fl.debit - fl.credit) from public.finance_lines(_org, sc.org_wide, sc.entity_ids, sc.station_ids) fl where fl.subtype = 'inventory'), 0))));
end $$;

create function public.inventory_cost_history(_org uuid, _station uuid, _product uuid, _limit int default 100) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record;
begin
  select * into sc from public.finance_scope(_org, 'finance.view', null, _station);
  return (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'movement_date', q.movement_date, 'kind', q.kind, 'quantity', q.quantity::text, 'value', public.dec2(q.value),
            'unit_cost', round(q.unit_cost, 4)::text, 'quantity_after', q.quantity_after::text, 'value_after', public.dec2(q.value_after),
            'average_after', case when q.quantity_after > 0 then round(q.value_after / q.quantity_after, 4)::text end,
            'entry_number', q.entry_number, 'journal_entry_id', q.journal_entry_id) order by q.seq desc), '[]'::jsonb)
          from (select m.*, je.entry_number from public.inventory_cost_movements m join public.journal_entries je on je.id = m.journal_entry_id
                 where m.organization_id = _org and m.station_id = _station and m.product_id = _product order by m.seq desc limit least(greatest(coalesce(_limit, 100), 1), 500)) q);
end $$;

-- ============ 4. PERIODS ============
create function public.period_list(_org uuid, _entity uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; st public.accounting_settings;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, null);
  if _entity is null or not (_entity = any(sc.entity_ids)) then raise exception 'Select a legal entity you can view the ledger of'; end if;
  select * into st from public.accounting_settings where legal_entity_id = _entity;
  return jsonb_build_object('can_configure', public.has_permission(_org, 'ledger.configure', _entity),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', ap.id, 'name', ap.name, 'start_date', ap.start_date, 'end_date', ap.end_date, 'status', ap.status, 'closed_at', ap.closed_at,
               'closed_by', (select pr.full_name from public.profiles pr where pr.id = ap.closed_by),
               'journal_count', (select count(*) from public.journal_entries je where je.period_id = ap.id),
               'unposted', (select count(*) from public.pending_posting_events e where e.legal_entity_id = _entity and e.status in ('awaiting_accounting', 'reversed')
                              and e.business_date between ap.start_date and ap.end_date and e.business_date >= coalesce(st.operational_posting_from, 'infinity'::date)))
               order by ap.start_date desc), '[]'::jsonb)
             from public.accounting_periods ap where ap.legal_entity_id = _entity));
end $$;

create or replace function public.set_period_status(_period uuid, _status text) returns void
language plpgsql security definer set search_path = public as $$
declare _p public.accounting_periods; _n int;
begin
  if _status not in ('open','closed') then raise exception 'Invalid status'; end if;
  select * into _p from public.accounting_periods where id = _period;
  if not found or not public.has_permission(_p.organization_id, 'ledger.configure', _p.legal_entity_id) then raise exception 'Not allowed'; end if;
  if _p.status = 'locked' then raise exception 'A locked period cannot be changed'; end if;
  if _status = 'closed' then
    perform pg_advisory_xact_lock(hashtextextended(_p.legal_entity_id::text, 0));
    select count(*) into _n from public.pending_posting_events e join public.accounting_settings st on st.legal_entity_id = e.legal_entity_id
     where e.legal_entity_id = _p.legal_entity_id and e.status in ('awaiting_accounting', 'reversed')
       and e.business_date between _p.start_date and _p.end_date and e.business_date >= st.operational_posting_from;
    if _n > 0 then raise exception '% operational records dated in % are not posted yet. Post them before closing the period', _n, _p.name; end if;
  end if;
  update public.accounting_periods
     set status = _status, closed_at = case when _status = 'closed' then now() end, closed_by = case when _status = 'closed' then auth.uid() end
   where id = _period;
end $$;

-- ============ 5. CHART OF ACCOUNTS ============
create function public.chart_list(_org uuid, _entity uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record;
begin
  select * into sc from public.finance_scope(_org, 'ledger.view', _entity, null);
  if _entity is null or not (_entity = any(sc.entity_ids)) then raise exception 'Select a legal entity you can view the ledger of'; end if;
  return jsonb_build_object('can_configure', public.has_permission(_org, 'ledger.configure', _entity),
    'currency', (select e.currency_code from public.legal_entities e where e.id = _entity),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name, 'account_type', a.account_type, 'subtype', a.subtype, 'pl_section', a.pl_section,
               'normal_balance', a.normal_balance, 'is_active', a.is_active, 'line_count', coalesce(t.n, 0), 'balance', public.dec2(coalesce(t.bal, 0)),
               'used_for', (select string_agg(distinct r.label, ', ') from public.account_mappings m join public.posting_roles() r on r.role = m.role where m.account_id = a.id)) order by a.code), '[]'::jsonb)
             from public.chart_of_accounts a
             left join (select l.account_id, count(*) n, sum(l.debit - l.credit) bal from public.journal_lines l where l.legal_entity_id = _entity group by 1) t on t.account_id = a.id
            where a.legal_entity_id = _entity));
end $$;

create function public.save_account(_entity uuid, _id uuid, _code text, _name text, _type text, _subtype text, _pl_section text, _active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; a public.chart_of_accounts; _used boolean; _sec text := nullif(btrim(coalesce(_pl_section, '')), ''); _sub text := coalesce(nullif(btrim(coalesce(_subtype, '')), ''), 'other');
begin
  e := public.accounting_entity(_entity, 'ledger.configure');
  _code := btrim(coalesce(_code, '')); _name := btrim(coalesce(_name, ''));
  if _code !~ '^[0-9A-Za-z.-]{3,12}$' then raise exception 'Enter an account code of 3 to 12 letters or digits'; end if;
  if length(_name) < 2 or length(_name) > 120 then raise exception 'Enter an account name between 2 and 120 characters'; end if;
  if _type not in ('asset', 'liability', 'equity', 'revenue', 'cost_of_sales', 'expense') then raise exception 'Choose an account type'; end if;
  if _sub !~ '^[a-z_]{2,40}$' then raise exception 'The account group may contain lower-case letters and underscores only'; end if;
  if (_type = 'revenue' and coalesce(_sec, '') not in ('revenue', 'other_income')) or (_type = 'cost_of_sales' and coalesce(_sec, '') <> 'cost_of_sales')
     or (_type = 'expense' and coalesce(_sec, '') not in ('operating_expense', 'other_expense', 'financing_expense', 'income_tax'))
     or (_type in ('asset', 'liability', 'equity') and _sec is not null) then
    raise exception 'Choose the profit and loss section that fits this account type';
  end if;
  if exists (select 1 from public.chart_of_accounts x where x.legal_entity_id = _entity and x.code = _code and x.id is distinct from _id) then
    raise exception 'An account with this code already exists';
  end if;
  if _id is null then
    insert into public.chart_of_accounts (organization_id, legal_entity_id, code, name, account_type, subtype, normal_balance, pl_section, is_active)
    values (e.organization_id, _entity, _code, _name, _type, _sub, case when _type in ('asset', 'cost_of_sales', 'expense') then 'debit' else 'credit' end, _sec, coalesce(_active, true))
    returning id into _id;
    return _id;
  end if;
  select * into a from public.chart_of_accounts where id = _id and legal_entity_id = _entity for update;
  if not found then raise exception 'Account not found'; end if;
  _used := exists (select 1 from public.journal_lines l where l.account_id = a.id);
  if _used and (a.code <> _code or a.account_type <> _type) then raise exception 'This account has postings; its code and type can no longer be changed'; end if;
  if not coalesce(_active, true) and exists (select 1 from public.account_mappings m where m.account_id = a.id) then
    raise exception 'This account is used by the posting rules. Map another account first';
  end if;
  update public.chart_of_accounts
     set code = _code, name = _name, account_type = _type, subtype = _sub, pl_section = _sec, is_active = coalesce(_active, true),
         normal_balance = case when a.account_type = _type then a.normal_balance when _type in ('asset', 'cost_of_sales', 'expense') then 'debit' else 'credit' end
   where id = a.id;
  return a.id;
end $$;
create trigger audit_chart_of_accounts after insert or update or delete on public.chart_of_accounts for each row execute function public.audit_row();

-- ============ 6. GRANTS ============
revoke execute on function public.journal_list(uuid, date, date, uuid, uuid, text, int, int), public.journal_detail(uuid, uuid),
  public.account_statement(uuid, text, date, date, uuid, uuid, int, int), public.trial_balance(uuid, date, date, uuid, uuid),
  public.profit_and_loss(uuid, date, date, uuid, uuid), public.balance_sheet(uuid, date, uuid), public.inventory_valuation(uuid, uuid, uuid),
  public.inventory_cost_history(uuid, uuid, uuid, int), public.period_list(uuid, uuid), public.chart_list(uuid, uuid),
  public.save_account(uuid, uuid, text, text, text, text, text, boolean) from public, anon;
grant execute on function public.journal_list(uuid, date, date, uuid, uuid, text, int, int), public.journal_detail(uuid, uuid),
  public.account_statement(uuid, text, date, date, uuid, uuid, int, int), public.trial_balance(uuid, date, date, uuid, uuid),
  public.profit_and_loss(uuid, date, date, uuid, uuid), public.balance_sheet(uuid, date, uuid), public.inventory_valuation(uuid, uuid, uuid),
  public.inventory_cost_history(uuid, uuid, uuid, int), public.period_list(uuid, uuid), public.chart_list(uuid, uuid),
  public.save_account(uuid, uuid, text, text, text, text, text, boolean) to authenticated, service_role;
-- Phase 3 test harness: posting of operational records, stock costing and financial statements.
-- Run (database owner):  select app_tests.phase3_accounting();
-- Builds isolated fixtures (two organizations, one legal entity with two stations, people with owner, finance manager,
-- accountant, station manager, regional manager and viewer grants), creates every operational record through the real
-- Phase 2 functions, runs every check as the real `authenticated` role with that person's identity, then ALWAYS raises
-- 'TEST_RESULTS {json}', so everything is rolled back. A check passes only on the exact expected value or message.

create or replace function app_tests.p3_post(_uid uuid, _event uuid, _input jsonb default '{}'::jsonb) returns text language sql as $fn$
  select app_tests.run_as(_uid, format($q$select (public.post_operational_event(%L, %L::jsonb)->>'status') || '/' || (public.post_operational_event(%L, %L::jsonb)->>'already_posted')$q$, _event, _input, _event, _input))
$fn$;
create or replace function app_tests.p3_bal(_entity uuid, _code text) returns text language sql stable as $fn$
  select coalesce(sum(l.debit - l.credit), 0)::numeric(20,2)::text from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id
   where l.legal_entity_id = _entity and a.code = _code
$fn$;
create or replace function app_tests.p3_journal(_event uuid) returns text language sql stable as $fn$
  select string_agg(a.code || case when l.debit > 0 then ' D ' || l.debit else ' C ' || l.credit end, ', ' order by l.line_no)
    from public.pending_posting_events e join public.journal_lines l on l.journal_entry_id = e.journal_entry_id join public.chart_of_accounts a on a.id = l.account_id
   where e.id = _event
$fn$;
create or replace function app_tests.p3_cost(_station uuid, _product uuid) returns text language sql stable as $fn$
  select coalesce((select b.quantity::text || '/' || b.value::text from public.inventory_cost_balances b where b.station_id = _station and b.product_id = _product), 'none')
$fn$;

create or replace function app_tests.phase3_accounting() returns void language plpgsql as $fn$
declare
  r jsonb := '[]'::jsonb;
  uA uuid := 'f3000000-0000-4000-8000-000000000001';   -- owner of organization A
  uFin uuid := 'f3000000-0000-4000-8000-000000000002'; -- finance manager, legal entity A1
  uAcc uuid := 'f3000000-0000-4000-8000-000000000003'; -- accountant, legal entity A1
  uMgr uuid := 'f3000000-0000-4000-8000-000000000004'; -- station manager, station S1
  uSup uuid := 'f3000000-0000-4000-8000-000000000005'; -- regional manager, legal entity A1
  uView uuid := 'f3000000-0000-4000-8000-000000000006';-- viewer, organization A
  uB uuid := 'f3000000-0000-4000-8000-000000000007';   -- owner of organization B
  demo uuid := 'd0000000-0000-4000-8000-000000000001';
  orgA uuid; orgB uuid; ent uuid; entB uuid; s1 uuid; s2 uuid; pA uuid; T1 uuid; T2 uuid; P1 uuid; N1 uuid;
  tok text; x text; y text; pass int; fail int; t0 timestamptz := now(); tz text := 'Africa/Dar_es_Salaam'; bd1 date; today date;
  adj uuid; d1 uuid; sh1 uuid; sh2 uuid; tr uuid; gain uuid; loss uuid;
  eOB uuid; eDel uuid; eSales uuid; eCash uuid; eNs uuid; eTr uuid; eLoss uuid; eGain uuid; eSales2 uuid; eCash2 uuid;
  j0 int; jA int; acc uuid; nostart text := 'ERR: Set the date from which operational records are posted to the ledger';
begin
  bd1 := ((t0 - interval '21 hours') at time zone tz)::date;
  today := (t0 at time zone tz)::date;
  select count(*) into j0 from public.journal_entries;

  -- ================= fixtures =================
  set constraints public.profiles_id_fkey deferred;
  perform set_config('app.audit_source', 'test_fixture', true);
  insert into public.profiles (id, email, full_name, email_verified) values
    (uA, 'owner.a@p3.test', 'Owner A', true), (uFin, 'fin.a@p3.test', 'Finance A', true), (uAcc, 'acc.a@p3.test', 'Accountant A', true),
    (uMgr, 'mgr.s1@p3.test', 'Manager S1', true), (uSup, 'sup.a@p3.test', 'Supervisor A', true), (uView, 'view.a@p3.test', 'Viewer A', true), (uB, 'owner.b@p3.test', 'Owner B', true);
  orgA := app_tests.must(app_tests.run_as(uA, $q$select public.create_organization('P3 Fixture Org A', 'P3 A1 Ltd')::text$q$));
  orgB := app_tests.must(app_tests.run_as(uB, $q$select public.create_organization('P3 Fixture Org B', 'P3 B1 Ltd')::text$q$));
  select id into ent from public.legal_entities where organization_id = orgA;
  select id into entB from public.legal_entities where organization_id = orgB;
  perform app_tests.exec_as(uA, format($q$insert into public.stations (organization_id, legal_entity_id, code, name) values (%L, %L, 'S1', 'Fixture S1'), (%L, %L, 'S2', 'Fixture S2')$q$, orgA, ent, orgA, ent));
  select id into s1 from public.stations where organization_id = orgA and code = 'S1';
  select id into s2 from public.stations where organization_id = orgA and code = 'S2';
  insert into public.station_settings (station_id, organization_id, legal_entity_id, business_day_start, is_24_hours) values (s1, orgA, ent, ((t0 - interval '21 hours') at time zone tz)::time, true)
    on conflict (station_id) do update set business_day_start = excluded.business_day_start, is_24_hours = true;
  select id into pA from public.fuel_products where organization_id = orgA and code = 'PMS';
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null), %L)', orgA, 'fin.a@p3.test', 'finance_manager', ent)); perform app_tests.must(app_tests.run_as(uFin, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null), %L)', orgA, 'acc.a@p3.test', 'accountant', ent)); perform app_tests.must(app_tests.run_as(uAcc, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null), null, %L)', orgA, 'mgr.s1@p3.test', 'station_manager', s1)); perform app_tests.must(app_tests.run_as(uMgr, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null), %L)', orgA, 'sup.a@p3.test', 'regional_manager', ent)); perform app_tests.must(app_tests.run_as(uSup, format('select public.accept_invitation(%L)::text', tok)));
  tok := app_tests.run_as(uA, format('select public.create_invitation(%L, %L, (select id from public.roles where key = %L and organization_id is null))', orgA, 'view.a@p3.test', 'viewer')); perform app_tests.must(app_tests.run_as(uView, format('select public.accept_invitation(%L)::text', tok)));

  -- station set-up and operational records, all through the Phase 2 functions
  T1 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T1', 'Tank 1', 30000, 28000, 0, 'volume_entry')::text$q$, s1, pA)));
  T2 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_tank(%L, null, %L, 'T2', 'Tank 2', 30000, 28000, 0, 'volume_entry')::text$q$, s2, pA)));
  P1 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_pump(%L, null, 'P1', 'Pump 1')::text$q$, s1)));
  N1 := app_tests.must(app_tests.run_as(uA, format($q$select public.save_nozzle(%L, null, %L, %L, 'N1')::text$q$, s1, P1, pA)));
  perform app_tests.exec_as(uA, format($q$select public.set_nozzle_tanks(%L, %L::jsonb, %L)$q$, N1, jsonb_build_array(jsonb_build_object('tank_id', T1)), t0 - interval '40 hours'));
  perform app_tests.must(app_tests.run_as(uA, format($q$select public.set_fuel_price(%L, %L, 3000, %L, 'Opening price')::text$q$, s1, pA, t0 - interval '40 hours')));
  perform app_tests.exec_as(uSup, format('select public.decide_meter_event(%L, true)', app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_meter_event(%L, 'opening', %L, null, 1000, 'Reading at go-live', 'mo-n1')::text$q$, N1, t0 - interval '30 hours')))));
  adj := app_tests.must(app_tests.run_as(uMgr, format($q$select public.request_stock_adjustment(%L, 'opening_balance', 1000, 'Opening stock count', %L, 'ob-t1')::text$q$, T1, t0 - interval '30 hours')));
  perform app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', adj));
  y := jsonb_build_object('delivery_note_number', 'DN-3001', 'supplier_name', 'Fixture Supplier', 'declared_litres', 500, 'started_at', t0 - interval '26 hours', 'finished_at', t0 - interval '25 hours 30 minutes',
        'before', jsonb_build_object('volume_litres', 1000, 'taken_at', t0 - interval '26 hours 5 minutes'), 'after', jsonb_build_object('volume_litres', 1500, 'taken_at', t0 - interval '25 hours 20 minutes'),
        'dispensed_during_litres', 0)::text;
  d1 := app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_delivery(%L, %L::jsonb, 'del-1')::text$q$, T1, y)));
  perform app_tests.exec_as(uSup, format('select public.decide_delivery(%L, true)', d1));
  sh1 := app_tests.must(app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Day', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'sh1', %L)::text$q$,
    s1, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 1500)), t0 - interval '20 hours')));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_non_sale(%L, %L, 'internal_use', 10, 'Generator', 'Supervisor Asha', null, %L, 'ns-1')::text$q$, sh1, N1, t0 - interval '15 hours')));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 1300, %L)::text$q$, sh1, N1, t0 - interval '12 hours')));
  perform app_tests.run_as(uMgr, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, sh1, T1, jsonb_build_object('volume_litres', 1200, 'taken_at', t0 - interval '12 hours')::text));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_cash', 600000, '{}'::jsonb, 'm-1')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_mobile_money', 200000, '{"reference":"MM batch 1"}'::jsonb, 'm-2')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_credit', 60000, '{"counterparty":"Acme Ltd"}'::jsonb, 'm-3')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'debtor_collection_cash', 50000, '{"counterparty":"Acme Ltd"}'::jsonb, 'm-4')::text$q$, sh1)));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'cash_deposit', 400000, '{"reference":"Slip 1"}'::jsonb, 'm-5')::text$q$, sh1)));
  perform app_tests.exec_as(uMgr, format($q$select public.set_shift_closing(%L, 245000, null, null, 'Cash and sales differences under review')$q$, sh1));
  perform app_tests.must(app_tests.run_as(uMgr, format('select public.shift_submit(%L)::text', sh1)));
  x := app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'Differences are under review')$q$, sh1));
  if x <> 'OK' then raise exception 'FIXTURE STEP FAILED: shift 1 approval: %', x; end if;
  tr := app_tests.must(app_tests.run_as(uMgr, format($q$select public.dispatch_transfer(%L, %L, 200, %L, 'TR-1', 'tr-1')::text$q$, T1, T2, t0 - interval '10 hours')));
  x := app_tests.run_as(uA, format($q$select public.receive_transfer(%L, 190, %L, true, 'rc-1')$q$, tr, t0 - interval '9 hours'));
  if x <> 'received_with_mismatch' then raise exception 'FIXTURE STEP FAILED: transfer receipt: %', x; end if;
  loss := app_tests.must(app_tests.run_as(uMgr, format($q$select public.request_stock_adjustment(%L, 'approved_loss', -20, 'Spillage during maintenance', %L, 'loss-1')::text$q$, T1, t0 - interval '8 hours')));
  perform app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', loss));
  gain := app_tests.must(app_tests.run_as(uA, format($q$select public.request_stock_adjustment(%L, 'approved_gain', 50, 'Recount', %L, 'gain-1')::text$q$, T2, t0 - interval '7 hours')));
  perform app_tests.exec_as(uSup, format('select public.decide_stock_adjustment(%L, true)', gain));
  sh2 := app_tests.must(app_tests.run_as(uMgr, format($q$select public.open_shift(%L, %L, 'Evening', null, %L::jsonb, %L::jsonb, 0, null, '[{"person_name":"Asha"}]'::jsonb, null, 'sh2', %L)::text$q$,
    s1, bd1, jsonb_build_array(jsonb_build_object('nozzle_id', N1)), jsonb_build_array(jsonb_build_object('tank_id', T1, 'volume_litres', 980)), t0 - interval '6 hours')));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_pump_reading(%L, %L, 'closing', 1400, %L)::text$q$, sh2, N1, t0 - interval '5 hours')));
  perform app_tests.run_as(uMgr, format($q$select public.record_shift_tank_reading(%L, %L, %L::jsonb)$q$, sh2, T1, jsonb_build_object('volume_litres', 880, 'taken_at', t0 - interval '5 hours')::text));
  perform app_tests.must(app_tests.run_as(uMgr, format($q$select public.record_shift_money(%L, 'sale_cash', 300000, '{}'::jsonb, 'n-1')::text$q$, sh2)));
  perform app_tests.exec_as(uMgr, format($q$select public.set_shift_closing(%L, 300000, null, null, null)$q$, sh2));
  perform app_tests.must(app_tests.run_as(uMgr, format('select public.shift_submit(%L)::text', sh2)));
  x := app_tests.exec_as(uSup, format($q$select public.shift_review(%L, 'approve', 'Checked')$q$, sh2));
  if x <> 'OK' then raise exception 'FIXTURE STEP FAILED: shift 2 approval: %', x; end if;

  select id into eOB from public.pending_posting_events where source_id = adj;
  select id into eDel from public.pending_posting_events where source_id = d1;
  select id into eSales from public.pending_posting_events where source_id = sh1 and event_type = 'fuel_sales';
  select id into eCash from public.pending_posting_events where source_id = sh1 and event_type = 'cash_custody';
  select id into eNs from public.pending_posting_events where source_id = sh1 and event_type = 'non_sale_dispensing';
  select id into eTr from public.pending_posting_events where source_id = tr;
  select id into eLoss from public.pending_posting_events where source_id = loss;
  select id into eGain from public.pending_posting_events where source_id = gain;
  select id into eSales2 from public.pending_posting_events where source_id = sh2 and event_type = 'fuel_sales';
  select id into eCash2 from public.pending_posting_events where source_id = sh2 and event_type = 'cash_custody';
  r := app_tests.chk(r, 'fixture.ten_operational_records_queued_and_nothing_posted', (select count(*)::text || '/' || count(*) filter (where status = 'awaiting_accounting')::text from public.pending_posting_events where organization_id = orgA)
    || '/' || (select count(*)::text from public.journal_entries where organization_id = orgA), '10/10/0');
  r := app_tests.chk(r, 'fixture.shift_figures', (select (payload->'totals'->>'saleable_litres') || '/' || (payload->'totals'->>'expected_sales') || '/' || (payload->'totals'->>'sales_gap') || '/' || (payload->'totals'->>'cash_variance') from public.pending_posting_events where id = eSales), '290.000/870000.00/-10000.00/-5000.00');

  -- ================= set-up: defaults, access and confirmation =================
  r := app_tests.chk(r, 'setup.new_entity_gets_settings_and_default_mapping', (select sales_tax_policy || '/' || coalesce(operational_posting_from::text, 'none') || '/' || coalesce(mappings_confirmed_at::text, 'unconfirmed') from public.accounting_settings where legal_entity_id = ent)
    || '/' || (select count(*)::text from public.account_mappings where legal_entity_id = ent), 'not_set/none/unconfirmed/27');
  r := app_tests.chk(r, 'setup.new_accounts_added_to_chart', (select string_agg(code, ',' order by code) from public.chart_of_accounts where legal_entity_id = ent and code in ('1030','1160','1170','1180','1250','3090','4095','4910','6180','6190')), '1030,1160,1170,1180,1250,3090,4095,4910,6180,6190');
  r := app_tests.chk(r, 'post.station_manager_refused', app_tests.p3_post(uMgr, eOB, '{"total_value":"2500000"}'), 'ERR: You are not allowed to post to the ledger of this legal entity');
  r := app_tests.chk(r, 'post.viewer_refused', app_tests.p3_post(uView, eOB, '{"total_value":"2500000"}'), 'ERR: You are not allowed to post to the ledger of this legal entity');
  r := app_tests.chk(r, 'post.other_organization_refused', app_tests.p3_post(uB, eOB, '{"total_value":"2500000"}'), 'ERR: You are not allowed to post to the ledger of this legal entity');
  r := app_tests.chk(r, 'post.unconfirmed_mapping_refused', app_tests.p3_post(uFin, eOB, '{"total_value":"2500000"}'), 'ERR: The account mapping of this legal entity has not been confirmed yet');
  r := app_tests.chk(r, 'setup.accountant_cannot_confirm_mapping', app_tests.exec_as(uAcc, format('select public.confirm_account_mappings(%L)', ent)), 'ERR: You do not have access to this legal entity');
  r := app_tests.chk(r, 'setup.other_organization_cannot_confirm', app_tests.exec_as(uB, format('select public.confirm_account_mappings(%L)', ent)), 'ERR: You do not have access to this legal entity');
  r := app_tests.chk(r, 'setup.direct_table_write_refused', app_tests.exec_as(uFin, format($q$update public.accounting_settings set mappings_confirmed_at = now() where legal_entity_id = %L$q$, ent)), 'ERR: permission denied for table accounting_settings');
  r := app_tests.chk(r, 'setup.mapping_to_account_of_other_entity_refused', app_tests.exec_as(uFin, format($q$select public.set_account_mapping(%L, 'station_cash', null, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '1010'))$q$, ent, entB)), 'ERR: Choose an active account of this legal entity');
  y := app_tests.exec_as(uFin, format('select public.confirm_account_mappings(%L)', ent));
  r := app_tests.chk(r, 'setup.confirmed_by_finance_manager', y || '/' || (select (mappings_confirmed_by = uFin)::text from public.accounting_settings where legal_entity_id = ent), 'OK/true');
  r := app_tests.chk(r, 'post.without_start_date_refused', app_tests.p3_post(uFin, eOB, '{"total_value":"2500000"}'), nostart);
  r := app_tests.chk(r, 'setup.tax_rate_required_when_included', app_tests.exec_as(uFin, format($q$select public.save_accounting_settings(%L, 'inclusive', null, %L)$q$, ent, bd1 - 5)), 'ERR: Enter the tax rate included in prices, between 0 and 100 percent');
  r := app_tests.chk(r, 'setup.start_date_saved', app_tests.exec_as(uFin, format($q$select public.save_accounting_settings(%L, 'not_set', null, %L)$q$, ent, bd1 - 5)), 'OK');
  r := app_tests.chk(r, 'setup.read_by_viewer_and_refused_to_station_manager', app_tests.run_as(uView, format($q$select (public.accounting_setup(%L, %L)->>'can_configure') || '/' || jsonb_array_length(public.accounting_setup(%L, %L)->'mappings')$q$, orgA, ent, orgA, ent))
    || ' | ' || app_tests.run_as(uMgr, format($q$select public.accounting_setup(%L, %L)::text$q$, orgA, ent)), 'false/27 | ERR: You do not have access to this information');

  -- ================= opening value, delivery and the moving average =================
  r := app_tests.chk(r, 'post.opening_value_required', app_tests.p3_post(uFin, eOB), 'ERR: Enter the total value of this stock, greater than zero, with at most two decimals');
  r := app_tests.chk(r, 'post.value_with_three_decimals_refused', app_tests.p3_post(uFin, eOB, '{"total_value":"2500000.005"}'), 'ERR: Enter the total value of this stock, greater than zero, with at most two decimals');
  r := app_tests.chk(r, 'post.later_record_before_earlier_refused', app_tests.p3_post(uFin, eDel, '{"total_value":"1400000"}'), 'ERR: Post the earlier record of % first (stock opening balance)');
  r := app_tests.chk(r, 'post.opening_stock_by_accountant', app_tests.p3_post(uAcc, eOB, '{"total_value":"2500000"}'), 'posted/true');
  r := app_tests.chk(r, 'post.opening_stock_journal', app_tests.p3_journal(eOB) || ' | ' || app_tests.p3_cost(s1, pA), '1310 D 2500000.00, 3090 C 2500000.00 | 1000.000/2500000.00');
  y := app_tests.p3_post(uFin, eOB, '{"total_value":"9999"}');
  r := app_tests.chk(r, 'post.duplicate_source_posts_once', y || '/' || (select count(*)::text from public.journal_entries where organization_id = orgA) || '/' || app_tests.p3_bal(ent, '1310'), 'posted/true/1/2500000.00');
  y := app_tests.p3_post(uAcc, eDel, '{"total_value":"1400000","supplier_document":"INV-77"}');
  r := app_tests.chk(r, 'post.delivery_at_its_entered_value', y || ' | ' || app_tests.p3_journal(eDel), 'posted/true | 1310 D 1400000.00, 2020 C 1400000.00');
  r := app_tests.chk(r, 'cost.weighted_average_after_delivery_1000_at_2500_plus_500_at_2800', app_tests.p3_cost(s1, pA) || '/' || (select round(value / quantity, 4)::text from public.inventory_cost_balances where station_id = s1 and product_id = pA), '1500.000/3900000.00/2600.0000');

  -- ================= sales, cash custody, non-sale dispensing =================
  r := app_tests.chk(r, 'post.sales_refused_until_tax_treatment_chosen', app_tests.p3_post(uFin, eSales), 'ERR: Choose how tax on sales is treated before posting sales');
  perform app_tests.exec_as(uFin, format($q$select public.save_accounting_settings(%L, 'none', null, %L)$q$, ent, bd1 - 5));
  r := app_tests.chk(r, 'post.cash_custody_before_sales_refused', app_tests.p3_post(uFin, eCash), 'ERR: Post the earlier record of % first (fuel sales)');
  y := app_tests.p3_post(uAcc, eSales);
  r := app_tests.chk(r, 'post.sales_revenue_by_meter_and_cost_at_average', y || ' | ' || app_tests.p3_journal(eSales),
    'posted/true | 1010 D 600000.00, 1150 D 200000.00, 1200 D 60000.00, 4010 C 870000.00, 5010 D 754000.00, 1310 C 754000.00, 1250 D 10000.00');
  r := app_tests.chk(r, 'post.sales_litres_on_revenue_line_and_stock_value_reduced', (select l.quantity::text from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id join public.pending_posting_events e on e.journal_entry_id = l.journal_entry_id where e.id = eSales and a.code = '4010')
    || ' | ' || app_tests.p3_cost(s1, pA), '290.000 | 1210.000/3146000.00');
  x := app_tests.p3_bal(ent, '4010');
  y := app_tests.p3_post(uAcc, eCash);
  r := app_tests.chk(r, 'post.cash_custody_journal', y || ' | ' || app_tests.p3_journal(eCash),
    'posted/true | 1010 D 50000.00, 1200 C 50000.00, 1030 D 400000.00, 1010 C 400000.00, 1250 D 5000.00, 1010 C 5000.00');
  r := app_tests.chk(r, 'post.customer_payment_reduces_receivable_without_new_sales', app_tests.p3_bal(ent, '1200') || '/' || (app_tests.p3_bal(ent, '4010') = x)::text, '10000.00/true');
  r := app_tests.chk(r, 'post.bank_deposit_does_not_increase_revenue', app_tests.p3_bal(ent, '1030') || '/' || app_tests.p3_bal(ent, '4010'), '400000.00/-870000.00');
  r := app_tests.chk(r, 'post.ledger_station_cash_equals_counted_cash', app_tests.p3_bal(ent, '1010'), '245000.00');
  r := app_tests.chk(r, 'post.differences_are_held_under_review_not_expensed', app_tests.p3_bal(ent, '1250') || '/' || app_tests.p3_bal(ent, '6150'), '15000.00/0.00');
  y := app_tests.p3_post(uAcc, eNs);
  r := app_tests.chk(r, 'post.internal_use_at_average_cost', y || ' | ' || app_tests.p3_journal(eNs) || ' | ' || app_tests.p3_cost(s1, pA), 'posted/true | 6190 D 26000.00, 1310 C 26000.00 | 1200.000/3120000.00');

  -- ================= transfer, loss, gain =================
  r := app_tests.chk(r, 'post.gain_without_stock_value_refused', app_tests.p3_post(uFin, eGain), 'ERR: There is no stock value on record for this product at Fixture S2, so the adjustment cannot be valued at average cost. Post the opening stock value or a delivery first');
  x := app_tests.p3_bal(ent, '4010');
  y := app_tests.p3_post(uAcc, eTr);
  r := app_tests.chk(r, 'post.transfer_moves_value_between_stations', y || ' | ' || app_tests.p3_journal(eTr) || ' | ' || app_tests.p3_cost(s1, pA) || ' | ' || app_tests.p3_cost(s2, pA),
    'posted/true | 1310 D 494000.00, 1250 D 26000.00, 1310 C 520000.00 | 1000.000/2600000.00 | 190.000/494000.00');
  r := app_tests.chk(r, 'post.transfer_creates_no_revenue', (app_tests.p3_bal(ent, '4010') = x)::text || '/' || (select string_agg(coalesce(s.code, '-') || ':' || (l.debit - l.credit)::text, ',' order by l.line_no) from public.journal_lines l join public.pending_posting_events e on e.journal_entry_id = l.journal_entry_id left join public.stations s on s.id = l.station_id where e.id = eTr),
    'true/S2:494000.00,S2:26000.00,S1:-520000.00');
  y := app_tests.p3_post(uAcc, eLoss);
  r := app_tests.chk(r, 'post.approved_loss_at_average_cost', y || ' | ' || app_tests.p3_journal(eLoss) || ' | ' || app_tests.p3_cost(s1, pA), 'posted/true | 6140 D 52000.00, 1310 C 52000.00 | 980.000/2548000.00');
  y := app_tests.p3_post(uAcc, eGain);
  r := app_tests.chk(r, 'post.approved_gain_at_average_cost', y || ' | ' || app_tests.p3_journal(eGain) || ' | ' || app_tests.p3_cost(s2, pA), 'posted/true | 1310 D 130000.00, 4910 C 130000.00 | 240.000/624000.00');
  r := app_tests.chk(r, 'cost.negative_stock_refused', app_tests.run_owner(format('select public.cost_quote(%L, %L, 100000)::text', s2, pA)), 'ERR: The ledger holds 240.000 L of Petrol at Fixture S2 but this record takes out 100000 L. Post the opening stock value or the missing delivery first');

  -- ================= tax included in prices =================
  perform app_tests.exec_as(uFin, format($q$select public.save_accounting_settings(%L, 'inclusive', 18, %L)$q$, ent, bd1 - 5));
  y := app_tests.p3_post(uAcc, eSales2);
  r := app_tests.chk(r, 'post.sales_with_tax_included_at_18_percent', y || ' | ' || app_tests.p3_journal(eSales2),
    'posted/true | 1010 D 300000.00, 4010 C 254237.29, 5010 D 260000.00, 1310 C 260000.00, 2100 C 45762.71');
  y := app_tests.p3_post(uAcc, eCash2);
  r := app_tests.chk(r, 'post.cash_custody_with_nothing_to_record_is_posted_without_a_journal', y || '/' || (select coalesce(journal_entry_id::text, 'no journal') || '/' || left(posting_note, 32) from public.pending_posting_events where id = eCash2), 'posted/true/no journal/Nothing to record in the ledger.');
  r := app_tests.chk(r, 'setup.start_date_cannot_change_after_posting', app_tests.exec_as(uFin, format($q$select public.save_accounting_settings(%L, 'inclusive', 18, %L)$q$, ent, bd1)), 'ERR: The posting start date cannot be changed after operational records have been posted');
  select count(*) into jA from public.journal_entries where organization_id = orgA;
  r := app_tests.chk(r, 'post.one_journal_per_record_with_ledger_effect', jA::text || '/' || (select count(*)::text from public.pending_posting_events where organization_id = orgA and status = 'posted'), '9/10');
  r := app_tests.chk(r, 'ledger.every_journal_balances', (select count(*)::text from (select journal_entry_id from public.journal_lines where organization_id = orgA group by 1 having sum(debit) <> sum(credit)) q), '0');
  r := app_tests.chk(r, 'ledger.journals_link_to_their_source_record', (select count(*)::text from public.journal_entries je join public.pending_posting_events e on e.journal_entry_id = je.id where je.organization_id = orgA and je.source_type = 'operational_event' and je.source_id = e.id::text || ':1'), '9');

  -- ================= statements =================
  r := app_tests.chk(r, 'statement.trial_balance_balances', app_tests.run_as(uAcc, format($q$select (t->'totals'->>'balanced') || '/' || (t->'totals'->>'debit') || '/' || (t->'totals'->>'credit') || '/' || (t->'totals'->>'closing_debit') || '/' || (t->'totals'->>'closing_credit') from public.trial_balance(%L, %L, %L, %L) t$q$, orgA, bd1 - 5, today, ent)),
    'true/7267000.00/7267000.00/5200000.00/5200000.00');
  r := app_tests.chk(r, 'statement.profit_and_loss', app_tests.run_as(uFin, format($q$select concat_ws('/', p->'sections'->0->>'amount', p->'sections'->1->>'amount', p->'totals'->>'gross_profit', p->'sections'->2->>'amount', p->'totals'->>'operating_profit', p->'sections'->3->>'amount', p->'totals'->>'profit_before_tax', p->>'income_tax_recorded') from public.profit_and_loss(%L, %L, %L, %L) p$q$, orgA, bd1 - 5, today, ent)),
    '1124237.29/1014000.00/110237.29/78000.00/32237.29/130000.00/162237.29/false');
  r := app_tests.chk(r, 'statement.balance_sheet_balances', app_tests.run_as(uFin, format($q$select concat_ws('/', b->'totals'->>'assets', b->'totals'->>'liabilities', b->'totals'->>'equity', b->>'result_to_date', b->'totals'->>'difference', b->'totals'->>'balanced') from public.balance_sheet(%L, %L, %L) b$q$, orgA, today, ent)),
    '4108000.00/1445762.71/2500000.00/162237.29/0.00/true');
  r := app_tests.chk(r, 'statement.station_profit_and_loss_stops_at_station', app_tests.run_as(uFin, format($q$select (p->'sections'->0->>'amount') || '/' || (p->>'whole_books') from public.profit_and_loss(%L, %L, %L, null, %L) p$q$, orgA, bd1 - 5, today, s2)), '0.00/false');
  r := app_tests.chk(r, 'statement.account_statement_running_balance', app_tests.run_as(uAcc, format($q$select concat_ws('/', a->>'opening', a->>'debit', a->>'credit', a->>'closing', a->>'count', a->'rows'->-1->>'balance') from public.account_statement(%L, '1010', %L, %L, %L) a$q$, orgA, bd1 - 5, today, ent)),
    '0.00/950000.00/405000.00/545000.00/5/545000.00');
  r := app_tests.chk(r, 'statement.inventory_valuation_agrees_with_ledger_and_book_stock', app_tests.run_as(uFin, format($q$select concat_ws('/', v->>'total_value', v->>'ledger_inventory', v->'rows'->0->>'quantity', v->'rows'->0->>'average_cost', v->'rows'->0->>'difference_litres', v->'rows'->1->>'difference_litres') from public.inventory_valuation(%L, %L) v$q$, orgA, ent)),
    '2912000.00/2912000.00/880.000/2600.0000/0.000/0.000');
  r := app_tests.chk(r, 'statement.station_manager_refused', app_tests.run_as(uMgr, format($q$select public.trial_balance(%L, %L, %L)::text$q$, orgA, bd1 - 5, today)), 'ERR: You do not have access to this information');
  r := app_tests.chk(r, 'statement.other_organization_refused', app_tests.run_as(uB, format($q$select public.profit_and_loss(%L, %L, %L)::text$q$, orgA, bd1 - 5, today)), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'statement.entity_of_other_organization_refused', app_tests.run_as(uA, format($q$select public.balance_sheet(%L, %L, %L)::text$q$, orgA, today, entB)), 'ERR: Scope mismatch: legal entity does not belong to this organization');
  r := app_tests.chk(r, 'queue.read_by_viewer_counts', app_tests.run_as(uView, format($q$select (q->'counts'->>'posted') || '/' || (q->'counts'->>'awaiting_accounting') || '/' || jsonb_array_length(q->'rows') from public.posting_queue(%L) q$q$, orgA)), '10/0/10');
  r := app_tests.chk(r, 'queue.other_organization_refused', app_tests.run_as(uB, format($q$select public.posting_queue(%L)::text$q$, orgA)), 'ERR: You do not have access to this organization');
  r := app_tests.chk(r, 'journal.detail_names_source_record', app_tests.run_as(uAcc, format($q$select (d->'event'->>'event_type') || '/' || jsonb_array_length(d->'lines') || '/' || (d->>'can_reverse') from public.journal_detail(%L, (select journal_entry_id from public.pending_posting_events where id = %L)) d$q$, orgA, eSales)), 'fuel_sales/7/false');
  r := app_tests.chk(r, 'journal.detail_of_other_organization_refused', app_tests.run_as(uB, format($q$select public.journal_detail(%L, (select id from public.journal_entries where organization_id = %L limit 1))::text$q$, orgB, orgA)), 'ERR: Journal not found');
  r := app_tests.chk(r, 'journal.list_count', app_tests.run_as(uView, format($q$select (j->>'count') || '/' || jsonb_array_length(j->'rows') from public.journal_list(%L, null, null, %L, null, 'operational_event', 5) j$q$, orgA, ent)), '9/5');

  -- ================= posted records are protected =================
  perform app_tests.exec_as(uMgr, format($q$select public.request_shift_reopen(%L, 'Closing reading was misread')$q$, sh1));
  y := app_tests.exec_as(uSup, format($q$select public.approve_shift_reopen(%L, 'Agreed')$q$, sh1));
  r := app_tests.chk(r, 'protect.posted_report_cannot_be_reopened', y || ' | ' || (select string_agg(status, ',' order by opened_at) from public.shifts where id in (sh1, sh2)),
    'ERR: The report % has been posted to the ledger%. Its posting must be reversed in accounting before it can be reopened or its approval withdrawn | approved,approved');
  r := app_tests.chk(r, 'protect.posted_record_cannot_be_superseded_even_by_database_owner', app_tests.run_owner(format($q$update public.pending_posting_events set status = 'superseded', superseded_at = now() where id = %L returning 1$q$, eSales)), 'ERR: This record has been posted to the ledger. Its posting must be reversed in accounting before it can be reopened or replaced');
  r := app_tests.chk(r, 'protect.posted_record_cannot_be_made_awaiting_again', app_tests.run_owner(format($q$update public.pending_posting_events set status = 'awaiting_accounting' where id = %L returning 1$q$, eSales)), 'ERR: A queued accounting event can only be marked as superseded');
  r := app_tests.chk(r, 'protect.stock_value_records_immutable', app_tests.run_owner(format($q$update public.inventory_cost_balances set value = 1 where station_id = %L returning 1$q$, s1)) || ' | ' || app_tests.run_owner(format($q$delete from public.inventory_cost_movements where station_id = %L returning 1$q$, s1)),
    'ERR: Stock value is changed only by posting to the ledger | ERR: Stock value records cannot be deleted');
  r := app_tests.chk(r, 'protect.operational_journal_not_reversed_as_a_plain_journal', app_tests.run_as(uFin, format($q$select public.reverse_journal((select journal_entry_id from public.pending_posting_events where id = %L), 'Wrong')::text$q$, eSales2)), 'ERR: This journal was posted from an operational record. Reverse it from Operational Postings so that its stock value is corrected too');
  r := app_tests.chk(r, 'reverse.accountant_without_the_right_refused', app_tests.run_as(uAcc, format($q$select public.reverse_operational_posting(%L, 'Wrong')::text$q$, eSales2)), 'ERR: You are not allowed to reverse postings of this legal entity');
  r := app_tests.chk(r, 'reverse.reason_required', app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, ' ')::text$q$, eSales2)), 'ERR: A reason is required to reverse a posting');
  r := app_tests.chk(r, 'reverse.earlier_record_before_later_refused', app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, 'Wrong')::text$q$, eSales)), 'ERR: Later records of this station are posted. Reverse them first, latest first, so that stock value stays in date order');

  -- ================= closed periods =================
  r := app_tests.chk(r, 'period.closed_by_finance_manager', app_tests.exec_as(uFin, format($q$select public.set_period_status(p.id, 'closed') from public.accounting_periods p where p.legal_entity_id = %L and (%L between p.start_date and p.end_date or %L between p.start_date and p.end_date)$q$, ent, bd1, today)), 'OK');
  r := app_tests.chk(r, 'period.closed_period_rejects_reversal_posting', app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, 'Wrong tax treatment')::text$q$, eSales2)) || ' | ' || (select status from public.pending_posting_events where id = eSales2), 'ERR: The accounting period % is closed | posted');
  r := app_tests.chk(r, 'period.reopen_refused_to_accountant', app_tests.exec_as(uAcc, format($q$select public.set_period_status(p.id, 'open') from public.accounting_periods p where p.legal_entity_id = %L and p.status = 'closed'$q$, ent)), 'ERR: Not allowed');
  perform app_tests.exec_as(uFin, format($q$select public.set_period_status(p.id, 'open') from public.accounting_periods p where p.legal_entity_id = %L and p.status = 'closed'$q$, ent));

  -- ================= reversal, then correction through operations =================
  y := app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, 'Wrong tax treatment')->>'status'$q$, eSales2));
  r := app_tests.chk(r, 'reverse.posting_reversed_and_stock_value_restored', y || ' | ' || app_tests.p3_cost(s1, pA) || ' | ' || app_tests.p3_bal(ent, '2100') || ' | ' || (select status from public.pending_posting_events where id = eSales2), 'reversed | 980.000/2548000.00 | 0.00 | reversed');
  r := app_tests.chk(r, 'reverse.original_journal_preserved_and_linked', (select (o.reversed_by_entry_id = v.id)::text || '/' || (v.reverses_entry_id = o.id)::text || '/' || (select count(*)::text from public.journal_lines l where l.journal_entry_id = o.id) || '/' || v.reason
      from public.pending_posting_events e join public.journal_entries o on o.id = e.journal_entry_id join public.journal_entries v on v.id = e.reversal_journal_entry_id where e.id = eSales2), 'true/true/5/Wrong tax treatment');
  r := app_tests.chk(r, 'reverse.retry_refused', app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, 'Again')::text$q$, eSales2)), 'ERR: Only a posted record can be reversed');
  r := app_tests.chk(r, 'period.close_refused_while_a_record_is_unposted', app_tests.exec_as(uFin, format($q$select public.set_period_status(p.id, 'closed') from public.accounting_periods p where p.legal_entity_id = %L and %L between p.start_date and p.end_date$q$, ent, bd1)), 'ERR: 1 operational records dated in % are not posted yet. Post them before closing the period');
  perform app_tests.run_owner(format($q$update public.accounting_periods set status = 'closed' where legal_entity_id = %L and %L between start_date and end_date returning 1$q$, ent, bd1));
  r := app_tests.chk(r, 'period.closed_period_rejects_operational_posting', app_tests.p3_post(uFin, eSales2), 'ERR: The accounting period % is closed');
  perform app_tests.run_owner(format($q$update public.accounting_periods set status = 'open' where legal_entity_id = %L and status = 'closed' returning 1$q$, ent));
  perform app_tests.exec_as(uMgr, format($q$select public.request_shift_reopen(%L, 'Cash sale amount was wrong')$q$, sh2));
  r := app_tests.chk(r, 'correct.report_with_a_remaining_posted_record_still_cannot_be_reopened', app_tests.exec_as(uSup, format($q$select public.approve_shift_reopen(%L, 'Agreed')$q$, sh2)), 'ERR: The report Evening of % has been posted to the ledger. Its posting must be reversed in accounting before it can be reopened or its approval withdrawn');
  perform app_tests.run_as(uFin, format($q$select public.reverse_operational_posting(%L, 'Report is being corrected')::text$q$, eCash2));
  y := app_tests.exec_as(uSup, format($q$select public.approve_shift_reopen(%L, 'Agreed')$q$, sh2));
  r := app_tests.chk(r, 'correct.after_reversal_the_report_is_reopened_and_its_records_are_superseded', y || ' | ' || (select status || ':v' || report_version from public.shifts where id = sh2)
    || ' | ' || (select string_agg(event_type || '=' || status, ',' order by event_type) from public.pending_posting_events where source_id = sh2), 'OK | correction_requested:v2 | cash_custody=superseded,fuel_sales=superseded');
  r := app_tests.chk(r, 'correct.superseded_record_cannot_be_posted', app_tests.p3_post(uFin, eSales2), 'ERR: This record was replaced by a newer version and cannot be posted');
  r := app_tests.chk(r, 'correct.earlier_posted_report_untouched', (select status from public.shifts where id = sh1) || '/' || (select count(*)::text from public.pending_posting_events where source_id = sh1 and status = 'posted'), 'approved/3');

  -- ================= mapping change and chart of accounts =================
  acc := app_tests.must(app_tests.run_as(uFin, format($q$select public.save_account(%L, null, '6195', 'Fuel used by generators', 'expense', 'operating', 'operating_expense', true)::text$q$, ent)));
  r := app_tests.chk(r, 'chart.duplicate_code_refused', app_tests.run_as(uFin, format($q$select public.save_account(%L, null, '6195', 'Again', 'expense', 'operating', 'operating_expense', true)::text$q$, ent)), 'ERR: An account with this code already exists');
  r := app_tests.chk(r, 'chart.accountant_cannot_change_chart', app_tests.run_as(uAcc, format($q$select public.save_account(%L, null, '6196', 'Other', 'expense', 'operating', 'operating_expense', true)::text$q$, ent)), 'ERR: You do not have access to this legal entity');
  r := app_tests.chk(r, 'chart.section_must_fit_type', app_tests.run_as(uFin, format($q$select public.save_account(%L, null, '1999', 'Odd', 'asset', 'other', 'revenue', true)::text$q$, ent)), 'ERR: Choose the profit and loss section that fits this account type');
  r := app_tests.chk(r, 'chart.account_with_postings_keeps_code_and_type', app_tests.run_as(uFin, format($q$select public.save_account(%L, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '1010'), '1011', 'Cash at station', 'asset', 'cash', null, true)::text$q$, ent, ent)), 'ERR: This account has postings; its code and type can no longer be changed');
  r := app_tests.chk(r, 'chart.mapped_account_cannot_be_deactivated', app_tests.run_as(uFin, format($q$select public.save_account(%L, (select id from public.chart_of_accounts where legal_entity_id = %L and code = '6190'), '6190', 'Internal fuel use and testing', 'expense', 'operating', 'operating_expense', false)::text$q$, ent, ent)), 'ERR: This account is used by the posting rules. Map another account first');
  y := app_tests.exec_as(uFin, format($q$select public.set_account_mapping(%L, 'internal_fuel_use', null, %L)$q$, ent, acc));
  r := app_tests.chk(r, 'setup.changing_a_mapping_withdraws_the_confirmation', y || '/' || (select coalesce(mappings_confirmed_at::text, 'unconfirmed') from public.accounting_settings where legal_entity_id = ent), 'OK/unconfirmed');
  r := app_tests.chk(r, 'chart.list_shows_use_and_balance', app_tests.run_as(uView, format($q$select (a->>'balance') || '/' || (a->>'used_for') || '/' || (c->>'can_configure') from public.chart_list(%L, %L) c, jsonb_array_elements(c->'rows') a where a->>'code' = '6195'$q$, orgA, ent)), '0.00/Internal fuel use and testing/false');
  r := app_tests.chk(r, 'period.list_counts', app_tests.run_as(uAcc, format($q$select string_agg((p->>'status') || ':' || (p->>'journal_count') || ':' || (p->>'unposted'), ',') from public.period_list(%L, %L) l, jsonb_array_elements(l->'rows') p where (p->>'journal_count')::int > 0$q$, orgA, ent)), '%open:%:0%');

  -- ================= manual journals still work and stay separate =================
  x := app_tests.post(uFin, ent, today, 'P3-M1', jsonb_build_array(app_tests.ln(ent, '1100', 400000, 0), app_tests.ln(ent, '1030', 0, 400000)));
  y := app_tests.p3_bal(ent, '1030');
  x := left(x, 4) || '/' || y || '/' || left(app_tests.run_as(uFin, format($q$select public.reverse_journal((select id from public.journal_entries where legal_entity_id = %L and source_type = 'manual' and source_id = 'P3-M1'), 'Deposit not yet on the statement')::text$q$, ent)), 4);
  r := app_tests.chk(r, 'manual.journal_posted_and_reversed_as_before', (x not like '%ERR%')::text || '/' || split_part(x, '/', 2) || '/' || app_tests.p3_bal(ent, '1030'), 'true/0.00/400000.00');

  -- ================= catalogue =================
  r := app_tests.chk(r, 'catalog.rls_enabled_on_every_table', (select count(*)::text from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and not c.relrowsecurity), '0');
  r := app_tests.chk(r, 'catalog.table_count', (select count(*)::text from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'), '62');
  r := app_tests.chk(r, 'catalog.all_functions_pin_search_path', (select count(*)::text from pg_proc p where p.pronamespace = 'public'::regnamespace and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')), '0');
  r := app_tests.chk(r, 'catalog.anonymous_can_call_only_invitation_lookup', (select coalesce(string_agg(p.proname, ',' order by p.proname), '') from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')), 'get_invitation');
  r := app_tests.chk(r, 'catalog.anonymous_has_no_table_access', (select count(*)::text from information_schema.role_table_grants where grantee = 'anon' and table_schema = 'public'), '0');
  r := app_tests.chk(r, 'catalog.phase3_tables_are_read_only_for_signed_in_people', (select coalesce(string_agg(c.relname, ',' order by c.relname), '') from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
      and c.relname in ('accounting_settings', 'account_mappings', 'inventory_cost_balances', 'inventory_cost_movements', 'pending_posting_events', 'chart_of_accounts', 'accounting_periods', 'journal_entries', 'journal_lines', 'posting_events')
      and (has_table_privilege('authenticated', c.oid, 'insert') or has_table_privilege('authenticated', c.oid, 'update') or has_table_privilege('authenticated', c.oid, 'delete') or has_table_privilege('authenticated', c.oid, 'truncate'))), '');
  r := app_tests.chk(r, 'catalog.internal_posting_functions_not_callable_by_users', (select coalesce(string_agg(p.proname, ',' order by p.proname), '') from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('authenticated', p.oid, 'execute')
      and p.proname in ('post_journal', 'cost_apply', 'cost_quote', 'cost_guard', 'posting_account', 'posting_line', 'posting_block', 'posting_roles', 'accounting_settings_ensure', 'accounting_entity', 'seed_chart_phase3', 'shift_posted_guard', 'fuel_product_after_insert', 'finance_scope', 'finance_lines')), '');
  r := app_tests.chk(r, 'catalog.no_floating_point_columns', (select count(*)::text from information_schema.columns where table_schema = 'public' and data_type in ('real', 'double precision')), '0');

  -- ================= other organizations untouched =================
  r := app_tests.chk(r, 'baseline.only_fixture_journals_created', ((select count(*) from public.journal_entries) - j0)::text || '/' || (select count(*)::text from public.journal_entries where organization_id = orgA), '12/12');
  r := app_tests.chk(r, 'baseline.demo_journals', (select count(*)::text from public.journal_entries where organization_id = demo), '4223');
  r := app_tests.chk(r, 'baseline.demo_journals_balanced', (select count(*)::text from (select journal_entry_id from public.journal_lines where organization_id = demo group by 1 having sum(debit) <> sum(credit)) q), '0');
  r := app_tests.chk(r, 'baseline.demo_november_revenue', (select sum(l.credit - l.debit)::text from public.journal_lines l join public.chart_of_accounts a on a.id = l.account_id where l.organization_id = demo and a.account_type = 'revenue' and l.entry_date between '2026-11-01' and '2026-11-30'), '2438382710.00');
  r := app_tests.chk(r, 'baseline.demo_records_are_before_the_posting_start_date', (select count(*)::text || '/' || count(*) filter (where e.business_date < st.operational_posting_from)::text from public.pending_posting_events e join public.accounting_settings st on st.legal_entity_id = e.legal_entity_id where e.organization_id = demo and e.status = 'awaiting_accounting'), '6/6');
  r := app_tests.chk(r, 'baseline.no_stock_value_outside_the_fixture', (select count(*)::text from public.inventory_cost_movements where organization_id <> orgA), '0');

  select count(*) filter (where (e->>'ok')::boolean), count(*) filter (where not (e->>'ok')::boolean) into pass, fail from jsonb_array_elements(r) e;
  raise exception 'TEST_RESULTS %', jsonb_build_object('passed', pass, 'failed', fail,
    'failures', coalesce((select jsonb_agg(e) from jsonb_array_elements(r) e where not (e->>'ok')::boolean), '[]'::jsonb))::text;
end $fn$;

revoke execute on all functions in schema app_tests from public, anon, authenticated;
select app_tests.phase3_accounting();
