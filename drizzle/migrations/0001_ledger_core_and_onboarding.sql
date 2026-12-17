
create index invitations_entity_idx on public.invitations (organization_id, legal_entity_id);
create index invitations_station_idx on public.invitations (organization_id, station_id);
create index member_roles_org_entity_idx on public.member_roles (organization_id, legal_entity_id);
create index member_roles_org_member_idx on public.member_roles (organization_id, member_id);
create index member_roles_org_station_idx on public.member_roles (organization_id, station_id);
create index station_assignments_org_member_idx on public.station_assignments (organization_id, member_id);
create index station_assignments_org_station_idx on public.station_assignments (organization_id, station_id);
create index stations_org_entity_idx on public.stations (organization_id, legal_entity_id);

-- ============ TABLES ============
create table public.fuel_products (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  code text not null,
  name text not null,
  unit text not null default 'L',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, code),
  unique (organization_id, id)
);

create table public.chart_of_accounts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  legal_entity_id uuid not null,
  code text not null,
  name text not null,
  account_type text not null check (account_type in ('asset','liability','equity','revenue','cost_of_sales','expense')),
  subtype text not null default 'other',
  normal_balance text not null check (normal_balance in ('debit','credit')),
  is_postable boolean not null default true,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (legal_entity_id, code),
  unique (legal_entity_id, id),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create index chart_of_accounts_org_idx on public.chart_of_accounts (organization_id, legal_entity_id);

create table public.accounting_periods (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  legal_entity_id uuid not null,
  name text not null,
  start_date date not null,
  end_date date not null,
  status text not null default 'open' check (status in ('open','closed','locked')),
  closed_at timestamptz,
  closed_by uuid,
  created_at timestamptz not null default now(),
  check (end_date >= start_date),
  unique (legal_entity_id, start_date),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create index accounting_periods_org_idx on public.accounting_periods (organization_id, legal_entity_id);

create table public.journal_entries (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  legal_entity_id uuid not null,
  period_id uuid not null references public.accounting_periods(id) on delete restrict,
  entry_number bigint not null,
  entry_date date not null,
  description text not null,
  source_type text not null,
  source_id text not null,
  reverses_entry_id uuid references public.journal_entries(id) on delete restrict,
  reversed_by_entry_id uuid references public.journal_entries(id) on delete restrict,
  reason text,
  currency_code text not null default 'TZS',
  total_amount numeric(20,2) not null check (total_amount > 0),
  posted_by uuid,
  posted_at timestamptz not null default now(),
  unique (legal_entity_id, entry_number),
  unique (legal_entity_id, id),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create index journal_entries_org_date_idx on public.journal_entries (organization_id, entry_date desc);
create index journal_entries_org_entity_idx on public.journal_entries (organization_id, legal_entity_id);
create index journal_entries_period_idx on public.journal_entries (period_id);
create index journal_entries_reverses_idx on public.journal_entries (reverses_entry_id);
create index journal_entries_reversed_by_idx on public.journal_entries (reversed_by_entry_id);

create table public.journal_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  legal_entity_id uuid not null,
  journal_entry_id uuid not null,
  line_no int not null,
  account_id uuid not null,
  station_id uuid,
  product_id uuid,
  entry_date date not null,
  debit numeric(20,2) not null default 0 check (debit >= 0),
  credit numeric(20,2) not null default 0 check (credit >= 0),
  quantity numeric(20,3),
  memo text,
  check ((debit > 0 and credit = 0) or (credit > 0 and debit = 0)),
  unique (journal_entry_id, line_no),
  foreign key (legal_entity_id, journal_entry_id) references public.journal_entries (legal_entity_id, id) on delete restrict,
  foreign key (legal_entity_id, account_id) references public.chart_of_accounts (legal_entity_id, id) on delete restrict,
  foreign key (organization_id, station_id) references public.stations (organization_id, id) on delete restrict,
  foreign key (organization_id, product_id) references public.fuel_products (organization_id, id) on delete restrict
);
create index journal_lines_org_date_idx on public.journal_lines (organization_id, entry_date);
create index journal_lines_account_idx on public.journal_lines (legal_entity_id, account_id, entry_date);
create index journal_lines_station_idx on public.journal_lines (organization_id, station_id, entry_date);
create index journal_lines_product_idx on public.journal_lines (organization_id, product_id);
create index journal_lines_entry_idx on public.journal_lines (legal_entity_id, journal_entry_id);

create table public.posting_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  legal_entity_id uuid not null,
  source_type text not null,
  source_id text not null,
  journal_entry_id uuid not null references public.journal_entries(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique (legal_entity_id, source_type, source_id),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create index posting_events_entry_idx on public.posting_events (journal_entry_id);
create index posting_events_org_idx on public.posting_events (organization_id, legal_entity_id);

grant select on public.fuel_products, public.chart_of_accounts, public.accounting_periods, public.journal_entries, public.journal_lines, public.posting_events to authenticated;
grant all on public.fuel_products, public.chart_of_accounts, public.accounting_periods, public.journal_entries, public.journal_lines, public.posting_events to service_role;

alter table public.fuel_products enable row level security;
alter table public.chart_of_accounts enable row level security;
alter table public.accounting_periods enable row level security;
alter table public.journal_entries enable row level security;
alter table public.journal_lines enable row level security;
alter table public.posting_events enable row level security;

create policy "fuel_products_select" on public.fuel_products for select to authenticated
  using (organization_id in (select public.user_org_ids()));
create policy "chart_of_accounts_select" on public.chart_of_accounts for select to authenticated
  using (organization_id in (select public.perm_org_ids('ledger.view')) or legal_entity_id in (select public.perm_entity_ids('ledger.view')));
create policy "accounting_periods_select" on public.accounting_periods for select to authenticated
  using (organization_id in (select public.perm_org_ids('ledger.view')) or legal_entity_id in (select public.perm_entity_ids('ledger.view')));
create policy "journal_lines_select" on public.journal_lines for select to authenticated
  using (organization_id in (select public.perm_org_ids('ledger.view'))
      or legal_entity_id in (select public.perm_entity_ids('ledger.view'))
      or station_id in (select public.perm_station_ids('ledger.view')));
create policy "journal_entries_select" on public.journal_entries for select to authenticated
  using (organization_id in (select public.perm_org_ids('ledger.view'))
      or legal_entity_id in (select public.perm_entity_ids('ledger.view'))
      or id in (select jl.journal_entry_id from public.journal_lines jl where jl.station_id in (select public.perm_station_ids('ledger.view'))));
create policy "posting_events_select" on public.posting_events for select to authenticated
  using (organization_id in (select public.perm_org_ids('ledger.view')) or legal_entity_id in (select public.perm_entity_ids('ledger.view')));

create trigger audit_accounting_periods after insert or update or delete on public.accounting_periods for each row execute function public.audit_row();

-- ============ IMMUTABILITY ============
create function public.ledger_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then raise exception 'Posted ledger records cannot be deleted'; end if;
  if coalesce(current_setting('app.ledger_write', true), '') <> '1' then
    raise exception 'Posted ledger records are created only by the posting engine and are never edited';
  end if;
  if tg_op = 'UPDATE' then
    if tg_table_name = 'journal_entries' and old.reversed_by_entry_id is null
       and (to_jsonb(new) - 'reversed_by_entry_id') = (to_jsonb(old) - 'reversed_by_entry_id') then
      return new;
    end if;
    raise exception 'Posted ledger records cannot be edited';
  end if;
  return new;
end $$;
create trigger journal_entries_guard before insert or update or delete on public.journal_entries for each row execute function public.ledger_guard();
create trigger journal_lines_guard before insert or update or delete on public.journal_lines for each row execute function public.ledger_guard();
create trigger posting_events_guard before insert or update or delete on public.posting_events for each row execute function public.ledger_guard();

-- ============ POSTING ENGINE ============
create function public.post_journal(
  _entity uuid, _date date, _description text, _source_type text, _source_id text,
  _lines jsonb, _actor uuid, _reason text default null, _reverses uuid default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare _org uuid; _period public.accounting_periods; _entry uuid := gen_random_uuid();
        _num bigint; _dr numeric; _cr numeric; _bad int;
begin
  select organization_id into _org from public.legal_entities where id = _entity;
  if _org is null then raise exception 'Unknown legal entity'; end if;
  if _date is null then raise exception 'A journal date is required'; end if;
  if coalesce(btrim(_description), '') = '' then raise exception 'A journal description is required'; end if;
  if coalesce(btrim(_source_type), '') = '' or coalesce(btrim(_source_id), '') = '' then raise exception 'A source reference is required'; end if;
  if _lines is null or jsonb_typeof(_lines) <> 'array' or jsonb_array_length(_lines) < 2 then
    raise exception 'A journal needs at least two lines';
  end if;

  select coalesce(sum(coalesce((e->>'debit')::numeric, 0)), 0), coalesce(sum(coalesce((e->>'credit')::numeric, 0)), 0),
         count(*) filter (where not (
              (coalesce((e->>'debit')::numeric, 0) > 0 and coalesce((e->>'credit')::numeric, 0) = 0)
           or (coalesce((e->>'credit')::numeric, 0) > 0 and coalesce((e->>'debit')::numeric, 0) = 0))
           or round(coalesce((e->>'debit')::numeric, 0), 2) <> coalesce((e->>'debit')::numeric, 0)
           or round(coalesce((e->>'credit')::numeric, 0), 2) <> coalesce((e->>'credit')::numeric, 0))
    into _dr, _cr, _bad
  from jsonb_array_elements(_lines) e;
  if _bad > 0 then raise exception 'Each line needs exactly one positive amount, a debit or a credit'; end if;
  if _dr <> _cr then raise exception 'Journal does not balance: debits % and credits %', _dr, _cr; end if;
  if _dr <= 0 then raise exception 'Journal total must be greater than zero'; end if;

  select count(*) into _bad from jsonb_array_elements(_lines) e
  where not exists (select 1 from public.chart_of_accounts a
                    where a.id = (e->>'account_id')::uuid and a.legal_entity_id = _entity and a.is_postable and a.is_active);
  if _bad > 0 then raise exception 'A line uses an account that is not an active account of this legal entity'; end if;

  select count(*) into _bad from jsonb_array_elements(_lines) e
  where e->>'station_id' is not null
    and not exists (select 1 from public.stations s where s.id = (e->>'station_id')::uuid and s.legal_entity_id = _entity);
  if _bad > 0 then raise exception 'A line uses a station that does not belong to this legal entity'; end if;

  select count(*) into _bad from jsonb_array_elements(_lines) e
  where e->>'product_id' is not null
    and not exists (select 1 from public.fuel_products p where p.id = (e->>'product_id')::uuid and p.organization_id = _org);
  if _bad > 0 then raise exception 'A line uses a product that does not belong to this organization'; end if;

  select * into _period from public.accounting_periods
   where legal_entity_id = _entity and _date between start_date and end_date;
  if not found then raise exception 'No accounting period exists for %', _date; end if;
  if _period.status <> 'open' then raise exception 'The accounting period % is closed', _period.name; end if;

  perform pg_advisory_xact_lock(hashtextextended(_entity::text, 0));
  if exists (select 1 from public.posting_events where legal_entity_id = _entity and source_type = _source_type and source_id = _source_id) then
    raise exception 'This source event has already been posted' using errcode = 'unique_violation';
  end if;
  select coalesce(max(entry_number), 0) + 1 into _num from public.journal_entries where legal_entity_id = _entity;

  perform set_config('app.ledger_write', '1', true);
  insert into public.journal_entries (id, organization_id, legal_entity_id, period_id, entry_number, entry_date, description, source_type, source_id, reverses_entry_id, reason, total_amount, posted_by)
  values (_entry, _org, _entity, _period.id, _num, _date, btrim(_description), _source_type, _source_id, _reverses, nullif(btrim(coalesce(_reason, '')), ''), _dr, _actor);
  insert into public.journal_lines (organization_id, legal_entity_id, journal_entry_id, line_no, account_id, station_id, product_id, entry_date, debit, credit, quantity, memo)
  select _org, _entity, _entry, t.ord::int, (t.e->>'account_id')::uuid, (t.e->>'station_id')::uuid, (t.e->>'product_id')::uuid, _date,
         coalesce((t.e->>'debit')::numeric, 0), coalesce((t.e->>'credit')::numeric, 0), (t.e->>'quantity')::numeric, t.e->>'memo'
  from jsonb_array_elements(_lines) with ordinality as t(e, ord);
  insert into public.posting_events (organization_id, legal_entity_id, source_type, source_id, journal_entry_id)
  values (_org, _entity, _source_type, _source_id, _entry);
  if _reverses is not null then
    update public.journal_entries set reversed_by_entry_id = _entry where id = _reverses;
  end if;
  perform set_config('app.ledger_write', '', true);
  return _entry;
end $$;
revoke execute on function public.post_journal(uuid, date, text, text, text, jsonb, uuid, text, uuid) from public, anon, authenticated;
grant execute on function public.post_journal(uuid, date, text, text, text, jsonb, uuid, text, uuid) to service_role;

create function public.post_manual_journal(_entity uuid, _date date, _description text, _lines jsonb, _reason text, _idempotency_key text) returns uuid
language plpgsql security definer set search_path = public as $$
declare _org uuid;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select organization_id into _org from public.legal_entities where id = _entity;
  if _org is null or not public.has_permission(_org, 'ledger.post', _entity) then raise exception 'You are not allowed to post journals for this legal entity'; end if;
  if coalesce(btrim(_reason), '') = '' then raise exception 'A reason is required for a manual journal'; end if;
  return public.post_journal(_entity, _date, _description, 'manual', _idempotency_key, _lines, auth.uid(), _reason, null);
end $$;

create function public.reverse_journal(_entry uuid, _reason text, _date date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare _je public.journal_entries; _lines jsonb;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into _je from public.journal_entries where id = _entry;
  if not found or not public.has_permission(_je.organization_id, 'ledger.reverse', _je.legal_entity_id) then raise exception 'You are not allowed to reverse this journal'; end if;
  if coalesce(btrim(_reason), '') = '' then raise exception 'A reason is required to reverse a journal'; end if;
  if _je.reverses_entry_id is not null then raise exception 'A reversal cannot itself be reversed'; end if;
  if _je.reversed_by_entry_id is not null then raise exception 'This journal has already been reversed'; end if;
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'account_id', l.account_id, 'station_id', l.station_id, 'product_id', l.product_id,
           'debit', l.credit, 'credit', l.debit, 'quantity', l.quantity, 'memo', l.memo)) order by l.line_no)
    into _lines from public.journal_lines l where l.journal_entry_id = _entry;
  return public.post_journal(_je.legal_entity_id, coalesce(_date, (now() at time zone 'Africa/Dar_es_Salaam')::date),
           'Reversal of journal #' || _je.entry_number || ': ' || _je.description, 'reversal', _entry::text, _lines, auth.uid(), _reason, _entry);
end $$;

create function public.set_period_status(_period uuid, _status text) returns void
language plpgsql security definer set search_path = public as $$
declare _p public.accounting_periods;
begin
  if _status not in ('open','closed') then raise exception 'Invalid status'; end if;
  select * into _p from public.accounting_periods where id = _period;
  if not found or not public.has_permission(_p.organization_id, 'ledger.configure', _p.legal_entity_id) then raise exception 'Not allowed'; end if;
  if _p.status = 'locked' then raise exception 'A locked period cannot be changed'; end if;
  update public.accounting_periods
     set status = _status, closed_at = case when _status = 'closed' then now() end, closed_by = case when _status = 'closed' then auth.uid() end
   where id = _period;
end $$;

-- ============ CHART + PERIOD SEEDING PER LEGAL ENTITY ============
create function public.ensure_periods(_entity uuid, _from date, _to date) returns void
language sql security definer set search_path = public as $$
  insert into public.accounting_periods (organization_id, legal_entity_id, name, start_date, end_date)
  select e.organization_id, e.id, to_char(m, 'FMMonth YYYY'), m::date, (m + interval '1 month - 1 day')::date
  from public.legal_entities e, generate_series(date_trunc('month', _from::timestamp), date_trunc('month', _to::timestamp), interval '1 month') m
  where e.id = _entity
  on conflict (legal_entity_id, start_date) do nothing
$$;

create function public.seed_default_chart(_entity uuid) returns void
language sql security definer set search_path = public as $$
  insert into public.chart_of_accounts (organization_id, legal_entity_id, code, name, account_type, subtype, normal_balance)
  select e.organization_id, e.id, v.code, v.name, v.account_type, v.subtype, v.normal_balance
  from public.legal_entities e, (values
    ('1010','Cash at station','asset','cash','debit'),
    ('1020','Petty cash','asset','cash','debit'),
    ('1100','Bank accounts','asset','bank','debit'),
    ('1150','Mobile money clearing','asset','bank','debit'),
    ('1200','Accounts receivable','asset','receivable','debit'),
    ('1310','Petrol inventory','asset','inventory','debit'),
    ('1320','Diesel inventory','asset','inventory','debit'),
    ('1330','Kerosene inventory','asset','inventory','debit'),
    ('1340','Lubricant inventory','asset','inventory','debit'),
    ('1350','Convenience store inventory','asset','inventory','debit'),
    ('1390','Fuel in transit','asset','inventory','debit'),
    ('1400','Supplier advances','asset','other','debit'),
    ('1510','Property and buildings','asset','fixed_asset','debit'),
    ('1520','Pumps and equipment','asset','fixed_asset','debit'),
    ('1590','Accumulated depreciation','asset','accumulated_depreciation','credit'),
    ('2010','Supplier payables','liability','payable','credit'),
    ('2020','Goods received not invoiced','liability','payable','credit'),
    ('2030','Other creditors','liability','other','credit'),
    ('2100','Taxes payable','liability','tax','credit'),
    ('2200','Payroll liabilities','liability','payroll','credit'),
    ('2300','Customer prepayments','liability','prepayment','credit'),
    ('2400','Bank facilities','liability','financing','credit'),
    ('2500','Accrued expenses','liability','other','credit'),
    ('3010','Owner capital','equity','capital','credit'),
    ('3020','Retained earnings','equity','retained','credit'),
    ('3030','Current year earnings','equity','retained','credit'),
    ('3040','Owner drawings','equity','drawings','debit'),
    ('4010','Petrol sales','revenue','fuel_sales','credit'),
    ('4020','Diesel sales','revenue','fuel_sales','credit'),
    ('4030','Kerosene sales','revenue','fuel_sales','credit'),
    ('4040','Lubricant sales','revenue','other_sales','credit'),
    ('4050','Convenience store sales','revenue','other_sales','credit'),
    ('4090','Other service income','revenue','other_sales','credit'),
    ('5010','Petrol cost of sales','cost_of_sales','fuel_cost','debit'),
    ('5020','Diesel cost of sales','cost_of_sales','fuel_cost','debit'),
    ('5030','Kerosene cost of sales','cost_of_sales','fuel_cost','debit'),
    ('5040','Lubricant cost of sales','cost_of_sales','other_cost','debit'),
    ('5050','Convenience store cost of sales','cost_of_sales','other_cost','debit'),
    ('6010','Salaries','expense','operating','debit'),
    ('6020','Security','expense','operating','debit'),
    ('6030','Rent','expense','operating','debit'),
    ('6040','Electricity','expense','operating','debit'),
    ('6050','Generator fuel','expense','operating','debit'),
    ('6060','Repairs','expense','operating','debit'),
    ('6070','Maintenance','expense','operating','debit'),
    ('6080','Insurance','expense','operating','debit'),
    ('6090','Licences','expense','operating','debit'),
    ('6100','Transport','expense','operating','debit'),
    ('6110','Bank charges','expense','operating','debit'),
    ('6120','Payment processing charges','expense','operating','debit'),
    ('6130','Depreciation','expense','operating','debit'),
    ('6140','Approved stock losses','expense','operating','debit'),
    ('6150','Approved cash losses','expense','operating','debit'),
    ('6160','Financing expenses','expense','financing','debit'),
    ('6170','Administrative expenses','expense','operating','debit')
  ) as v(code, name, account_type, subtype, normal_balance)
  where e.id = _entity
  on conflict (legal_entity_id, code) do nothing
$$;

create function public.legal_entity_after_insert() returns trigger
language plpgsql security definer set search_path = public as $$
declare _today date := (now() at time zone 'Africa/Dar_es_Salaam')::date;
begin
  perform public.seed_default_chart(new.id);
  perform public.ensure_periods(new.id, date_trunc('year', _today)::date, (date_trunc('year', _today) + interval '1 year - 1 day')::date);
  return new;
end $$;
create trigger legal_entities_seed after insert on public.legal_entities for each row execute function public.legal_entity_after_insert();

-- ============ ONBOARDING ============
create function public.create_organization(_name text, _legal_entity_name text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare _org uuid; _member uuid; _clean text := btrim(coalesce(_name, ''));
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if not exists (select 1 from auth.users u where u.id = auth.uid() and u.email_confirmed_at is not null) then raise exception 'Confirm your email address first'; end if;
  if not coalesce((select enabled from public.feature_flags where key = 'self_signup_organizations'), false) and not public.is_platform_admin() then
    raise exception 'Creating new organizations is currently switched off';
  end if;
  if length(_clean) < 2 or length(_clean) > 120 then raise exception 'Enter an organization name between 2 and 120 characters'; end if;
  if (select count(*) from public.organizations where created_by = auth.uid()) >= 5 then raise exception 'You have reached the limit of organizations you can create'; end if;

  insert into public.organizations (name, created_by) values (_clean, auth.uid()) returning id into _org;
  insert into public.legal_entities (organization_id, name) values (_org, coalesce(nullif(btrim(_legal_entity_name), ''), _clean));
  insert into public.organization_members (organization_id, user_id) values (_org, auth.uid()) returning id into _member;
  insert into public.member_roles (organization_id, member_id, role_id, granted_by)
  select _org, _member, r.id, auth.uid() from public.roles r where r.organization_id is null and r.key = 'organization_owner';
  insert into public.fuel_products (organization_id, code, name) values
    (_org, 'PMS', 'Petrol'), (_org, 'AGO', 'Diesel'), (_org, 'IK', 'Kerosene');
  insert into public.subscriptions (organization_id, plan_id, status, trial_ends_at)
  select _org, p.id, 'trial', now() + interval '14 days' from public.subscription_plans p where p.key = 'core';
  return _org;
end $$;

create function public.join_demo() returns uuid
language plpgsql security definer set search_path = public as $$
declare _org uuid := 'd0000000-0000-4000-8000-000000000001'; _member uuid;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if not coalesce((select enabled from public.feature_flags where key = 'demo_access'), false) then raise exception 'The demonstration organization is currently switched off'; end if;
  if not exists (select 1 from public.organizations where id = _org and is_demo) then raise exception 'The demonstration organization is not available'; end if;
  insert into public.organization_members (organization_id, user_id) values (_org, auth.uid())
  on conflict (organization_id, user_id) do update set status = public.organization_members.status
  returning id into _member;
  insert into public.member_roles (organization_id, member_id, role_id)
  select _org, _member, r.id from public.roles r where r.organization_id is null and r.key = 'viewer'
  on conflict do nothing;
  return _org;
end $$;

-- ============ REPORTING ============
create view public.ledger_lines_view with (security_invoker = true) as
select l.id, l.organization_id, l.legal_entity_id, l.journal_entry_id, l.line_no, l.entry_date,
       je.entry_number, je.description, je.source_type, je.posted_at,
       je.reverses_entry_id, je.reversed_by_entry_id,
       l.account_id, a.code as account_code, a.name as account_name, a.account_type, a.subtype,
       l.station_id, s.name as station_name, l.product_id, p.name as product_name,
       l.debit, l.credit, l.quantity, l.memo
from public.journal_lines l
join public.journal_entries je on je.id = l.journal_entry_id
join public.chart_of_accounts a on a.id = l.account_id
left join public.stations s on s.id = l.station_id
left join public.fuel_products p on p.id = l.product_id;
grant select on public.ledger_lines_view to authenticated;
grant all on public.ledger_lines_view to service_role;

create function public.dashboard_overview(_org uuid, _from date, _to date, _station uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare _all boolean; _ids uuid[]; _len int; _pfrom date; _pto date;
        _k jsonb; _prev jsonb; _bal jsonb; _monthly jsonb; _stations jsonb; _products jsonb; _expenses jsonb; _daily jsonb;
        _last timestamptz; _open int; _entries bigint;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if _from is null or _to is null or _to < _from then raise exception 'Invalid date range'; end if;
  _all := _org in (select public.perm_org_ids('finance.view'));
  select coalesce(array_agg(s.id), '{}') into _ids from public.stations s
   where s.organization_id = _org and (_all or public.has_permission(_org, 'finance.view', s.legal_entity_id, s.id));
  if _station is not null then
    if not (_station = any(_ids)) then raise exception 'You do not have access to this station'; end if;
    _ids := array[_station]; _all := false;
  elsif not _all and cardinality(_ids) = 0 then
    raise exception 'You do not have access to financial information';
  end if;
  _len := _to - _from + 1; _pto := _from - 1; _pfrom := _from - _len;

  with l as (
    select jl.debit, jl.credit, jl.quantity, jl.product_id, jl.entry_date, a.account_type, a.subtype
    from public.journal_lines jl join public.chart_of_accounts a on a.id = jl.account_id
    where jl.organization_id = _org and (_all or jl.station_id = any(_ids)))
  select
    jsonb_build_object(
      'revenue', coalesce(sum(credit - debit) filter (where account_type = 'revenue' and entry_date between _from and _to), 0),
      'cost_of_sales', coalesce(sum(debit - credit) filter (where account_type = 'cost_of_sales' and entry_date between _from and _to), 0),
      'operating_expenses', coalesce(sum(debit - credit) filter (where account_type = 'expense' and subtype <> 'financing' and entry_date between _from and _to), 0),
      'financing_expenses', coalesce(sum(debit - credit) filter (where account_type = 'expense' and subtype = 'financing' and entry_date between _from and _to), 0),
      'litres_sold', coalesce(sum(case when credit > 0 then quantity else -quantity end) filter (where account_type = 'revenue' and product_id is not null and entry_date between _from and _to), 0)),
    jsonb_build_object(
      'revenue', coalesce(sum(credit - debit) filter (where account_type = 'revenue' and entry_date between _pfrom and _pto), 0),
      'cost_of_sales', coalesce(sum(debit - credit) filter (where account_type = 'cost_of_sales' and entry_date between _pfrom and _pto), 0),
      'expenses', coalesce(sum(debit - credit) filter (where account_type = 'expense' and entry_date between _pfrom and _pto), 0)),
    jsonb_build_object(
      'cash', coalesce(sum(debit - credit) filter (where subtype = 'cash' and entry_date <= _to), 0),
      'bank', coalesce(sum(debit - credit) filter (where subtype = 'bank' and entry_date <= _to), 0),
      'inventory', coalesce(sum(debit - credit) filter (where subtype = 'inventory' and entry_date <= _to), 0),
      'receivables', coalesce(sum(debit - credit) filter (where subtype = 'receivable' and entry_date <= _to), 0),
      'payables', coalesce(sum(credit - debit) filter (where subtype = 'payable' and entry_date <= _to), 0),
      'total_assets', coalesce(sum(debit - credit) filter (where account_type = 'asset' and entry_date <= _to), 0),
      'total_liabilities', coalesce(sum(credit - debit) filter (where account_type = 'liability' and entry_date <= _to), 0))
  into _k, _prev, _bal from l;

  select coalesce(jsonb_agg(row_to_json(x) order by x.month), '[]') into _monthly from (
    select to_char(date_trunc('month', jl.entry_date), 'YYYY-MM') as month,
           coalesce(sum(jl.credit - jl.debit) filter (where a.account_type = 'revenue'), 0) as revenue,
           coalesce(sum(jl.credit - jl.debit) filter (where a.account_type = 'revenue'), 0)
             - coalesce(sum(jl.debit - jl.credit) filter (where a.account_type = 'cost_of_sales'), 0) as gross_profit,
           coalesce(sum(jl.credit - jl.debit) filter (where a.account_type = 'revenue'), 0)
             - coalesce(sum(jl.debit - jl.credit) filter (where a.account_type in ('cost_of_sales','expense')), 0) as net_profit
    from public.journal_lines jl join public.chart_of_accounts a on a.id = jl.account_id
    where jl.organization_id = _org and (_all or jl.station_id = any(_ids))
      and a.account_type in ('revenue','cost_of_sales','expense')
      and jl.entry_date >= (date_trunc('month', _to::timestamp) - interval '5 months')::date and jl.entry_date <= _to
    group by 1) x;

  select coalesce(jsonb_agg(row_to_json(x) order by x.name), '[]') into _stations from (
    select s.id, s.code, s.name,
           coalesce(sum(jl.credit - jl.debit) filter (where a.account_type = 'revenue'), 0) as revenue,
           coalesce(sum(jl.debit - jl.credit) filter (where a.account_type = 'cost_of_sales'), 0) as cost_of_sales,
           coalesce(sum(jl.debit - jl.credit) filter (where a.account_type = 'expense'), 0) as expenses,
           coalesce(sum(case when jl.credit > 0 then jl.quantity else -jl.quantity end) filter (where a.account_type = 'revenue' and jl.product_id is not null), 0) as litres
    from public.stations s
    left join public.journal_lines jl on jl.station_id = s.id and jl.entry_date between _from and _to
    left join public.chart_of_accounts a on a.id = jl.account_id
    where s.organization_id = _org and s.id = any(_ids)
    group by s.id, s.code, s.name) x;

  select coalesce(jsonb_agg(row_to_json(x) order by x.revenue desc), '[]') into _products from (
    select p.id, p.name,
           coalesce(sum(jl.credit - jl.debit), 0) as revenue,
           coalesce(sum(case when jl.credit > 0 then jl.quantity else -jl.quantity end), 0) as litres
    from public.journal_lines jl
    join public.chart_of_accounts a on a.id = jl.account_id and a.account_type = 'revenue'
    join public.fuel_products p on p.id = jl.product_id
    where jl.organization_id = _org and (_all or jl.station_id = any(_ids)) and jl.entry_date between _from and _to
    group by p.id, p.name) x;

  select coalesce(jsonb_agg(row_to_json(x) order by x.amount desc), '[]') into _expenses from (
    select a.code, a.name, sum(jl.debit - jl.credit) as amount
    from public.journal_lines jl
    join public.chart_of_accounts a on a.id = jl.account_id and a.account_type = 'expense'
    where jl.organization_id = _org and (_all or jl.station_id = any(_ids)) and jl.entry_date between _from and _to
    group by a.code, a.name having sum(jl.debit - jl.credit) <> 0) x;

  select coalesce(jsonb_agg(row_to_json(x) order by x.day), '[]') into _daily from (
    select jl.entry_date as day, sum(jl.credit - jl.debit) as revenue
    from public.journal_lines jl
    join public.chart_of_accounts a on a.id = jl.account_id and a.account_type = 'revenue'
    where jl.organization_id = _org and (_all or jl.station_id = any(_ids)) and jl.entry_date between _from and _to
    group by jl.entry_date) x;

  select max(posted_at), count(*) into _last, _entries from public.journal_entries where organization_id = _org and entry_date between _from and _to;
  select count(*) into _open from public.accounting_periods where organization_id = _org and status = 'open' and start_date <= _to and end_date >= _from;

  return jsonb_build_object(
    'scope', jsonb_build_object('from', _from, 'to', _to, 'station_id', _station, 'organization_wide', _all, 'previous_from', _pfrom, 'previous_to', _pto),
    'kpis', _k, 'previous', _prev, 'balances', _bal,
    'monthly', _monthly, 'stations', _stations, 'products', _products, 'expenses', _expenses, 'daily', _daily,
    'meta', jsonb_build_object('last_posted_at', _last, 'journal_count', _entries, 'status', case when _open = 0 and _entries > 0 then 'finalized' else 'provisional' end));
end $$;

revoke execute on function public.post_manual_journal(uuid, date, text, jsonb, text, text), public.reverse_journal(uuid, text, date), public.set_period_status(uuid, text), public.create_organization(text, text), public.join_demo(), public.dashboard_overview(uuid, date, date, uuid) from public, anon;
grant execute on function public.post_manual_journal(uuid, date, text, jsonb, text, text), public.reverse_journal(uuid, text, date), public.set_period_status(uuid, text), public.create_organization(text, text), public.join_demo(), public.dashboard_overview(uuid, date, date, uuid) to authenticated, service_role;
revoke execute on function public.ensure_periods(uuid, date, date), public.seed_default_chart(uuid), public.legal_entity_after_insert(), public.ledger_guard() from public, anon, authenticated;

-- ============ DEMO SEED (run once by the platform) ============
create function public.demo_litres(_base numeric, _idx int, _prod int, _d date) returns numeric
language sql immutable set search_path = public as $$
  select round(_base
    * (1 + 0.015 * ((extract(year from _d) - 2026) * 12 + extract(month from _d) - 6))
    * case extract(dow from _d) when 6 then 1.12 when 0 then 0.85 when 5 then 1.08 else 1.0 end
    * (0.9 + 0.2 * ((abs(hashtext(_idx::text || ':' || _prod::text || ':' || _d::text)) % 1000) / 1000.0))
    * case when _prod = 1 then 1.0 else (array[0.90, 1.15, 0.80, 1.20, 1.00])[_idx] end, 0)
$$;

create function public.seed_demo_organization() returns void
language plpgsql security definer set search_path = public as $$
declare
  _org uuid := 'd0000000-0000-4000-8000-000000000001';
  _ent uuid := 'd0000000-0000-4000-8000-000000000002';
  _st uuid[] := array['d0000000-0000-4000-8000-000000000011','d0000000-0000-4000-8000-000000000012','d0000000-0000-4000-8000-000000000013','d0000000-0000-4000-8000-000000000014','d0000000-0000-4000-8000-000000000015']::uuid[];
  _names text[] := array['Mikocheni','Ubungo','Kigamboni','Tegeta','Mbagala'];
  _base numeric[] := array[2900, 2500, 3100, 2100, 2400];
  _pms uuid := 'd0000000-0000-4000-8000-000000000021';
  _ago uuid := 'd0000000-0000-4000-8000-000000000022';
  _start date := date '2026-06-01'; _end date := date '2026-12-16';
  _pp numeric := 2950; _pd numeric := 2880; _cp numeric := 2780; _cd numeric := 2715;
  _acc jsonb; _lines jsonb; d date; i int; s uuid;
  lp numeric; ld numeric; total numeric; cr numeric; mm numeric; cash numeric; fee numeric; amt numeric; qp numeric; qd numeric; pd date; x numeric;
begin
  if exists (select 1 from public.organizations where id = _org) then return; end if;
  perform set_config('app.audit_source', 'demo_seed', true);
  insert into public.organizations (id, name, is_demo) values (_org, 'GoFuel Tanzania Demo Ltd', true);
  insert into public.legal_entities (id, organization_id, name, registration_number) values (_ent, _org, 'GoFuel Tanzania Demo Ltd', 'DEMO-0001');
  perform public.ensure_periods(_ent, date '2026-01-01', date '2026-12-31');
  for i in 1..5 loop
    insert into public.stations (id, organization_id, legal_entity_id, code, name, region, address, operating_hours)
    values (_st[i], _org, _ent, 'ST0' || i, _names[i], 'Dar es Salaam', _names[i] || ', Dar es Salaam (demonstration)', '24 hours');
  end loop;
  insert into public.fuel_products (id, organization_id, code, name) values (_pms, _org, 'PMS', 'Petrol'), (_ago, _org, 'AGO', 'Diesel');
  insert into public.subscriptions (organization_id, plan_id, status) select _org, p.id, 'active' from public.subscription_plans p where p.key = 'pro';
  select jsonb_object_agg(code, id) into _acc from public.chart_of_accounts where legal_entity_id = _ent;

  -- opening balances
  _lines := jsonb_build_array(jsonb_build_object('account_id', _acc->>'1100', 'debit', 600000000, 'memo', 'Opening bank balance'),
                              jsonb_build_object('account_id', _acc->>'1510', 'debit', 2400000000),
                              jsonb_build_object('account_id', _acc->>'1520', 'debit', 900000000));
  x := 3900000000;
  for i in 1..5 loop
    _lines := _lines || jsonb_build_array(
      jsonb_build_object('account_id', _acc->>'1010', 'station_id', _st[i], 'debit', 5000000),
      jsonb_build_object('account_id', _acc->>'1310', 'station_id', _st[i], 'product_id', _pms, 'debit', 30000 * _cp, 'quantity', 30000),
      jsonb_build_object('account_id', _acc->>'1320', 'station_id', _st[i], 'product_id', _ago, 'debit', 30000 * _cd, 'quantity', 30000));
    x := x + 5000000 + 30000 * _cp + 30000 * _cd;
  end loop;
  _lines := _lines || jsonb_build_array(
      jsonb_build_object('account_id', _acc->>'2400', 'credit', 1000000000),
      jsonb_build_object('account_id', _acc->>'3010', 'credit', x - 1000000000));
  perform public.post_journal(_ent, _start, 'Opening balances', 'demo_opening', 'opening', _lines, null);

  d := _start;
  while d <= _end loop
    for i in 1..5 loop
      s := _st[i];
      lp := public.demo_litres(_base[i], i, 1, d); ld := public.demo_litres(_base[i], i, 2, d);
      total := lp * _pp + ld * _pd; cr := round(total * 0.15); mm := round(total * 0.15); cash := total - cr - mm;
      perform public.post_journal(_ent, d, 'Daily fuel sales — ' || _names[i], 'demo_sales', i || ':' || d, jsonb_build_array(
        jsonb_build_object('account_id', _acc->>'1010', 'station_id', s, 'debit', cash, 'memo', 'Cash sales'),
        jsonb_build_object('account_id', _acc->>'1150', 'station_id', s, 'debit', mm, 'memo', 'Mobile money sales'),
        jsonb_build_object('account_id', _acc->>'1200', 'station_id', s, 'debit', cr, 'memo', 'Corporate credit sales'),
        jsonb_build_object('account_id', _acc->>'4010', 'station_id', s, 'product_id', _pms, 'credit', lp * _pp, 'quantity', lp),
        jsonb_build_object('account_id', _acc->>'4020', 'station_id', s, 'product_id', _ago, 'credit', ld * _pd, 'quantity', ld),
        jsonb_build_object('account_id', _acc->>'5010', 'station_id', s, 'product_id', _pms, 'debit', lp * _cp, 'quantity', lp),
        jsonb_build_object('account_id', _acc->>'1310', 'station_id', s, 'product_id', _pms, 'credit', lp * _cp, 'quantity', lp),
        jsonb_build_object('account_id', _acc->>'5020', 'station_id', s, 'product_id', _ago, 'debit', ld * _cd, 'quantity', ld),
        jsonb_build_object('account_id', _acc->>'1320', 'station_id', s, 'product_id', _ago, 'credit', ld * _cd, 'quantity', ld)), null);
      perform public.post_journal(_ent, d, 'Cash banked — ' || _names[i], 'demo_deposit', i || ':' || d, jsonb_build_array(
        jsonb_build_object('account_id', _acc->>'1100', 'station_id', s, 'debit', cash),
        jsonb_build_object('account_id', _acc->>'1010', 'station_id', s, 'credit', cash)), null);

      if d > _start then
        pd := d - 1;
        amt := round((public.demo_litres(_base[i], i, 1, pd) * _pp + public.demo_litres(_base[i], i, 2, pd) * _pd) * 0.15);
        fee := round(amt * 0.005);
        perform public.post_journal(_ent, d, 'Mobile money settlement — ' || _names[i], 'demo_settlement', i || ':' || d, jsonb_build_array(
          jsonb_build_object('account_id', _acc->>'1100', 'station_id', s, 'debit', amt - fee),
          jsonb_build_object('account_id', _acc->>'6120', 'station_id', s, 'debit', fee),
          jsonb_build_object('account_id', _acc->>'1150', 'station_id', s, 'credit', amt)), null);
      end if;

      if d - 21 >= _start then
        pd := d - 21;
        amt := round(round((public.demo_litres(_base[i], i, 1, pd) * _pp + public.demo_litres(_base[i], i, 2, pd) * _pd) * 0.15) * 0.96);
        perform public.post_journal(_ent, d, 'Corporate customer payments — ' || _names[i], 'demo_collection', i || ':' || d, jsonb_build_array(
          jsonb_build_object('account_id', _acc->>'1100', 'station_id', s, 'debit', amt),
          jsonb_build_object('account_id', _acc->>'1200', 'station_id', s, 'credit', amt)), null);
      end if;

      if (d - _start) % 7 = i - 1 and d > _start then
        select coalesce(sum(public.demo_litres(_base[i], i, 1, g::date)), 0), coalesce(sum(public.demo_litres(_base[i], i, 2, g::date)), 0)
          into qp, qd from generate_series(greatest(d - 7, _start)::timestamp, (d - 1)::timestamp, interval '1 day') g;
        perform public.post_journal(_ent, d, 'Fuel delivery received — ' || _names[i], 'demo_purchase', i || ':' || d, jsonb_build_array(
          jsonb_build_object('account_id', _acc->>'1310', 'station_id', s, 'product_id', _pms, 'debit', qp * _cp, 'quantity', qp),
          jsonb_build_object('account_id', _acc->>'1320', 'station_id', s, 'product_id', _ago, 'debit', qd * _cd, 'quantity', qd),
          jsonb_build_object('account_id', _acc->>'2010', 'station_id', s, 'credit', qp * _cp + qd * _cd)), null);
      end if;

      pd := d - 3;
      if pd > _start and (pd - _start) % 7 = i - 1 then
        select coalesce(sum(public.demo_litres(_base[i], i, 1, g::date)), 0), coalesce(sum(public.demo_litres(_base[i], i, 2, g::date)), 0)
          into qp, qd from generate_series(greatest(pd - 7, _start)::timestamp, (pd - 1)::timestamp, interval '1 day') g;
        perform public.post_journal(_ent, d, 'Supplier payment — ' || _names[i], 'demo_supplier_payment', i || ':' || d, jsonb_build_array(
          jsonb_build_object('account_id', _acc->>'2010', 'station_id', s, 'debit', qp * _cp + qd * _cd),
          jsonb_build_object('account_id', _acc->>'1100', 'station_id', s, 'credit', qp * _cp + qd * _cd)), null);
      end if;

      if extract(day from d) = 10 then
        x := 200000 + 7000 * (abs(hashtext('rep:' || i || ':' || d)) % 100);
        perform public.post_journal(_ent, d, 'Monthly operating expenses — ' || _names[i], 'demo_expenses', i || ':' || d, jsonb_build_array(
          jsonb_build_object('account_id', _acc->>'6010', 'station_id', s, 'debit', 3200000 + 100000 * i),
          jsonb_build_object('account_id', _acc->>'6020', 'station_id', s, 'debit', 800000),
          jsonb_build_object('account_id', _acc->>'6030', 'station_id', s, 'debit', 1500000),
          jsonb_build_object('account_id', _acc->>'6040', 'station_id', s, 'debit', 1000000 + 40000 * i),
          jsonb_build_object('account_id', _acc->>'6050', 'station_id', s, 'debit', 400000),
          jsonb_build_object('account_id', _acc->>'6060', 'station_id', s, 'debit', x),
          jsonb_build_object('account_id', _acc->>'6080', 'station_id', s, 'debit', 300000),
          jsonb_build_object('account_id', _acc->>'6110', 'station_id', s, 'debit', 80000),
          jsonb_build_object('account_id', _acc->>'6170', 'station_id', s, 'debit', 500000),
          jsonb_build_object('account_id', _acc->>'1100', 'station_id', s, 'credit', 3200000 + 100000 * i + 800000 + 1500000 + 1000000 + 40000 * i + 400000 + x + 300000 + 80000 + 500000)), null);
      end if;

      if d = (date_trunc('month', d::timestamp) + interval '1 month - 1 day')::date then
        perform public.post_journal(_ent, d, 'Monthly depreciation — ' || _names[i], 'demo_depreciation', i || ':' || d, jsonb_build_array(
          jsonb_build_object('account_id', _acc->>'6130', 'station_id', s, 'debit', 2200000),
          jsonb_build_object('account_id', _acc->>'1590', 'station_id', s, 'credit', 2200000)), null);
      end if;
    end loop;

    if extract(day from d) = 28 then
      perform public.post_journal(_ent, d, 'Bank facility interest', 'demo_financing', d::text, jsonb_build_array(
        jsonb_build_object('account_id', _acc->>'6160', 'debit', 10000000),
        jsonb_build_object('account_id', _acc->>'1100', 'credit', 10000000)), null);
    end if;
    d := d + 1;
  end loop;

  update public.accounting_periods set status = 'closed', closed_at = now()
   where legal_entity_id = _ent and end_date < date '2026-12-01';
end $$;
revoke execute on function public.seed_demo_organization(), public.demo_litres(numeric, int, int, date) from public, anon, authenticated;
