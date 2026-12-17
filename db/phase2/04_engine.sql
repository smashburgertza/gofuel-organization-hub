-- Phase 2 (4 of 5): GoFuel Verify — deterministic shift calculation, reconciliation runs, submission, review,
-- correction, daily station reports and the scoped operational read functions. All figures leave as exact decimal text.

create table public.reconciliation_runs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  shift_id uuid not null,
  business_date date not null,
  report_version integer not null, run_version integer not null,
  formula_version text not null,
  computed_at timestamptz not null default now(), computed_by uuid,
  result jsonb not null,
  overall_status text not null check (overall_status in ('reconciled', 'reconciled_with_approved_adjustment', 'pending_verification', 'unresolved_discrepancy', 'critical_exception')),
  is_current boolean not null default true,
  unique (shift_id, run_version), unique (station_id, id),
  foreign key (station_id, shift_id) references public.shifts (station_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create unique index reconciliation_runs_one_current on public.reconciliation_runs (shift_id) where is_current;
create index reconciliation_runs_station_date_idx on public.reconciliation_runs (station_id, business_date);

create table public.reconciliation_results (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, station_id uuid not null, run_id uuid not null,
  source text not null check (source in ('meter_sales', 'tender_allocation', 'cash', 'fiscal', 'settlement', 'fuel_stock')),
  tank_id uuid references public.tanks (id) on delete restrict,
  verification text not null check (verification in ('manager_reported', 'evidence_attached', 'independently_verified', 'hardware_sourced', 'awaiting_verification', 'inconsistent', 'unavailable')),
  status text not null check (status in ('reconciled', 'reconciled_with_approved_adjustment', 'pending_verification', 'unresolved_discrepancy', 'critical_exception', 'unavailable')),
  unit text not null check (unit in ('TZS', 'L')),
  expected numeric(20,3), actual numeric(20,3), variance numeric(20,3), tolerance numeric(20,3), denominator numeric(20,3), variance_pct numeric(12,4),
  note text,
  foreign key (station_id, run_id) references public.reconciliation_runs (station_id, id) on delete restrict
);
create index reconciliation_results_run_idx on public.reconciliation_results (run_id);
create index reconciliation_results_tank_idx on public.reconciliation_results (tank_id);
create index reconciliation_results_station_idx on public.reconciliation_results (station_id);
create trigger reconciliation_results_immutable before update or delete on public.reconciliation_results for each row execute function public.ops_immutable();

create function public.reconciliation_run_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then raise exception 'reconciliation_runs is append-only'; end if;
  if (to_jsonb(new) - 'is_current') <> (to_jsonb(old) - 'is_current') then raise exception 'A reconciliation run cannot be changed; run it again to create a new version'; end if;
  return new;
end $$;
create trigger reconciliation_runs_guard before update or delete on public.reconciliation_runs for each row execute function public.reconciliation_run_guard();

create table public.daily_station_reports (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  business_date date not null,
  version integer not null default 1,
  status text not null default 'open' check (status in ('open', 'approved')),
  shift_count integer not null, approved_shift_count integer not null, late_shift_count integer not null,
  missing jsonb not null default '[]'::jsonb,
  totals jsonb not null,
  generated_at timestamptz not null default now(), generated_by uuid,
  approved_by uuid, approved_at timestamptz,
  unique (station_id, business_date),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create trigger audit_daily_station_reports after insert or update or delete on public.daily_station_reports for each row execute function public.audit_row();

grant select on public.reconciliation_runs, public.reconciliation_results, public.daily_station_reports to authenticated;
grant all on public.reconciliation_runs, public.reconciliation_results, public.daily_station_reports to service_role;
do $$
declare t text;
begin
  foreach t in array array['reconciliation_runs','reconciliation_results','daily_station_reports'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format($p$create policy %I on public.%I for select to authenticated using (station_id in (select public.perm_any_station_ids(array['operations.view','sales.view','cash.view','assurance.view','inventory.view'])))$p$, t || '_select', t);
  end loop;
end $$;

create function public.ops_status(_variance numeric, _tolerance numeric, _multiplier numeric) returns text
language sql immutable set search_path = public as $$
  select case when abs(_variance) <= _tolerance then 'reconciled'
              when _tolerance > 0 and abs(_variance) > _tolerance * _multiplier then 'critical_exception'
              else 'unresolved_discrepancy' end
$$;

-- ============ THE CALCULATION ============
-- Rounding: litres to 3 decimals, money to 2 decimals per price segment (half away from zero), then summed.
create function public.shift_calc(_shift uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  sh public.shifts; nz record; rd public.pump_readings; prev public.pump_readings; ev public.meter_events; asg record; tk public.tanks; ph record; mv record;
  _abs_l numeric; _pct_l numeric; _abs_cash numeric; _abs_sales numeric; _mult numeric;
  _nclose int; _tclose timestamptz; _price numeric; _n int; i int; _ec int; g numeric; ns numeric; sale numeric; val numeric;
  g_tot numeric; ns_tot numeric; sale_tot numeric; val_tot numeric; segs jsonb; nozzles jsonb := '[]'::jsonb; _evtype text;
  tank_disp jsonb := '{}'::jsonb; tank_ret jsonb := '{}'::jsonb; prods jsonb := '{}'::jsonb; pk text; _left numeric; _k int; _na int; q numeric;
  tanks jsonb := '[]'::jsonb; results jsonb := '[]'::jsonb; disp numeric; ret numeric; _open_book numeric; _win numeric; _expected numeric; _var numeric; _tol numeric; _st text;
  t_gross numeric := 0; t_ns numeric := 0; t_sale numeric := 0; t_val numeric := 0; t_fvar numeric := 0;
  m jsonb; _declared numeric; _disc numeric; _net numeric; _gap numeric; _exp_cash numeric; _cash_var numeric; _elec numeric; _fgap numeric;
  _evidence boolean; _ver text; _overall text; _disc_flag boolean := false;
begin
  select * into sh from public.shifts where id = _shift;
  if not found then raise exception 'Shift not found'; end if;
  select coalesce(x.fuel_variance_abs_litres, 0), coalesce(x.fuel_variance_pct, 0), coalesce(x.cash_variance_abs, 0), coalesce(x.sales_gap_abs, 0), coalesce(x.critical_multiplier, 5)
    into _abs_l, _pct_l, _abs_cash, _abs_sales, _mult
    from (select 1) one left join public.station_settings x on x.station_id = sh.station_id;
  _evidence := exists (select 1 from public.evidence_files e where e.subject_type = 'shift' and e.subject_id = sh.id);
  _ver := case when _evidence then 'evidence_attached' else 'manager_reported' end;

  for nz in select n.id, n.code, n.rollover_modulus, n.product_id, p.code as product_code, p.name as product_name, pu.code as pump_code
              from public.shift_nozzles sn join public.nozzles n on n.id = sn.nozzle_id join public.fuel_products p on p.id = n.product_id join public.pumps pu on pu.id = n.pump_id
             where sn.shift_id = sh.id order by pu.code, n.code loop
    select count(*) filter (where kind = 'closing'), max(taken_at) filter (where kind = 'closing'), count(*) filter (where kind <> 'opening')
      into _nclose, _tclose, _n from public.pump_readings where shift_id = sh.id and nozzle_id = nz.id;
    if _nclose = 0 then raise exception 'Closing meter reading is missing for nozzle %', nz.code; end if;
    if exists (select 1 from public.pump_readings where shift_id = sh.id and nozzle_id = nz.id and kind = 'checkpoint' and taken_at > _tclose) then
      raise exception 'A checkpoint reading of nozzle % is later than its closing reading', nz.code; end if;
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

    select count(*) into _na from public.nozzle_tank_assignments x where x.nozzle_id = nz.id and x.effective_from <= _tclose and (x.effective_to is null or x.effective_to > _tclose);
    if _na = 0 then raise exception 'Nozzle % was not connected to a tank during this shift', nz.code; end if;
    _left := g_tot; _k := 0;
    for asg in select x.tank_id, x.allocation_pct from public.nozzle_tank_assignments x
                where x.nozzle_id = nz.id and x.effective_from <= _tclose and (x.effective_to is null or x.effective_to > _tclose) order by x.tank_id loop
      _k := _k + 1;
      q := case when _k = _na then _left else round(g_tot * asg.allocation_pct / 100, 3) end;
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
      'non_sale', (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from (select d.kind k, sum(d.litres)::text v from public.non_sale_dispensing d
                    where d.shift_id = sh.id and d.nozzle_id = nz.id and d.voided_at is null group by d.kind) z));
    t_gross := t_gross + g_tot; t_ns := t_ns + ns_tot; t_sale := t_sale + sale_tot; t_val := t_val + val_tot;
  end loop;
  if jsonb_array_length(nozzles) = 0 then raise exception 'This shift has no nozzles'; end if;

  -- ---------- tanks: book expectation against the physical reading; the book is never overwritten
  for tk in select t.* from public.tanks t where t.station_id = sh.station_id
              and (tank_disp ? t.id::text or tank_ret ? t.id::text or exists (select 1 from public.tank_readings r where r.shift_id = sh.id and r.tank_id = t.id and r.kind = 'closing'))
             order by t.code loop
    disp := coalesce((tank_disp->>tk.id::text)::numeric, 0); ret := coalesce((tank_ret->>tk.id::text)::numeric, 0);
    select r.volume_litres, r.taken_at, r.method, r.dip_mm, r.above_safe_capacity into ph from public.tank_readings r where r.shift_id = sh.id and r.tank_id = tk.id and r.kind = 'closing';
    if not found then raise exception 'Closing physical reading is missing for tank %', tk.code; end if;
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
    t_fvar := t_fvar + _var;
    tanks := tanks || jsonb_build_object('tank_id', tk.id, 'code', tk.code, 'product_id', tk.product_id,
      'opening_book', mv.opening_book::text, 'received', mv.received::text, 'transfer_in', mv.transfer_in::text, 'transfer_out', mv.transfer_out::text,
      'adjustments', mv.adjustments::text, 'other_movements', mv.other::text, 'gross_dispensed', disp::text, 'returned_to_tank', ret::text,
      'expected_book', _expected::text, 'physical', ph.volume_litres::text, 'physical_at', ph.taken_at, 'method', ph.method, 'dip_mm', ph.dip_mm::text,
      'above_safe_capacity', ph.above_safe_capacity, 'variance', _var::text, 'tolerance', _tol::text, 'throughput', disp::text,
      'variance_pct', case when disp > 0 then round(_var / disp * 100, 3)::text end, 'status', _st);
    results := results || jsonb_build_object('source', 'fuel_stock', 'tank_id', tk.id, 'verification', _ver, 'status', _st, 'unit', 'L', 'expected', _expected, 'actual', ph.volume_litres,
      'variance', _var, 'tolerance', _tol, 'denominator', disp, 'variance_pct', case when disp > 0 then round(_var / disp * 100, 4) end,
      'note', 'Physical closing stock minus expected book stock; percentage of litres dispensed from this tank in the shift');
  end loop;

  -- ---------- money: tender allocation, cash custody and fiscal comparison are three separate comparisons
  select coalesce(jsonb_object_agg(c.category, coalesce(s.total, 0)), '{}'::jsonb) into m
    from (select unnest(array['sale_cash','sale_mobile_money','sale_card','sale_bank_transfer','sale_credit','sale_other','sale_discount','debtor_collection_cash','prepayment_cash',
            'cash_transfer_in','cash_expense','cash_deposit','cash_transfer_out','cash_refund','debtor_collection_electronic','prepayment_electronic']) as category) c
    left join (select category, sum(amount) total from public.shift_money_records where shift_id = sh.id and voided_at is null group by category) s using (category);
  _declared := (m->>'sale_cash')::numeric + (m->>'sale_mobile_money')::numeric + (m->>'sale_card')::numeric + (m->>'sale_bank_transfer')::numeric + (m->>'sale_credit')::numeric + (m->>'sale_other')::numeric;
  _disc := (m->>'sale_discount')::numeric;
  _net := t_val - _disc;
  _gap := _declared - _net;
  _elec := (m->>'sale_mobile_money')::numeric + (m->>'sale_card')::numeric + (m->>'sale_bank_transfer')::numeric;
  if sh.counted_cash is null then raise exception 'Enter the closing cash count'; end if;
  _exp_cash := sh.opening_float + (m->>'sale_cash')::numeric + (m->>'debtor_collection_cash')::numeric + (m->>'prepayment_cash')::numeric + (m->>'cash_transfer_in')::numeric
             - (m->>'cash_expense')::numeric - (m->>'cash_deposit')::numeric - (m->>'cash_transfer_out')::numeric - (m->>'cash_refund')::numeric;
  _cash_var := sh.counted_cash - _exp_cash;

  results := results || jsonb_build_object('source', 'meter_sales', 'verification', _ver, 'status', 'reconciled', 'unit', 'TZS', 'expected', t_val, 'actual', t_val, 'variance', 0, 'tolerance', 0,
    'note', 'Expected sales from meter movement at the prices in effect; the basis for the other comparisons');
  _st := public.ops_status(_gap, _abs_sales, _mult);
  if _st <> 'reconciled' then _disc_flag := true; end if;
  results := results || jsonb_build_object('source', 'tender_allocation', 'verification', _ver, 'status', _st, 'unit', 'TZS', 'expected', _net, 'actual', _declared, 'variance', _gap, 'tolerance', _abs_sales,
    'note', 'Declared sales by payment type minus expected sales net of approved discounts');
  _st := public.ops_status(_cash_var, _abs_cash, _mult);
  if _st <> 'reconciled' then _disc_flag := true; end if;
  results := results || jsonb_build_object('source', 'cash', 'verification', _ver, 'status', _st, 'unit', 'TZS', 'expected', _exp_cash, 'actual', sh.counted_cash, 'variance', _cash_var, 'tolerance', _abs_cash,
    'note', 'Counted closing cash minus expected closing cash');
  if sh.fiscal_total is null then
    results := results || jsonb_build_object('source', 'fiscal', 'verification', 'unavailable', 'status', 'unavailable', 'unit', 'TZS', 'expected', _net,
      'note', 'No fiscal total was recorded for this shift, so no fiscal comparison was made');
  else
    _fgap := sh.fiscal_total - _net;
    _st := public.ops_status(_fgap, _abs_sales, _mult);
    if _st <> 'reconciled' then _disc_flag := true; end if;
    results := results || jsonb_build_object('source', 'fiscal', 'verification', case when _st = 'reconciled' then _ver else 'inconsistent' end, 'status', _st, 'unit', 'TZS',
      'expected', _net, 'actual', sh.fiscal_total, 'variance', _fgap, 'tolerance', _abs_sales,
      'note', 'Fiscal total entered by the station (reference ' || coalesce(sh.fiscal_reference, '-') || ') minus expected net sales; an independent comparison, never added to sales');
  end if;
  if _elec > 0 or (m->>'cash_deposit')::numeric > 0 then
    results := results || jsonb_build_object('source', 'settlement', 'verification', 'awaiting_verification', 'status', 'pending_verification', 'unit', 'TZS',
      'expected', _elec + (m->>'cash_deposit')::numeric,
      'note', 'Electronic payments and bank deposits are as reported by the station; bank and mobile money statements are not connected, so they are not independently verified');
  end if;

  select case when bool_or(e->>'status' = 'critical_exception') then 'critical_exception'
              when bool_or(e->>'status' = 'unresolved_discrepancy') then 'unresolved_discrepancy'
              when bool_or(e->>'status' in ('pending_verification', 'unavailable')) then 'pending_verification'
              else 'reconciled' end into _overall from jsonb_array_elements(results) e;

  return jsonb_build_object(
    'ok', true, 'formula_version', 'gofuel-verify-1',
    'shift', jsonb_build_object('id', sh.id, 'name', sh.name, 'business_date', sh.business_date, 'opened_at', sh.opened_at, 'report_version', sh.report_version, 'station_id', sh.station_id),
    'nozzles', nozzles,
    'products', (select coalesce(jsonb_agg(jsonb_build_object('product_id', v->>'product_id', 'code', v->>'code', 'name', v->>'name', 'gross_litres', v->>'gross',
                   'non_sale_litres', v->>'non_sale', 'saleable_litres', v->>'saleable', 'expected_sales', v->>'value') order by v->>'code'), '[]'::jsonb) from jsonb_each(prods) as x(k, v)),
    'tanks', tanks,
    'money', (select jsonb_object_agg(k, (v #>> '{}')::numeric(20,2)::text) from jsonb_each(m) as x(k, v)) || jsonb_build_object(
      'opening_float', sh.opening_float::text, 'declared_sales', _declared::numeric(20,2)::text, 'discounts', _disc::numeric(20,2)::text, 'expected_net_sales', _net::numeric(20,2)::text,
      'sales_gap', _gap::numeric(20,2)::text, 'electronic_total', _elec::numeric(20,2)::text, 'expected_cash', _exp_cash::numeric(20,2)::text, 'counted_cash', sh.counted_cash::text,
      'cash_variance', _cash_var::numeric(20,2)::text, 'fiscal_total', sh.fiscal_total::text, 'fiscal_gap', _fgap::numeric(20,2)::text, 'fiscal_reference', sh.fiscal_reference),
    'totals', jsonb_build_object('gross_litres', t_gross::numeric(20,3)::text, 'non_sale_litres', t_ns::numeric(20,3)::text, 'saleable_litres', t_sale::numeric(20,3)::text,
      'expected_sales', t_val::numeric(20,2)::text, 'declared_sales', _declared::numeric(20,2)::text, 'sales_gap', _gap::numeric(20,2)::text,
      'expected_cash', _exp_cash::numeric(20,2)::text, 'counted_cash', sh.counted_cash::text, 'cash_variance', _cash_var::numeric(20,2)::text, 'fuel_variance_litres', t_fvar::numeric(20,3)::text),
    'tolerances', jsonb_build_object('fuel_abs_litres', _abs_l::text, 'fuel_pct_of_throughput', _pct_l::text, 'cash_abs', _abs_cash::text, 'sales_abs', _abs_sales::text, 'critical_multiplier', _mult::text),
    'results', (select jsonb_agg(e || jsonb_build_object('expected', (e->>'expected'), 'actual', (e->>'actual'), 'variance', (e->>'variance'), 'tolerance', (e->>'tolerance'),
                  'denominator', (e->>'denominator'), 'variance_pct', (e->>'variance_pct'))) from jsonb_array_elements(results) e),
    'overall_status', _overall, 'has_discrepancy', _disc_flag);
end $$;

-- What the wizard shows before submission: the calculation, or the one thing still missing.
create function public.shift_preview(_shift uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sh public.shifts; s public.stations;
begin
  select * into sh from public.shifts where id = _shift;
  s := public.ops_station(sh.station_id, array['operations.view', 'sales.view', 'cash.view', 'assurance.view']);
  begin
    return public.shift_calc(sh.id);
  exception when raise_exception then
    return jsonb_build_object('ok', false, 'problem', sqlerrm);
  end;
end $$;

-- ============ RUNS, SUBMISSION, REVIEW ============
create function public.ops_write_run(_sh public.shifts, _calc jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare _run uuid; s public.stations; e jsonb; _sev text; _key text; tkcode text;
begin
  select * into s from public.stations where id = _sh.station_id;
  update public.reconciliation_runs set is_current = false where shift_id = _sh.id and is_current;
  insert into public.reconciliation_runs (organization_id, legal_entity_id, station_id, shift_id, business_date, report_version, run_version, formula_version, computed_by, result, overall_status)
  values (_sh.organization_id, _sh.legal_entity_id, _sh.station_id, _sh.id, _sh.business_date, _sh.report_version,
          coalesce((select max(run_version) from public.reconciliation_runs where shift_id = _sh.id), 0) + 1, _calc->>'formula_version', public.ops_actor(), _calc, _calc->>'overall_status')
  returning id into _run;
  insert into public.reconciliation_results (organization_id, station_id, run_id, source, tank_id, verification, status, unit, expected, actual, variance, tolerance, denominator, variance_pct, note)
  select _sh.organization_id, _sh.station_id, _run, x->>'source', (x->>'tank_id')::uuid, x->>'verification', x->>'status', x->>'unit', (x->>'expected')::numeric, (x->>'actual')::numeric,
         (x->>'variance')::numeric, (x->>'tolerance')::numeric, (x->>'denominator')::numeric, (x->>'variance_pct')::numeric, x->>'note'
    from jsonb_array_elements(_calc->'results') x;
  -- one case per shift, type and tank; retries and re-runs update the same case
  for e in select * from jsonb_array_elements(_calc->'results') loop
    if e->>'status' in ('unresolved_discrepancy', 'critical_exception') then
      _sev := case when e->>'status' = 'critical_exception' then 'critical' else 'high' end;
      if e->>'source' = 'fuel_stock' then
        select code into tkcode from public.tanks where id = (e->>'tank_id')::uuid;
        perform public.ops_open_case(s, 'fuel_variance', _sev, 'shift', _sh.id, _sh.id::text || ':tank:' || (e->>'tank_id'),
          'Fuel variance in tank ' || tkcode || ' — ' || _sh.name || ' ' || _sh.business_date::text,
          'Physical closing stock is ' || (e->>'actual') || ' L against ' || (e->>'expected') || ' L expected by the book (' || (e->>'variance') || ' L, tolerance ' || (e->>'tolerance')
            || ' L). This is a difference to explain, not a conclusion: check readings, calibration, deliveries, timing and temperature before anything else. If a leak is suspected, report it as a safety incident.',
          null, (e->>'variance')::numeric);
      elsif e->>'source' = 'cash' then
        perform public.ops_open_case(s, 'cash_variance', _sev, 'shift', _sh.id, _sh.id::text,
          'Cash variance — ' || _sh.name || ' ' || _sh.business_date::text,
          'Counted cash is ' || (e->>'actual') || ' against ' || (e->>'expected') || ' expected (' || (e->>'variance') || ', tolerance ' || (e->>'tolerance') || '). Review the cash records, deposits and expenses of the shift.',
          (e->>'variance')::numeric, null);
      elsif e->>'source' = 'tender_allocation' then
        perform public.ops_open_case(s, 'sales_gap', _sev, 'shift', _sh.id, _sh.id::text,
          'Sales allocation gap — ' || _sh.name || ' ' || _sh.business_date::text,
          'Sales declared by payment type total ' || (e->>'actual') || ' against ' || (e->>'expected') || ' expected from the meters (' || (e->>'variance') || ', tolerance ' || (e->>'tolerance') || ').',
          (e->>'variance')::numeric, null);
      elsif e->>'source' = 'fiscal' then
        perform public.ops_open_case(s, 'fiscal_mismatch', _sev, 'shift', _sh.id, _sh.id::text,
          'Fiscal total differs — ' || _sh.name || ' ' || _sh.business_date::text,
          'The fiscal total entered is ' || (e->>'actual') || ' against ' || (e->>'expected') || ' expected from the meters (' || (e->>'variance') || ').',
          (e->>'variance')::numeric, null);
      end if;
    end if;
  end loop;
  return _run;
end $$;

create function public.shift_submit(_shift uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations; calc jsonb; _run uuid; _closed timestamptz; e jsonb; tz text; _start time; _late_h int; r record; _ver text;
begin
  select * into sh from public.shifts where id = _shift for update;
  s := public.ops_station(sh.station_id, array['operations.submit']);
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

-- Sends a report back for correction: signed reversal of its stock movements, queued accounting events superseded,
-- a new report version, and later shifts flagged for re-reconciliation.
create function public.ops_reopen(_sh public.shifts, _reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.ops_reverse_source('shift', _sh.id, 'v' || _sh.report_version || ':', 'Report sent back for correction: ' || _reason);
  update public.pending_posting_events set status = 'superseded', superseded_at = now(), superseded_reason = _reason
   where source_type = 'shift' and source_id = _sh.id and status = 'awaiting_accounting';
  update public.shifts set status = 'correction_requested', report_version = report_version + 1, approved_at = null where id = _sh.id;
  update public.shift_nozzles sn set is_active = true where sn.shift_id = _sh.id
     and not exists (select 1 from public.shift_nozzles o join public.shifts x on x.id = o.shift_id where o.nozzle_id = sn.nozzle_id and x.id <> _sh.id and x.opened_at > _sh.opened_at);
  update public.shifts set needs_rereconciliation = true where station_id = _sh.station_id and opened_at > _sh.opened_at and status in ('submitted', 'under_review', 'approved');
  perform public.ops_history(_sh, 'correction_requested', _reason);
end $$;

create function public.shift_begin_review(_shift uuid) returns void
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations; a uuid := public.ops_actor();
begin
  select * into sh from public.shifts where id = _shift for update;
  s := public.ops_station(sh.station_id, array['operations.approve']);
  if sh.status <> 'submitted' then raise exception 'Only a submitted report can be taken for review'; end if;
  if sh.submitted_by = a then raise exception 'You cannot review a report you submitted'; end if;
  update public.shifts set status = 'under_review', reviewed_by = a, reviewed_at = now() where id = sh.id;
  perform public.ops_history(sh, 'under_review');
end $$;

create function public.shift_review(_shift uuid, _decision text, _reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations; a uuid := public.ops_actor(); run public.reconciliation_runs; ref text;
begin
  select * into sh from public.shifts where id = _shift for update;
  s := public.ops_station(sh.station_id, array['operations.approve']);
  if sh.status not in ('submitted', 'under_review') then raise exception 'Only a submitted report can be reviewed'; end if;
  if sh.submitted_by = a then raise exception 'You cannot review a report you submitted'; end if;
  if _decision = 'approve' then
    if sh.needs_rereconciliation then raise exception 'An earlier shift was corrected; reconcile this report again before approving it'; end if;
    select * into run from public.reconciliation_runs where shift_id = sh.id and is_current;
    if run.overall_status in ('unresolved_discrepancy', 'critical_exception') and nullif(btrim(_reason), '') is null then
      raise exception 'This report has unresolved discrepancies; give your reason for approving it'; end if;
    update public.shifts set status = 'approved', approved_at = now(), reviewed_by = a, reviewed_at = now() where id = sh.id;
    perform public.ops_history(sh, 'approved', _reason);
    insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
    values (sh.organization_id, sh.legal_entity_id, sh.station_id, 'shift', sh.id, 'approved', a, nullif(btrim(_reason), ''));
    -- operationally approved, awaiting accounting: stable references Phase 3 will consume exactly once
    ref := 'shift:' || sh.id::text || ':v' || sh.report_version;
    perform public.ops_outbox(s, 'fuel_sales', 'shift', sh.id, ref || ':fuel_sales', sh.business_date,
      jsonb_build_object('reconciliation_run_id', run.id, 'products', run.result->'products', 'tenders', run.result->'money', 'totals', run.result->'totals',
        'note', 'Operational figures. Revenue, tax and cost of sales are recognised only when Phase 3 posting templates and costing are approved.'));
    perform public.ops_outbox(s, 'cash_custody', 'shift', sh.id, ref || ':cash_custody', sh.business_date,
      jsonb_build_object('reconciliation_run_id', run.id, 'money', run.result->'money'));
    if (run.result->'totals'->>'non_sale_litres')::numeric > 0 then
      perform public.ops_outbox(s, 'non_sale_dispensing', 'shift', sh.id, ref || ':non_sale_dispensing', sh.business_date,
        jsonb_build_object('reconciliation_run_id', run.id, 'nozzles', run.result->'nozzles'));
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

create function public.request_shift_reopen(_shift uuid, _reason text) returns void
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations;
begin
  select * into sh from public.shifts where id = _shift for update;
  s := public.ops_station(sh.station_id, array['operations.submit', 'operations.approve']);
  if sh.status = 'locked' then raise exception 'A locked report cannot be reopened; record an approved adjustment instead'; end if;
  if sh.status <> 'approved' then raise exception 'Only an approved report needs a reopening request'; end if;
  if nullif(btrim(_reason), '') is null then raise exception 'Give the reason for the correction'; end if;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
  values (sh.organization_id, sh.legal_entity_id, sh.station_id, 'shift', sh.id, 'reopen_requested', public.ops_actor(), btrim(_reason));
end $$;

create function public.approve_shift_reopen(_shift uuid, _reason text) returns void
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations; a uuid := public.ops_actor(); req public.approvals;
begin
  select * into sh from public.shifts where id = _shift for update;
  s := public.ops_station(sh.station_id, array['operations.approve']);
  if sh.status = 'locked' then raise exception 'A locked report cannot be reopened; record an approved adjustment instead'; end if;
  if sh.status <> 'approved' then raise exception 'Only an approved report can be reopened'; end if;
  select * into req from public.approvals x where x.subject_type = 'shift' and x.subject_id = sh.id and x.action = 'reopen_requested' and x.created_at > sh.approved_at order by x.created_at desc limit 1;
  if not found then raise exception 'There is no reopening request for this report'; end if;
  if req.actor_id = a then raise exception 'You cannot approve your own reopening request'; end if;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id, reason)
  values (sh.organization_id, sh.legal_entity_id, sh.station_id, 'shift', sh.id, 'reopened', a, coalesce(nullif(btrim(_reason), ''), req.reason));
  perform public.ops_reopen(sh, req.reason);
end $$;

-- A new reconciliation version for a handed-in report, after an earlier shift was corrected. Stock is not posted again.
create function public.shift_rereconcile(_shift uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare sh public.shifts; s public.stations; _run uuid;
begin
  select * into sh from public.shifts where id = _shift for update;
  s := public.ops_station(sh.station_id, array['operations.submit', 'operations.approve']);
  if sh.status not in ('submitted', 'under_review', 'approved') then raise exception 'Only a submitted or approved report can be reconciled again'; end if;
  _run := public.ops_write_run(sh, public.shift_calc(sh.id));
  update public.shifts set needs_rereconciliation = false where id = sh.id;
  return _run;
end $$;

-- ============ DAILY STATION REPORT ============
create function public.daily_report_refresh(_station uuid, _date date) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; _out uuid; _tot jsonb; _missing jsonb; _n int; _appr int; _late int;
begin
  s := public.ops_station(_station, array['operations.submit', 'operations.approve']);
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
           'cash_variance', coalesce(sum((r.result->'totals'->>'cash_variance')::numeric), 0)::numeric(20,2)::text,
           'cash_deposits', coalesce(sum((r.result->'money'->>'cash_deposit')::numeric), 0)::numeric(20,2)::text,
           'cash_expenses', coalesce(sum((r.result->'money'->>'cash_expense')::numeric), 0)::numeric(20,2)::text,
           'credit_sales', coalesce(sum((r.result->'money'->>'sale_credit')::numeric), 0)::numeric(20,2)::text,
           'electronic_sales', coalesce(sum((r.result->'money'->>'electronic_total')::numeric), 0)::numeric(20,2)::text,
           'cash_sales', coalesce(sum((r.result->'money'->>'sale_cash')::numeric), 0)::numeric(20,2)::text,
           'worst_status', case when bool_or(r.overall_status = 'critical_exception') then 'critical_exception' when bool_or(r.overall_status = 'unresolved_discrepancy') then 'unresolved_discrepancy'
                                when bool_or(r.overall_status = 'pending_verification') then 'pending_verification' when count(*) > 0 then 'reconciled' end,
           'last_submitted_at', max(sh.submitted_at))
    into _n, _appr, _late, _tot
    from public.shifts sh join public.reconciliation_runs r on r.shift_id = sh.id and r.is_current
   where sh.station_id = s.id and sh.business_date = _date and sh.status in ('submitted', 'under_review', 'approved', 'locked');
  select coalesce(jsonb_agg(x), '[]'::jsonb) into _missing from (
    select jsonb_build_object('kind', 'no_report', 'name', t.name) x from public.shift_templates t
     where t.station_id = s.id and t.is_active and not exists (select 1 from public.shifts sh where sh.station_id = s.id and sh.business_date = _date and (sh.template_id = t.id or lower(sh.name) = lower(t.name)))
    union all
    select jsonb_build_object('kind', 'not_submitted', 'name', sh.name, 'status', sh.status, 'shift_id', sh.id) from public.shifts sh
     where sh.station_id = s.id and sh.business_date = _date and sh.status in ('open', 'closing', 'correction_requested')) q;
  insert into public.daily_station_reports (organization_id, legal_entity_id, station_id, business_date, shift_count, approved_shift_count, late_shift_count, missing, totals, generated_by)
  values (s.organization_id, s.legal_entity_id, s.id, _date, _n, _appr, _late, _missing, _tot, public.ops_actor())
  on conflict (station_id, business_date) do update set version = public.daily_station_reports.version + 1, shift_count = excluded.shift_count, approved_shift_count = excluded.approved_shift_count,
    late_shift_count = excluded.late_shift_count, missing = excluded.missing, totals = excluded.totals, generated_at = now(), generated_by = excluded.generated_by
  returning id into _out;
  return _out;
end $$;

create function public.daily_report_approve(_station uuid, _date date) returns void
language plpgsql security definer set search_path = public as $$
declare s public.stations; d public.daily_station_reports; a uuid := public.ops_actor(); sh public.shifts;
begin
  s := public.ops_station(_station, array['operations.approve']);
  perform public.daily_report_refresh(_station, _date);
  select * into d from public.daily_station_reports where station_id = s.id and business_date = _date for update;
  if d.shift_count = 0 then raise exception 'There are no submitted shifts for this day'; end if;
  if jsonb_array_length(d.missing) > 0 then raise exception 'Some shifts of this day are missing or not submitted'; end if;
  if d.approved_shift_count <> d.shift_count then raise exception 'Every shift of the day must be approved first'; end if;
  if exists (select 1 from public.shifts x where x.station_id = s.id and x.business_date = _date and x.submitted_by = a) then
    raise exception 'You cannot approve a daily report that contains a shift you submitted'; end if;
  update public.daily_station_reports set status = 'approved', approved_by = a, approved_at = now() where id = d.id;
  for sh in select * from public.shifts x where x.station_id = s.id and x.business_date = _date and x.status = 'approved' loop
    update public.shifts set status = 'locked' where id = sh.id;
    perform public.ops_history(sh, 'locked', 'Daily report approved');
  end loop;
  insert into public.approvals (organization_id, legal_entity_id, station_id, subject_type, subject_id, action, actor_id)
  values (s.organization_id, s.legal_entity_id, s.id, 'daily_report', d.id, 'approved', a);
end $$;

-- ============ SCOPED READ FUNCTIONS ============
create function public.ops_scope(_org uuid, _perms text[], _entity uuid, _station uuid) returns uuid[]
language plpgsql stable security definer set search_path = public as $$
declare ids uuid[];
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if _org is null or _org not in (select public.user_org_ids()) then raise exception 'You do not have access to this organization'; end if;
  perform public.assert_scope(_org, _entity, _station);
  select coalesce(array_agg(s.id), '{}') into ids from public.stations s
   where s.organization_id = _org and s.id in (select public.perm_any_station_ids(_perms))
     and (_entity is null or s.legal_entity_id = _entity) and (_station is null or s.id = _station);
  if cardinality(ids) = 0 then
    if _station is not null then raise exception 'You do not have access to this station'; end if;
    raise exception 'You do not have access to this information';
  end if;
  return ids;
end $$;

create function public.fuel_overview(_org uuid, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ids uuid[];
begin
  ids := public.ops_scope(_org, array['operations.view', 'inventory.view', 'pumps.view'], _entity, _station);
  return jsonb_build_object(
    'tanks', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'station_id', t.station_id, 'station_code', s.code, 'station_name', s.name, 'code', t.code, 'name', t.name,
        'product_id', t.product_id, 'product_code', p.code, 'product_name', p.name, 'capacity_litres', t.capacity_litres::text, 'safe_capacity_litres', t.safe_capacity_litres::text,
        'min_reserve_litres', t.min_reserve_litres::text, 'measurement_method', t.measurement_method, 'status', t.status,
        'book_litres', coalesce(b.quantity, 0)::text, 'has_movements', coalesce(b.movement_count, 0) > 0, 'below_reserve', coalesce(b.quantity, 0) < t.min_reserve_litres,
        'ullage_litres', (t.safe_capacity_litres - coalesce(b.quantity, 0))::text,
        'last_physical', (select jsonb_build_object('volume_litres', r.volume_litres::text, 'taken_at', r.taken_at, 'kind', r.kind, 'provenance', r.provenance, 'method', r.method)
                            from public.tank_readings r where r.tank_id = t.id order by r.taken_at desc limit 1),
        'last_variance', (select jsonb_build_object('variance', rr.variance::numeric(20,3)::text, 'status', rr.status, 'business_date', run.business_date)
                            from public.reconciliation_results rr join public.reconciliation_runs run on run.id = rr.run_id
                           where rr.tank_id = t.id and rr.source = 'fuel_stock' and run.is_current order by run.business_date desc, run.computed_at desc limit 1),
        'chart', (select jsonb_build_object('id', c.id, 'version', c.version, 'points', (select count(*) from public.tank_calibration_points x where x.chart_id = c.id))
                    from public.tank_calibration_charts c where c.tank_id = t.id and c.status = 'approved'),
        'draft_charts', (select count(*) from public.tank_calibration_charts c where c.tank_id = t.id and c.status = 'draft'),
        'nozzles', (select coalesce(jsonb_agg(n.code order by n.code), '[]'::jsonb) from public.nozzle_tank_assignments a join public.nozzles n on n.id = a.nozzle_id where a.tank_id = t.id and a.effective_to is null)
      ) order by s.code, t.code), '[]'::jsonb)
      from public.tanks t join public.stations s on s.id = t.station_id join public.fuel_products p on p.id = t.product_id
      left join public.tank_book_balances b on b.tank_id = t.id where t.station_id = any(ids)),
    'nozzles', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'station_id', n.station_id, 'station_code', s.code, 'pump_id', n.pump_id, 'pump_code', pu.code, 'code', n.code,
        'product_id', n.product_id, 'product_code', p.code, 'product_name', p.name, 'meter_identifier', n.meter_identifier, 'meter_decimals', n.meter_decimals,
        'rollover_modulus', n.rollover_modulus::text, 'status', n.status,
        'current_reading', cr.reading::text, 'reading_source', cr.source, 'reading_at', cr.at,
        'price', (select jsonb_build_object('id', fp.id, 'price_per_litre', fp.price_per_litre::text, 'effective_from', fp.effective_from, 'compliance_status', fp.compliance_status)
                    from public.fuel_prices fp where fp.station_id = n.station_id and fp.product_id = n.product_id and fp.effective_from <= now() and (fp.effective_to is null or fp.effective_to > now())),
        'tanks', (select coalesce(jsonb_agg(jsonb_build_object('tank_id', a.tank_id, 'code', t.code, 'allocation_pct', a.allocation_pct::text) order by t.code), '[]'::jsonb)
                    from public.nozzle_tank_assignments a join public.tanks t on t.id = a.tank_id where a.nozzle_id = n.id and a.effective_to is null),
        'open_shift_id', (select sn.shift_id from public.shift_nozzles sn where sn.nozzle_id = n.id and sn.is_active)
      ) order by s.code, pu.code, n.code), '[]'::jsonb)
      from public.nozzles n join public.stations s on s.id = n.station_id join public.pumps pu on pu.id = n.pump_id join public.fuel_products p on p.id = n.product_id
      left join lateral public.nozzle_current_reading(n.id) cr on true where n.station_id = any(ids)),
    'products', (select coalesce(jsonb_agg(x order by x->>'product_code'), '[]'::jsonb) from (
        select jsonb_build_object('product_id', p.id, 'product_code', p.code, 'product_name', p.name, 'tank_count', count(*), 'book_litres', sum(coalesce(b.quantity, 0))::numeric(20,3)::text,
                 'capacity_litres', sum(t.capacity_litres)::numeric(20,3)::text, 'safe_capacity_litres', sum(t.safe_capacity_litres)::numeric(20,3)::text) x
          from public.tanks t join public.fuel_products p on p.id = t.product_id left join public.tank_book_balances b on b.tank_id = t.id
         where t.station_id = any(ids) and t.status = 'active' group by p.id, p.code, p.name) q),
    'in_transit', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
        select jsonb_build_object('product_code', p.code, 'product_name', p.name, 'litres', sum(x.dispatched_litres - x.received_litres)::numeric(20,3)::text, 'transfers', count(*)) x
          from public.stock_transfers x join public.fuel_products p on p.id = x.product_id
         where x.status = 'in_transit' and (x.station_id = any(ids) or x.to_station_id = any(ids)) group by p.code, p.name) q),
    'valuation', 'Stock value is not shown: costing is part of Phase 3 and no cost is guessed.');
end $$;

create function public.ops_dashboard(_org uuid, _from date, _to date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ids uuid[];
begin
  ids := public.ops_scope(_org, array['operations.view'], _entity, _station);
  if _from is null or _to is null or _to < _from then raise exception 'Choose a valid date range'; end if;
  return (
    with runs as (
      select r.*, sh.status as shift_status, sh.submitted_at, sh.is_late, sh.needs_rereconciliation
        from public.reconciliation_runs r join public.shifts sh on sh.id = r.shift_id
       where r.is_current and r.station_id = any(ids) and r.business_date between _from and _to and sh.status in ('submitted', 'under_review', 'approved', 'locked')),
    sh as (select * from public.shifts x where x.station_id = any(ids) and x.business_date between _from and _to),
    cs as (select * from public.discrepancy_cases c where c.station_id = any(ids) and c.status <> 'closed')
    select jsonb_build_object(
      'scope', jsonb_build_object('from', _from, 'to', _to, 'station_count', cardinality(ids), 'entity_id', _entity, 'station_id', _station),
      'totals', (select jsonb_build_object(
          'gross_litres', coalesce(sum((result->'totals'->>'gross_litres')::numeric), 0)::numeric(20,3)::text,
          'non_sale_litres', coalesce(sum((result->'totals'->>'non_sale_litres')::numeric), 0)::numeric(20,3)::text,
          'saleable_litres', coalesce(sum((result->'totals'->>'saleable_litres')::numeric), 0)::numeric(20,3)::text,
          'expected_sales', coalesce(sum((result->'totals'->>'expected_sales')::numeric), 0)::numeric(20,2)::text,
          'declared_sales', coalesce(sum((result->'totals'->>'declared_sales')::numeric), 0)::numeric(20,2)::text,
          'sales_gap', coalesce(sum((result->'totals'->>'sales_gap')::numeric), 0)::numeric(20,2)::text,
          'cash_variance', coalesce(sum((result->'totals'->>'cash_variance')::numeric), 0)::numeric(20,2)::text,
          'fuel_variance_litres', coalesce(sum((result->'totals'->>'fuel_variance_litres')::numeric), 0)::numeric(20,3)::text,
          'reports_in_figures', count(*), 'last_submitted_at', max(submitted_at)) from runs),
      'shifts', (select jsonb_build_object('total', count(*), 'open', count(*) filter (where status in ('open', 'closing')), 'correction_requested', count(*) filter (where status = 'correction_requested'),
          'submitted', count(*) filter (where status in ('submitted', 'under_review')), 'approved', count(*) filter (where status in ('approved', 'locked')),
          'late', count(*) filter (where is_late), 'needs_rereconciliation', count(*) filter (where needs_rereconciliation)) from sh),
      'statuses', (select coalesce(jsonb_object_agg(overall_status, n), '{}'::jsonb) from (select overall_status, count(*) n from runs group by 1) q),
      'cases', (select jsonb_build_object('open', count(*), 'critical', count(*) filter (where severity = 'critical'), 'overdue', count(*) filter (where response_due_at < now())) from cs),
      'awaiting_accounting', (select count(*) from public.pending_posting_events e where e.station_id = any(ids) and e.status = 'awaiting_accounting' and e.business_date between _from and _to),
      'tenders', (select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from (
          select kv.key k, sum((kv.value)::numeric)::numeric(20,2)::text v from runs, jsonb_each_text(runs.result->'money') kv
           where kv.key like 'sale_%' or kv.key like 'cash_%' or kv.key like 'debtor_%' or kv.key like 'prepayment_%' or kv.key in ('electronic_total', 'declared_sales', 'discounts', 'expected_net_sales')
           group by kv.key) q),
      'fiscal', (select jsonb_build_object('reports_with_fiscal', count(*) filter (where result->'money'->>'fiscal_total' is not null),
          'reports_without_fiscal', count(*) filter (where result->'money'->>'fiscal_total' is null),
          'fiscal_total', sum((result->'money'->>'fiscal_total')::numeric)::numeric(20,2)::text,
          'expected_for_those', sum((result->'money'->>'expected_net_sales')::numeric) filter (where result->'money'->>'fiscal_total' is not null)::numeric(20,2)::text,
          'gap', sum((result->'money'->>'fiscal_gap')::numeric)::numeric(20,2)::text) from runs),
      'products', (select coalesce(jsonb_agg(x order by x->>'code'), '[]'::jsonb) from (
          select jsonb_build_object('product_id', p->>'product_id', 'code', p->>'code', 'name', p->>'name',
                   'gross_litres', sum((p->>'gross_litres')::numeric)::numeric(20,3)::text, 'saleable_litres', sum((p->>'saleable_litres')::numeric)::numeric(20,3)::text,
                   'non_sale_litres', sum((p->>'non_sale_litres')::numeric)::numeric(20,3)::text, 'expected_sales', sum((p->>'expected_sales')::numeric)::numeric(20,2)::text) x
            from runs, jsonb_array_elements(runs.result->'products') p group by p->>'product_id', p->>'code', p->>'name') q),
      'nozzles', (select coalesce(jsonb_agg(x order by x->>'station_code', x->>'pump_code', x->>'code'), '[]'::jsonb) from (
          select jsonb_build_object('nozzle_id', n->>'nozzle_id', 'code', n->>'code', 'pump_code', n->>'pump_code', 'product_code', n->>'product_code', 'station_code', s.code,
                   'gross_litres', sum((n->>'gross_litres')::numeric)::numeric(20,3)::text, 'saleable_litres', sum((n->>'saleable_litres')::numeric)::numeric(20,3)::text,
                   'expected_sales', sum((n->>'expected_sales')::numeric)::numeric(20,2)::text, 'reports', count(*)) x
            from runs join public.stations s on s.id = runs.station_id, jsonb_array_elements(runs.result->'nozzles') n
           group by n->>'nozzle_id', n->>'code', n->>'pump_code', n->>'product_code', s.code) q),
      'stations', (select coalesce(jsonb_agg(x order by x->>'code'), '[]'::jsonb) from (
          select jsonb_build_object('station_id', s.id, 'code', s.code, 'name', s.name,
                   'saleable_litres', coalesce(sum((r.result->'totals'->>'saleable_litres')::numeric), 0)::numeric(20,3)::text,
                   'expected_sales', coalesce(sum((r.result->'totals'->>'expected_sales')::numeric), 0)::numeric(20,2)::text,
                   'declared_sales', coalesce(sum((r.result->'totals'->>'declared_sales')::numeric), 0)::numeric(20,2)::text,
                   'sales_gap', coalesce(sum((r.result->'totals'->>'sales_gap')::numeric), 0)::numeric(20,2)::text,
                   'cash_variance', coalesce(sum((r.result->'totals'->>'cash_variance')::numeric), 0)::numeric(20,2)::text,
                   'fuel_variance_litres', coalesce(sum((r.result->'totals'->>'fuel_variance_litres')::numeric), 0)::numeric(20,3)::text,
                   'reports', count(r.id), 'last_submitted_at', max(r.submitted_at),
                   'open_shifts', (select count(*) from sh where sh.station_id = s.id and sh.status in ('open', 'closing', 'correction_requested')),
                   'awaiting_review', (select count(*) from sh where sh.station_id = s.id and sh.status in ('submitted', 'under_review')),
                   'open_cases', (select count(*) from cs where cs.station_id = s.id)) x
            from public.stations s left join runs r on r.station_id = s.id where s.id = any(ids) group by s.id, s.code, s.name) q),
      'daily', (select coalesce(jsonb_agg(x order by x->>'date'), '[]'::jsonb) from (
          select jsonb_build_object('date', business_date, 'saleable_litres', sum((result->'totals'->>'saleable_litres')::numeric)::numeric(20,3)::text,
                   'expected_sales', sum((result->'totals'->>'expected_sales')::numeric)::numeric(20,2)::text, 'reports', count(*)) x from runs group by business_date) q),
      'basis', 'Operational figures from submitted and approved shift reports. They are not posted to the financial ledger; accounting recognition starts in Phase 3.'));
end $$;

-- Variance is the gap between the physical reading and the book at a moment. The change over a window is today's gap
-- minus the gap at the start of the window; the percentage divides that change by the litres dispensed from the tank in the window.
create function public.tank_variance_analysis(_org uuid, _as_of date, _entity uuid default null, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ids uuid[];
begin
  ids := public.ops_scope(_org, array['inventory.view', 'operations.view'], _entity, _station);
  return (select coalesce(jsonb_agg(x order by x->>'station_code', x->>'code'), '[]'::jsonb) from (
    select jsonb_build_object('tank_id', t.id, 'code', t.code, 'station_code', s.code, 'product_code', p.code,
      'as_of', _as_of, 'gap_now', lv.v0::numeric(20,3)::text, 'gap_date', lv.d0,
      'windows', (select jsonb_agg(jsonb_build_object('days', w.days,
          'change_litres', case when lv.v0 is not null then (lv.v0 - coalesce(w.v_then, 0))::numeric(20,3)::text end,
          'baseline', case when w.v_then is null then 'first reading in the period' else 'gap ' || w.days || ' day(s) earlier' end,
          'throughput_litres', w.thr::numeric(20,3)::text,
          'pct_of_throughput', case when lv.v0 is not null and w.thr > 0 then round((lv.v0 - coalesce(w.v_then, 0)) / w.thr * 100, 3)::text end) order by w.days)
        from (select d.days,
                (select rr.variance from public.reconciliation_results rr join public.reconciliation_runs run on run.id = rr.run_id
                  where rr.tank_id = t.id and rr.source = 'fuel_stock' and run.is_current and run.business_date <= _as_of - d.days order by run.business_date desc, run.computed_at desc limit 1) v_then,
                (select coalesce(-sum(m.quantity), 0) from public.stock_movements m left join public.stock_movements o on o.id = m.reverses_movement_id
                  where m.tank_id = t.id and m.business_date > _as_of - d.days and m.business_date <= _as_of and (m.movement_type = 'dispensing' or o.movement_type = 'dispensing')) thr
              from (values (1), (7), (30)) d(days)) w)) x
      from public.tanks t join public.stations s on s.id = t.station_id join public.fuel_products p on p.id = t.product_id
      left join lateral (select rr.variance v0, run.business_date d0 from public.reconciliation_results rr join public.reconciliation_runs run on run.id = rr.run_id
                          where rr.tank_id = t.id and rr.source = 'fuel_stock' and run.is_current and run.business_date <= _as_of order by run.business_date desc, run.computed_at desc limit 1) lv on true
     where t.station_id = any(ids)) q);
end $$;

-- ============ PRIVILEGES ============
revoke execute on function public.reconciliation_run_guard(), public.ops_status(numeric, numeric, numeric), public.shift_calc(uuid), public.shift_preview(uuid),
  public.ops_write_run(public.shifts, jsonb), public.shift_submit(uuid), public.ops_reopen(public.shifts, text), public.shift_begin_review(uuid), public.shift_review(uuid, text, text),
  public.request_shift_reopen(uuid, text), public.approve_shift_reopen(uuid, text), public.shift_rereconcile(uuid), public.daily_report_refresh(uuid, date), public.daily_report_approve(uuid, date),
  public.ops_scope(uuid, text[], uuid, uuid), public.fuel_overview(uuid, uuid, uuid), public.ops_dashboard(uuid, date, date, uuid, uuid), public.tank_variance_analysis(uuid, date, uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.shift_preview(uuid), public.shift_submit(uuid), public.shift_begin_review(uuid), public.shift_review(uuid, text, text),
  public.request_shift_reopen(uuid, text), public.approve_shift_reopen(uuid, text), public.shift_rereconcile(uuid), public.daily_report_refresh(uuid, date), public.daily_report_approve(uuid, date),
  public.fuel_overview(uuid, uuid, uuid), public.ops_dashboard(uuid, date, date, uuid, uuid), public.tank_variance_analysis(uuid, date, uuid, uuid) to authenticated, service_role;

-- ============ INDEXES FOR FOREIGN KEYS ADDED IN PHASE 2 ============
do $$
declare r record; i int := 0;
begin
  for r in
    select c.conrelid::regclass::text as tbl, c.conname,
           (select string_agg(quote_ident(a.attname), ', ' order by k.ord) from unnest(c.conkey) with ordinality k(attnum, ord) join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.attnum) as cols
      from pg_constraint c
     where c.contype = 'f' and c.connamespace = 'public'::regnamespace
       and not exists (select 1 from pg_index ix where ix.indrelid = c.conrelid and (ix.indkey::int2[])[0:cardinality(c.conkey) - 1] @> c.conkey and cardinality(c.conkey) <= ix.indnatts)
  loop
    i := i + 1;
    execute format('create index if not exists %I on %s (%s)', 'fk_' || md5(r.tbl || r.conname), r.tbl, r.cols);
  end loop;
end $$;
