
create function public.ledger_totals(_org uuid, _types text[] default null, _subtypes text[] default null, _from date default null, _to date default null, _station uuid default null)
returns table (total_debit numeric, total_credit numeric, line_count bigint)
language sql stable security invoker set search_path = public as $$
  select coalesce(sum(l.debit), 0), coalesce(sum(l.credit), 0), count(*)
  from public.journal_lines l
  join public.chart_of_accounts a on a.id = l.account_id
  where l.organization_id = _org
    and (_types is null or a.account_type = any(_types))
    and (_subtypes is null or a.subtype = any(_subtypes))
    and (_from is null or l.entry_date >= _from)
    and (_to is null or l.entry_date <= _to)
    and (_station is null or l.station_id = _station)
$$;
revoke execute on function public.ledger_totals(uuid, text[], text[], date, date, uuid) from public, anon;
grant execute on function public.ledger_totals(uuid, text[], text[], date, date, uuid) to authenticated, service_role;
