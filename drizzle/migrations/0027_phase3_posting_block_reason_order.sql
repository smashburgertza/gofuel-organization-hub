-- Phase 3 fix after the browser check: a record dated before the posting start date is reported as such first, whatever
-- the state of the account mapping. Such a record is never posted, so "confirm the mapping" was a misleading reason.
create or replace function public.posting_block(e public.pending_posting_events, st public.accounting_settings) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare x public.pending_posting_events;
begin
  if e.status not in ('awaiting_accounting', 'reversed') then return null; end if;
  if st.operational_posting_from is not null and e.business_date < st.operational_posting_from then
    return jsonb_build_object('code', 'before_start', 'message', 'Dated before the posting start date (' || st.operational_posting_from || '); it belongs to the earlier ledger and is not posted');
  end if;
  if st.legal_entity_id is null or st.mappings_confirmed_at is null then
    return jsonb_build_object('code', 'mapping', 'message', 'The account mapping of this legal entity has not been confirmed yet');
  end if;
  if st.operational_posting_from is null then
    return jsonb_build_object('code', 'start_date', 'message', 'Set the date from which operational records are posted to the ledger');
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
revoke execute on function public.posting_block(public.pending_posting_events, public.accounting_settings) from public, anon, authenticated;
