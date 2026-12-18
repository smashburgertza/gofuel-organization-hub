-- Phase 3 fix after the browser check: the posting queue returns declared payments and the difference as separate exact
-- amounts, so the screen formats them like every other amount instead of showing them inside a sentence.
create or replace function public.posting_queue(_org uuid, _entity uuid default null, _station uuid default null, _status text default null, _limit int default 50, _offset int default 0) returns jsonb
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
          'declared', case e.event_type when 'fuel_sales' then e.payload->'totals'->>'declared_sales' end,
          'difference', case e.event_type when 'fuel_sales' then e.payload->'totals'->>'sales_gap' when 'cash_custody' then e.payload->'money'->>'cash_variance' end,
          'detail', case e.event_type
              when 'fuel_sales' then 'Sales by meter; declared payments beside it'
              when 'cash_custody' then 'Counted cash'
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
