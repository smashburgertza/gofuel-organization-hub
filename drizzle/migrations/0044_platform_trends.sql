-- Super Admin dashboard charts. One read function, counts and GoFuel's own invoice money only; no customer figures.
-- Days and months are Tanzania business days. The demonstration organization is left out everywhere.

create function public.platform_trends() returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare
  _tz constant text := 'Africa/Dar_es_Salaam';
  _today date := public.platform_today();
  _month date := date_trunc('month', public.platform_today()::timestamp)::date;
begin
  perform public.platform_guard();
  return jsonb_build_object(
    'currency', 'TZS',
    'months', (
      select jsonb_agg(jsonb_build_object(
        'month', to_char(m.d, 'YYYY-MM'),
        'new_organizations', (select count(*) from public.organizations o where not o.is_demo and o.created_at >= m.t0 and o.created_at < m.t1),
        'organizations', (select count(*) from public.organizations o where not o.is_demo and o.created_at < m.t1),
        'stations', (select count(*) from public.stations s join public.organizations o on o.id = s.organization_id where not o.is_demo and s.created_at < m.t1),
        'invoiced', (select round(coalesce(sum(i.amount), 0), 2)::text from public.platform_invoices i where i.status <> 'void' and i.created_at >= m.t0 and i.created_at < m.t1),
        'received', (select round(coalesce(sum(p.amount), 0), 2)::text from public.platform_payments p where p.paid_on >= m.d and p.paid_on < m.n)
      ) order by m.d)
      from (select g::date as d, (g + interval '1 month')::date as n,
                   g at time zone _tz as t0, (g + interval '1 month') at time zone _tz as t1
              from generate_series(_month::timestamp - interval '11 months', _month::timestamp, interval '1 month') g) m),
    'days', (
      select jsonb_agg(jsonb_build_object(
        'day', to_char(d.d, 'YYYY-MM-DD'),
        'shifts', (select count(*) from public.shifts s join public.organizations o on o.id = s.organization_id where not o.is_demo and s.business_date = d.d),
        'journals', (select count(*) from public.journal_entries j join public.organizations o on o.id = j.organization_id where not o.is_demo and j.posted_at >= d.t0 and j.posted_at < d.t1),
        'changes', (select count(*) from public.audit_logs a join public.organizations o on o.id = a.organization_id where not o.is_demo and a.created_at >= d.t0 and a.created_at < d.t1),
        'requests', (select count(*) from public.support_tickets t where t.created_at >= d.t0 and t.created_at < d.t1)
      ) order by d.d)
      from (select g::date as d, g at time zone _tz as t0, (g + interval '1 day') at time zone _tz as t1
              from generate_series(_today::timestamp - interval '29 days', _today::timestamp, interval '1 day') g) d),
    'statuses', coalesce((
      select jsonb_agg(jsonb_build_object('status', q.status, 'organizations', q.n) order by q.n desc, q.status)
      from (select case when o.status = 'suspended' then 'suspended' else coalesce(sub.status, 'no_plan') end as status, count(*) as n
              from public.organizations o left join public.subscriptions sub on sub.organization_id = o.id
             where not o.is_demo group by 1) q), '[]'::jsonb),
    'plans', coalesce((
      select jsonb_agg(jsonb_build_object('plan', q.name, 'organizations', q.orgs, 'stations', q.stations) order by q.sort_order)
      from (select p.name, p.sort_order, count(*) as orgs,
                   coalesce(sum((select count(*) from public.stations s where s.organization_id = o.id and s.status = 'active')), 0) as stations
              from public.organizations o join public.subscriptions sub on sub.organization_id = o.id join public.subscription_plans p on p.id = sub.plan_id
             where not o.is_demo group by p.name, p.sort_order) q), '[]'::jsonb),
    'regions', coalesce((
      select jsonb_agg(jsonb_build_object('region', q.region, 'stations', q.n) order by q.n desc, q.region)
      from (select coalesce(nullif(btrim(s.region), ''), 'Not set') as region, count(*) as n
              from public.stations s join public.organizations o on o.id = s.organization_id
             where not o.is_demo and s.status = 'active' group by 1) q), '[]'::jsonb));
end $fn$;

revoke execute on function public.platform_trends() from public, anon, authenticated;
grant execute on function public.platform_trends() to authenticated, service_role;
