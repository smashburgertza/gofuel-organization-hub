-- Phase 3 stage 2 (2 of 3): movements of money between cash and bank, bank statements and their reconciliation,
-- expenses with approval, and the write-off of differences under review.
--   * Sales money is never posted here: fuel sales and cash custody stay with the operational postings. A transfer
--     only moves money that the ledger already holds from one place to another.
--   * The person who records a transfer, an expense or a write-off can never approve it.
--   * A bank statement line never posts anything. It is matched to ledger lines that people recorded.

-- ============ 1. MOVEMENTS OF MONEY ============
create table public.cash_transfers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null,
  transfer_date date not null,
  from_account_id uuid, from_role text check (from_role in ('station_cash', 'cash_in_transit', 'mobile_money_clearing', 'card_clearing', 'bank_transfer_clearing', 'electronic_clearing')),
  to_account_id uuid, to_role text check (to_role in ('station_cash', 'cash_in_transit')),
  station_id uuid,
  amount numeric(20,2) not null check (amount > 0), charges numeric(20,2) not null default 0 check (charges >= 0),
  reference text, note text,
  status text not null default 'pending' check (status in ('pending', 'approved', 'posted', 'rejected', 'reversed')),
  journal_entry_id uuid references public.journal_entries (id) on delete restrict,
  reversal_journal_entry_id uuid references public.journal_entries (id) on delete restrict,
  idempotency_key text not null,
  created_by uuid not null, created_at timestamptz not null default now(), posted_by uuid, posted_at timestamptz,
  decided_reason text, reversed_by uuid, reversed_at timestamptz, reversal_reason text,
  unique (legal_entity_id, id), unique (legal_entity_id, idempotency_key),
  check ((from_account_id is null) <> (from_role is null)), check ((to_account_id is null) <> (to_role is null)),
  check (charges < amount), check (from_account_id is distinct from to_account_id or from_account_id is null),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict,
  foreign key (legal_entity_id, from_account_id) references public.financial_accounts (legal_entity_id, id) on delete restrict,
  foreign key (legal_entity_id, to_account_id) references public.financial_accounts (legal_entity_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index cash_transfers_entity_idx on public.cash_transfers (organization_id, legal_entity_id, status, transfer_date);
create index cash_transfers_from_idx on public.cash_transfers (legal_entity_id, from_account_id);
create index cash_transfers_to_idx on public.cash_transfers (legal_entity_id, to_account_id);
create index cash_transfers_station_idx on public.cash_transfers (station_id);
create index cash_transfers_journal_idx on public.cash_transfers (journal_entry_id);
create index cash_transfers_reversal_idx on public.cash_transfers (reversal_journal_entry_id);

create function public.cash_side_label(_entity uuid, _account uuid, _role text, _station uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when _account is not null then (select f.name from public.financial_accounts f where f.id = _account)
              else (select r.label from public.posting_roles() r where r.role = _role) || coalesce(', ' || (select s.name from public.stations s where s.id = _station), '') end
$$;

create function public.request_cash_transfer(_entity uuid, _date date, _from_account uuid, _from_role text, _to_account uuid, _to_role text, _station uuid,
  _amount numeric, _charges numeric, _reference text, _note text, _key text) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; _id uuid;
begin
  e := public.accounting_entity(_entity, 'cash.create');
  if coalesce(btrim(_key), '') = '' then raise exception 'A request key is required'; end if;
  select id into _id from public.cash_transfers where legal_entity_id = _entity and idempotency_key = _key;
  if found then return _id; end if;
  if _date is null then raise exception 'Enter the date of the movement'; end if;
  if _date > public.fin_today(e.organization_id) then raise exception 'The date cannot be in the future'; end if;
  perform public.fin_amount(_amount);
  _charges := coalesce(_charges, 0);
  if _charges < 0 or round(_charges, 2) <> _charges or _charges >= _amount then raise exception 'Charges must be less than the amount moved'; end if;
  if (_from_account is null) = (_from_role is null) then raise exception 'Choose where the money comes from'; end if;
  if (_to_account is null) = (_to_role is null) then raise exception 'Choose where the money goes'; end if;
  if _from_role is not null and _from_role not in ('station_cash', 'cash_in_transit', 'mobile_money_clearing', 'card_clearing', 'bank_transfer_clearing', 'electronic_clearing') then raise exception 'Choose where the money comes from'; end if;
  if _to_role is not null and _to_role not in ('station_cash', 'cash_in_transit') then raise exception 'Choose where the money goes'; end if;
  if _from_account is not null and _from_account = _to_account then raise exception 'The money must move between two different places'; end if;
  if _from_role is not null and _from_role = _to_role then raise exception 'The money must move between two different places'; end if;
  if _from_account is not null then perform public.fin_account(_entity, _from_account); end if;
  if _to_account is not null then perform public.fin_account(_entity, _to_account); end if;
  if _station is not null and not exists (select 1 from public.stations s where s.id = _station and s.legal_entity_id = _entity) then raise exception 'Choose a station of this legal entity'; end if;
  if (_from_role = 'station_cash' or _to_role = 'station_cash') and _station is null then raise exception 'Choose the station whose cash is moved'; end if;
  insert into public.cash_transfers (organization_id, legal_entity_id, transfer_date, from_account_id, from_role, to_account_id, to_role, station_id, amount, charges, reference, note, idempotency_key, created_by)
  values (e.organization_id, _entity, _date, _from_account, _from_role, _to_account, _to_role, _station, _amount, _charges,
    nullif(btrim(coalesce(_reference, '')), ''), nullif(btrim(coalesce(_note, '')), ''), _key, auth.uid())
  returning id into _id;
  return _id;
end $$;

create function public.fin_post_cash_transfer(_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare t public.cash_transfers; f public.financial_accounts; g public.financial_accounts; _from uuid; _to uuid; _j uuid; _bal numeric; _what text;
begin
  select * into t from public.cash_transfers where id = _id for update;
  perform public.fin_ready(t.legal_entity_id);
  _what := public.cash_side_label(t.legal_entity_id, t.from_account_id, t.from_role, t.station_id) || ' to ' || public.cash_side_label(t.legal_entity_id, t.to_account_id, t.to_role, t.station_id);
  if t.from_account_id is not null then
    f := public.fin_account(t.legal_entity_id, t.from_account_id); _from := f.account_id;
    perform public.fin_check_funds(f, t.amount);
  else
    _from := public.posting_account(t.legal_entity_id, t.from_role);
    -- money can only be moved out of a place that holds it in the ledger
    select coalesce(sum(l.debit - l.credit), 0) into _bal from public.journal_lines l
     where l.account_id = _from and (t.station_id is null or l.station_id = t.station_id);
    if _bal < t.amount then
      raise exception 'The ledger holds % in "%" and % cannot be moved out. Post the station reports first',
        public.dec2(_bal), public.cash_side_label(t.legal_entity_id, null, t.from_role, t.station_id), public.dec2(t.amount);
    end if;
  end if;
  if t.to_account_id is not null then g := public.fin_account(t.legal_entity_id, t.to_account_id); _to := g.account_id;
  else _to := public.posting_account(t.legal_entity_id, t.to_role); end if;
  _j := public.post_journal(t.legal_entity_id, t.transfer_date, 'Money moved: ' || _what, 'cash_transfer', t.id::text,
          public.fin_line(_to, t.amount - t.charges, 0, case when t.to_role is not null then t.station_id end, coalesce(t.reference, _what))
       || public.fin_line(public.posting_account(t.legal_entity_id, 'bank_charges'), t.charges, 0, t.station_id, 'Charges, ' || _what)
       || public.fin_line(_from, 0, t.amount, case when t.from_role is not null then t.station_id end, coalesce(t.reference, _what)), auth.uid());
  update public.cash_transfers set status = 'posted', journal_entry_id = _j, posted_by = auth.uid(), posted_at = now() where id = t.id;
  return _j;
end $$;

-- Approval by another person. The movement is posted with the last approval when that person may post; otherwise it waits for posting.
create function public.decide_cash_transfer(_id uuid, _approve boolean, _reason text default null) returns text
language plpgsql security definer set search_path = public as $$
declare t public.cash_transfers; e public.legal_entities;
begin
  select * into t from public.cash_transfers where id = _id for update;
  if not found then raise exception 'Movement not found'; end if;
  e := public.accounting_entity(t.legal_entity_id, case when _approve then 'cash.approve' else 'cash.reject' end);
  if t.status <> 'pending' then raise exception 'This movement has already been decided'; end if;
  if not _approve then
    if coalesce(btrim(_reason), '') = '' then raise exception 'A reason is required to reject a movement of money'; end if;
    insert into public.finance_approvals (organization_id, legal_entity_id, subject, subject_id, action, actor_id, reason) values (t.organization_id, t.legal_entity_id, 'cash_transfer', t.id, 'rejected', auth.uid(), btrim(_reason));
    update public.cash_transfers set status = 'rejected', decided_reason = btrim(_reason) where id = t.id;
    return 'rejected';
  end if;
  if not public.fin_approve(t.organization_id, t.legal_entity_id, 'cash_transfer', t.id, t.created_by, t.amount) then return 'pending'; end if;
  update public.cash_transfers set status = 'approved' where id = t.id;
  if public.has_permission(t.organization_id, 'cash.post', t.legal_entity_id) then perform public.fin_post_cash_transfer(t.id); return 'posted'; end if;
  return 'approved';
end $$;

create function public.post_cash_transfer(_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare t public.cash_transfers; e public.legal_entities;
begin
  select * into t from public.cash_transfers where id = _id for update;
  if not found then raise exception 'Movement not found'; end if;
  e := public.accounting_entity(t.legal_entity_id, 'cash.post');
  if t.status = 'posted' then return t.journal_entry_id; end if;
  if t.status <> 'approved' then raise exception 'Only an approved movement of money can be posted'; end if;
  return public.fin_post_cash_transfer(t.id);
end $$;

create function public.reverse_cash_transfer(_id uuid, _reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare t public.cash_transfers; e public.legal_entities; _j uuid;
begin
  select * into t from public.cash_transfers where id = _id for update;
  if not found then raise exception 'Movement not found'; end if;
  e := public.accounting_entity(t.legal_entity_id, 'cash.reverse');
  if t.status <> 'posted' then raise exception 'Only a posted movement of money can be reversed'; end if;
  if exists (select 1 from public.bank_line_matches m join public.journal_lines l on l.id = m.journal_line_id where l.journal_entry_id = t.journal_entry_id) then
    raise exception 'This movement is matched to a bank statement line. Remove the match first';
  end if;
  _j := public.fin_reverse(t.journal_entry_id, _reason, t.organization_id);
  update public.cash_transfers set status = 'reversed', reversal_journal_entry_id = _j, reversed_by = auth.uid(), reversed_at = now(), reversal_reason = btrim(_reason) where id = t.id;
  return _j;
end $$;

-- ============ 2. BANK STATEMENTS AND RECONCILIATION ============
create table public.bank_statement_imports (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, financial_account_id uuid not null,
  file_name text not null, line_count int not null, skipped_count int not null default 0,
  imported_by uuid not null, imported_at timestamptz not null default now(),
  unique (legal_entity_id, id),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict,
  foreign key (legal_entity_id, financial_account_id) references public.financial_accounts (legal_entity_id, id) on delete restrict
);
create index bank_statement_imports_account_idx on public.bank_statement_imports (legal_entity_id, financial_account_id);
create index bank_statement_imports_org_idx on public.bank_statement_imports (organization_id);

create table public.bank_statement_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, financial_account_id uuid not null, import_id uuid not null,
  line_date date not null, description text not null, reference text,
  amount numeric(20,2) not null check (amount <> 0),
  dedupe_key text not null,
  status text not null default 'unmatched' check (status in ('unmatched', 'matched')),
  matched_by uuid, matched_at timestamptz,
  unique (financial_account_id, dedupe_key), unique (legal_entity_id, id),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict,
  foreign key (legal_entity_id, financial_account_id) references public.financial_accounts (legal_entity_id, id) on delete restrict,
  foreign key (legal_entity_id, import_id) references public.bank_statement_imports (legal_entity_id, id) on delete restrict
);
create index bank_statement_lines_account_idx on public.bank_statement_lines (legal_entity_id, financial_account_id, line_date);
create index bank_statement_lines_import_idx on public.bank_statement_lines (legal_entity_id, import_id);
create index bank_statement_lines_org_idx on public.bank_statement_lines (organization_id);

create table public.bank_line_matches (
  statement_line_id uuid not null references public.bank_statement_lines (id) on delete cascade,
  journal_line_id uuid not null unique references public.journal_lines (id) on delete restrict,
  organization_id uuid not null, legal_entity_id uuid not null,
  primary key (statement_line_id, journal_line_id),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create index bank_line_matches_org_idx on public.bank_line_matches (organization_id, legal_entity_id);

-- Lines: [{date, description, reference, amount}] with money received as a positive amount and money paid out as negative.
-- A line already imported for the account (same date, amount, reference, description and position among equals) is skipped.
create function public.import_bank_statement(_account uuid, _file_name text, _lines jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f public.financial_accounts; e public.legal_entities; _imp uuid; _n int; _total int;
begin
  select * into f from public.financial_accounts where id = _account;
  if not found or f.kind <> 'bank' then raise exception 'Choose a bank account'; end if;
  e := public.accounting_entity(f.legal_entity_id, 'cash.create');
  if _lines is null or jsonb_typeof(_lines) <> 'array' or jsonb_array_length(_lines) = 0 then raise exception 'The file has no statement lines'; end if;
  _total := jsonb_array_length(_lines);
  if _total > 2000 then raise exception 'Import at most 2,000 lines at a time'; end if;
  if exists (select 1 from jsonb_array_elements(_lines) x where (x->>'date') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(btrim(x->>'description'), '') = ''
               or (x->>'amount') !~ '^-?\d+(\.\d{1,2})?$' or (x->>'amount')::numeric = 0) then
    raise exception 'Every line needs a date (YYYY-MM-DD), a description and an amount other than zero with at most two decimals';
  end if;
  if exists (select 1 from jsonb_array_elements(_lines) x where (x->>'date')::date > public.fin_today(e.organization_id)) then raise exception 'A statement line cannot be dated in the future'; end if;
  insert into public.bank_statement_imports (organization_id, legal_entity_id, financial_account_id, file_name, line_count, imported_by)
  values (f.organization_id, f.legal_entity_id, f.id, coalesce(nullif(btrim(coalesce(_file_name, '')), ''), 'statement'), 0, auth.uid()) returning id into _imp;
  with src as (
    select (x->>'date')::date d, btrim(x->>'description') descr, nullif(btrim(coalesce(x->>'reference', '')), '') ref, (x->>'amount')::numeric amt, ord
      from jsonb_array_elements(_lines) with ordinality t(x, ord)),
  keyed as (
    select s.*, md5(s.d::text || '|' || s.amt::text || '|' || coalesce(lower(s.ref), '') || '|' || lower(s.descr) || '|' ||
             row_number() over (partition by s.d, s.amt, coalesce(lower(s.ref), ''), lower(s.descr) order by s.ord)) k from src s),
  ins as (
    insert into public.bank_statement_lines (organization_id, legal_entity_id, financial_account_id, import_id, line_date, description, reference, amount, dedupe_key)
    select f.organization_id, f.legal_entity_id, f.id, _imp, k.d, k.descr, k.ref, k.amt, k.k from keyed k order by k.ord
    on conflict (financial_account_id, dedupe_key) do nothing returning 1)
  select count(*) into _n from ins;
  update public.bank_statement_imports set line_count = _n, skipped_count = _total - _n where id = _imp;
  return jsonb_build_object('import_id', _imp, 'imported', _n, 'skipped', _total - _n);
end $$;

-- Ties one statement line to the ledger lines of the same bank account that make it up. The amounts must agree exactly.
create function public.match_bank_line(_line uuid, _journal_lines uuid[]) returns void
language plpgsql security definer set search_path = public as $$
declare s public.bank_statement_lines; f public.financial_accounts; e public.legal_entities; _sum numeric; _n int;
begin
  select * into s from public.bank_statement_lines where id = _line for update;
  if not found then raise exception 'Statement line not found'; end if;
  e := public.accounting_entity(s.legal_entity_id, 'cash.post');
  select * into f from public.financial_accounts where id = s.financial_account_id;
  if s.status = 'matched' then raise exception 'This statement line is already matched'; end if;
  if coalesce(cardinality(_journal_lines), 0) = 0 then raise exception 'Choose the ledger lines that make up this statement line'; end if;
  select count(*), coalesce(sum(l.debit - l.credit), 0) into _n, _sum from public.journal_lines l
   where l.id = any(_journal_lines) and l.account_id = f.account_id
     and not exists (select 1 from public.bank_line_matches m where m.journal_line_id = l.id);
  if _n <> cardinality(_journal_lines) then raise exception 'A chosen ledger line does not belong to % or is already matched', f.name; end if;
  if _sum <> s.amount then raise exception 'The ledger lines add up to % but the statement line is %', public.dec2(_sum), public.dec2(s.amount); end if;
  insert into public.bank_line_matches (statement_line_id, journal_line_id, organization_id, legal_entity_id)
  select s.id, x, s.organization_id, s.legal_entity_id from unnest(_journal_lines) x;
  update public.bank_statement_lines set status = 'matched', matched_by = auth.uid(), matched_at = now() where id = s.id;
end $$;

create function public.unmatch_bank_line(_line uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s public.bank_statement_lines; e public.legal_entities;
begin
  select * into s from public.bank_statement_lines where id = _line for update;
  if not found then raise exception 'Statement line not found'; end if;
  e := public.accounting_entity(s.legal_entity_id, 'cash.post');
  delete from public.bank_line_matches where statement_line_id = s.id;
  update public.bank_statement_lines set status = 'unmatched', matched_by = null, matched_at = null where id = s.id;
end $$;

create function public.bank_reconciliation(_org uuid, _account uuid, _as_of date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f public.financial_accounts; sc record; _d date; _ledger numeric; _stmt_unmatched numeric; _ledger_unmatched numeric;
begin
  select * into f from public.financial_accounts where id = _account and organization_id = _org;
  if not found then raise exception 'Account not found'; end if;
  select * into sc from public.finance_scope(_org, 'cash.view', f.legal_entity_id, null);
  if not (f.legal_entity_id = any(sc.entity_ids)) then raise exception 'You do not have access to this information'; end if;
  _d := coalesce(_as_of, public.fin_today(_org));
  select coalesce(sum(l.debit - l.credit), 0) into _ledger from public.journal_lines l where l.account_id = f.account_id and l.entry_date <= _d;
  select coalesce(sum(s.amount), 0) into _stmt_unmatched from public.bank_statement_lines s where s.financial_account_id = f.id and s.status = 'unmatched' and s.line_date <= _d;
  select coalesce(sum(l.debit - l.credit), 0) into _ledger_unmatched from public.journal_lines l
   where l.account_id = f.account_id and l.entry_date <= _d and not exists (select 1 from public.bank_line_matches m where m.journal_line_id = l.id);
  return jsonb_build_object('account', jsonb_build_object('id', f.id, 'name', f.name, 'bank_name', f.bank_name, 'account_number', f.account_number), 'as_of', _d,
    'currency', (select e.currency_code from public.legal_entities e where e.id = f.legal_entity_id),
    'can_match', public.has_permission(_org, 'cash.post', f.legal_entity_id), 'can_import', public.has_permission(_org, 'cash.create', f.legal_entity_id),
    'ledger_balance', public.dec2(_ledger), 'ledger_unmatched', public.dec2(_ledger_unmatched), 'statement_unmatched', public.dec2(_stmt_unmatched),
    -- what the bank should show once every ledger line has reached it and every statement line is in the ledger
    'expected_bank_balance', public.dec2(_ledger - _ledger_unmatched + _stmt_unmatched),
    'statement_count', (select count(*) from public.bank_statement_lines s where s.financial_account_id = f.id and s.line_date <= _d),
    'matched_count', (select count(*) from public.bank_statement_lines s where s.financial_account_id = f.id and s.line_date <= _d and s.status = 'matched'),
    'last_statement_date', (select max(s.line_date) from public.bank_statement_lines s where s.financial_account_id = f.id),
    'statement_lines', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'line_date', s.line_date, 'description', s.description, 'reference', s.reference, 'amount', public.dec2(s.amount), 'status', s.status,
          'matched_to', (select string_agg('#' || je.entry_number, ', ' order by je.entry_number) from public.bank_line_matches m join public.journal_lines l on l.id = m.journal_line_id join public.journal_entries je on je.id = l.journal_entry_id where m.statement_line_id = s.id))
          order by (s.status = 'unmatched') desc, s.line_date desc, s.id), '[]'::jsonb)
        from (select * from public.bank_statement_lines x where x.financial_account_id = f.id and x.line_date <= _d order by (x.status = 'unmatched') desc, x.line_date desc limit 300) s),
    'ledger_lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'entry_date', l.entry_date, 'entry_number', je.entry_number, 'journal_entry_id', je.id, 'description', je.description, 'memo', l.memo,
          'amount', public.dec2(l.debit - l.credit)) order by l.entry_date desc, je.entry_number desc), '[]'::jsonb)
        from public.journal_lines l join public.journal_entries je on je.id = l.journal_entry_id
       where l.account_id = f.account_id and l.entry_date <= _d and not exists (select 1 from public.bank_line_matches m where m.journal_line_id = l.id)));
end $$;

-- ============ 3. EXPENSES ============
create table public.expense_categories (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null,
  name text not null, account_id uuid not null, is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), updated_by uuid,
  unique (legal_entity_id, id),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict,
  foreign key (legal_entity_id, account_id) references public.chart_of_accounts (legal_entity_id, id) on delete restrict
);
create unique index expense_categories_name_once on public.expense_categories (legal_entity_id, lower(name));
create index expense_categories_account_idx on public.expense_categories (legal_entity_id, account_id);
create index expense_categories_org_idx on public.expense_categories (organization_id);

create table public.expense_templates (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null,
  name text not null, category_id uuid not null, station_id uuid, payee text not null,
  amount numeric(20,2) not null check (amount > 0), day_of_month int not null check (day_of_month between 1 and 28),
  is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), updated_by uuid,
  unique (legal_entity_id, id),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict,
  foreign key (legal_entity_id, category_id) references public.expense_categories (legal_entity_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index expense_templates_category_idx on public.expense_templates (legal_entity_id, category_id);
create index expense_templates_station_idx on public.expense_templates (station_id);
create index expense_templates_org_idx on public.expense_templates (organization_id);

create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  expense_number bigint generated always as identity,
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid,
  category_id uuid not null, expense_date date not null,
  amount numeric(20,2) not null check (amount > 0), tax_amount numeric(20,2) not null default 0 check (tax_amount >= 0), tax_code_id uuid,
  payee text not null, reference text, description text not null,
  paid_from text not null check (paid_from in ('account', 'station_cash', 'on_credit')),
  financial_account_id uuid, party_id uuid,
  status text not null default 'draft' check (status in ('draft', 'submitted', 'approved', 'posted', 'rejected', 'reversed')),
  duplicate_note text, template_id uuid, template_month date,
  journal_entry_id uuid references public.journal_entries (id) on delete restrict,
  reversal_journal_entry_id uuid references public.journal_entries (id) on delete restrict,
  party_document_id uuid,
  created_by uuid not null, created_at timestamptz not null default now(), submitted_at timestamptz, posted_by uuid, posted_at timestamptz,
  decided_reason text, reversed_by uuid, reversed_at timestamptz, reversal_reason text,
  unique (legal_entity_id, id), unique (template_id, template_month),
  check ((paid_from = 'account') = (financial_account_id is not null)), check ((paid_from = 'on_credit') = (party_id is not null)),
  check (paid_from <> 'station_cash' or station_id is not null),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict,
  foreign key (legal_entity_id, category_id) references public.expense_categories (legal_entity_id, id) on delete restrict,
  foreign key (legal_entity_id, tax_code_id) references public.tax_codes (legal_entity_id, id) on delete restrict,
  foreign key (legal_entity_id, financial_account_id) references public.financial_accounts (legal_entity_id, id) on delete restrict,
  foreign key (legal_entity_id, party_id) references public.parties (legal_entity_id, id) on delete restrict,
  foreign key (legal_entity_id, template_id) references public.expense_templates (legal_entity_id, id) on delete restrict,
  foreign key (legal_entity_id, party_document_id) references public.party_documents (legal_entity_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index expenses_entity_idx on public.expenses (organization_id, legal_entity_id, status, expense_date);
create index expenses_station_idx on public.expenses (station_id);
create index expenses_category_idx on public.expenses (legal_entity_id, category_id);
create index expenses_tax_idx on public.expenses (legal_entity_id, tax_code_id);
create index expenses_fin_idx on public.expenses (legal_entity_id, financial_account_id);
create index expenses_party_idx on public.expenses (legal_entity_id, party_id);
create index expenses_party_doc_idx on public.expenses (legal_entity_id, party_document_id);
create index expenses_journal_idx on public.expenses (journal_entry_id);
create index expenses_reversal_idx on public.expenses (reversal_journal_entry_id);
create index expenses_dup_idx on public.expenses (legal_entity_id, lower(payee), amount);

create function public.save_expense_category(_entity uuid, _id uuid, _name text, _account uuid, _active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities;
begin
  e := public.accounting_entity(_entity, 'expenses.configure');
  _name := btrim(coalesce(_name, ''));
  if length(_name) < 2 or length(_name) > 80 then raise exception 'Enter a name between 2 and 80 characters'; end if;
  if not exists (select 1 from public.chart_of_accounts a where a.id = _account and a.legal_entity_id = _entity and a.is_active and a.is_postable and a.account_type = 'expense') then
    raise exception 'Choose an active expense account of this legal entity';
  end if;
  if exists (select 1 from public.expense_categories x where x.legal_entity_id = _entity and lower(x.name) = lower(_name) and x.id is distinct from _id) then raise exception 'A category with this name already exists'; end if;
  if _id is null then
    insert into public.expense_categories (organization_id, legal_entity_id, name, account_id, is_active, updated_by) values (e.organization_id, _entity, _name, _account, coalesce(_active, true), auth.uid()) returning id into _id;
  else
    update public.expense_categories set name = _name, account_id = _account, is_active = coalesce(_active, true), updated_at = now(), updated_by = auth.uid() where id = _id and legal_entity_id = _entity;
    if not found then raise exception 'Category not found'; end if;
  end if;
  return _id;
end $$;

create function public.save_expense_template(_entity uuid, _id uuid, _name text, _category uuid, _station uuid, _payee text, _amount numeric, _day int, _active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities;
begin
  e := public.accounting_entity(_entity, 'expenses.configure');
  _name := btrim(coalesce(_name, '')); _payee := btrim(coalesce(_payee, ''));
  if length(_name) < 2 or length(_name) > 80 then raise exception 'Enter a name between 2 and 80 characters'; end if;
  if _payee = '' then raise exception 'Enter who is paid'; end if;
  perform public.fin_amount(_amount);
  if _day is null or _day < 1 or _day > 28 then raise exception 'Choose a day of the month from 1 to 28'; end if;
  if not exists (select 1 from public.expense_categories c where c.id = _category and c.legal_entity_id = _entity and c.is_active) then raise exception 'Choose an active expense category'; end if;
  if _station is not null and not exists (select 1 from public.stations s where s.id = _station and s.legal_entity_id = _entity) then raise exception 'Choose a station of this legal entity'; end if;
  if _id is null then
    insert into public.expense_templates (organization_id, legal_entity_id, name, category_id, station_id, payee, amount, day_of_month, is_active, updated_by)
    values (e.organization_id, _entity, _name, _category, _station, _payee, _amount, _day, coalesce(_active, true), auth.uid()) returning id into _id;
  else
    update public.expense_templates set name = _name, category_id = _category, station_id = _station, payee = _payee, amount = _amount, day_of_month = _day, is_active = coalesce(_active, true), updated_at = now(), updated_by = auth.uid()
     where id = _id and legal_entity_id = _entity;
    if not found then raise exception 'Recurring expense not found'; end if;
  end if;
  return _id;
end $$;

-- Earlier expenses that look like the same one: same payee and amount within 7 days, or the same receipt number of the same payee.
create function public.expense_duplicates(_entity uuid, _self uuid, _payee text, _amount numeric, _date date, _reference text) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'expense_number', x.expense_number, 'expense_date', x.expense_date, 'payee', x.payee, 'amount', public.dec2(x.amount), 'reference', x.reference, 'status', x.status) order by x.expense_date desc), '[]'::jsonb)
    from public.expenses x
   where x.legal_entity_id = _entity and x.id is distinct from _self and x.status not in ('rejected', 'reversed') and lower(x.payee) = lower(btrim(_payee))
     and ((x.amount = _amount and abs(x.expense_date - _date) <= 7)
       or (coalesce(btrim(_reference), '') <> '' and lower(x.reference) = lower(btrim(_reference))))
$$;

-- Records an expense as a draft, or changes a draft. A station manager may record for the station; the amount includes tax.
create function public.save_expense(_entity uuid, _id uuid, _station uuid, _category uuid, _date date, _amount numeric, _tax_code uuid, _payee text, _reference text,
  _description text, _paid_from text, _financial_account uuid, _party uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; x public.expenses; _tax numeric;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into e from public.legal_entities where id = _entity;
  if not found then raise exception 'You do not have access to this legal entity'; end if;
  if _station is not null and not exists (select 1 from public.stations s where s.id = _station and s.legal_entity_id = _entity) then raise exception 'Choose a station of this legal entity'; end if;
  if not public.has_permission(e.organization_id, case when _id is null then 'expenses.create' else 'expenses.update' end, _entity, _station) then raise exception 'You are not allowed to record expenses here'; end if;
  _payee := btrim(coalesce(_payee, ''));
  if _date is null then raise exception 'Enter the date of the expense'; end if;
  if _date > public.fin_today(e.organization_id) then raise exception 'The date cannot be in the future'; end if;
  perform public.fin_amount(_amount);
  if _payee = '' then raise exception 'Enter who was paid'; end if;
  if coalesce(btrim(_description), '') = '' then raise exception 'Describe what the expense was for'; end if;
  if not exists (select 1 from public.expense_categories c where c.id = _category and c.legal_entity_id = _entity and c.is_active) then raise exception 'Choose an active expense category'; end if;
  if _paid_from not in ('account', 'station_cash', 'on_credit') then raise exception 'Choose how the expense is paid'; end if;
  if _paid_from = 'account' then perform public.fin_account(_entity, _financial_account); else _financial_account := null; end if;
  if _paid_from = 'on_credit' then
    if not exists (select 1 from public.parties p where p.id = _party and p.legal_entity_id = _entity and p.kind = 'supplier' and p.is_active) then raise exception 'Choose the supplier who is owed'; end if;
  else _party := null; end if;
  if _paid_from = 'station_cash' and _station is null then raise exception 'Choose the station whose cash paid for it'; end if;
  _tax := public.fin_tax(_entity, _tax_code, _amount, 'purchases');
  if _id is null then
    insert into public.expenses (organization_id, legal_entity_id, station_id, category_id, expense_date, amount, tax_amount, tax_code_id, payee, reference, description, paid_from, financial_account_id, party_id, created_by)
    values (e.organization_id, _entity, _station, _category, _date, _amount, _tax, _tax_code, _payee, nullif(btrim(coalesce(_reference, '')), ''), btrim(_description), _paid_from, _financial_account, _party, auth.uid())
    returning * into x;
  else
    select * into x from public.expenses where id = _id and legal_entity_id = _entity for update;
    if not found then raise exception 'Expense not found'; end if;
    if x.status <> 'draft' then raise exception 'Only a draft can be changed'; end if;
    if x.created_by <> auth.uid() then raise exception 'Only the person who recorded a draft can change it'; end if;
    update public.expenses set station_id = _station, category_id = _category, expense_date = _date, amount = _amount, tax_amount = _tax, tax_code_id = _tax_code, payee = _payee,
           reference = nullif(btrim(coalesce(_reference, '')), ''), description = btrim(_description), paid_from = _paid_from, financial_account_id = _financial_account, party_id = _party
     where id = _id returning * into x;
  end if;
  return jsonb_build_object('id', x.id, 'expense_number', x.expense_number, 'duplicates', public.expense_duplicates(_entity, x.id, x.payee, x.amount, x.expense_date, x.reference));
end $$;

create function public.expense_from_template(_template uuid, _month date) returns uuid
language plpgsql security definer set search_path = public as $$
declare t public.expense_templates; e public.legal_entities; _m date := date_trunc('month', _month)::date; _id uuid; _d date;
begin
  select * into t from public.expense_templates where id = _template;
  if not found then raise exception 'Recurring expense not found'; end if;
  select * into e from public.legal_entities where id = t.legal_entity_id;
  if not public.has_permission(e.organization_id, 'expenses.create', t.legal_entity_id, t.station_id) then raise exception 'You are not allowed to record expenses here'; end if;
  if not t.is_active then raise exception 'This recurring expense is switched off'; end if;
  if _m is null or _m > public.fin_today(e.organization_id) then raise exception 'Choose this month or an earlier one'; end if;
  if exists (select 1 from public.expenses x where x.template_id = t.id and x.template_month = _m) then raise exception '% has already been recorded for %', t.name, to_char(_m, 'FMMonth YYYY'); end if;
  _d := least(_m + (t.day_of_month - 1), public.fin_today(e.organization_id));
  insert into public.expenses (organization_id, legal_entity_id, station_id, category_id, expense_date, amount, payee, description, paid_from, financial_account_id, template_id, template_month, created_by)
  select t.organization_id, t.legal_entity_id, t.station_id, t.category_id, _d, t.amount, t.payee, t.name || ', ' || to_char(_m, 'FMMonth YYYY'), 'account', f.id, t.id, _m, auth.uid()
    from (select f.id from public.financial_accounts f where f.legal_entity_id = t.legal_entity_id and f.is_active order by (f.kind = 'bank') desc, f.created_at limit 1) f
  returning id into _id;
  if _id is null then raise exception 'Add a bank account or a petty cash box before recording recurring expenses'; end if;
  return _id;
end $$;

create function public.submit_expense(_id uuid, _duplicate_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare x public.expenses;
begin
  select * into x from public.expenses where id = _id for update;
  if not found or x.created_by <> auth.uid() then raise exception 'Only the person who recorded an expense can send it for approval'; end if;
  if x.status <> 'draft' then raise exception 'This expense has already been sent for approval'; end if;
  if jsonb_array_length(public.expense_duplicates(x.legal_entity_id, x.id, x.payee, x.amount, x.expense_date, x.reference)) > 0 and coalesce(btrim(_duplicate_note), '') = '' then
    raise exception 'A similar expense is already recorded. Explain why this is not the same expense before sending it';
  end if;
  update public.expenses set status = 'submitted', submitted_at = now(), duplicate_note = nullif(btrim(coalesce(_duplicate_note, '')), '') where id = x.id;
end $$;

create function public.fin_post_expense(_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare x public.expenses; c public.expense_categories; f public.financial_accounts; _credit uuid; _j uuid; _doc uuid; _bal numeric; _memo text;
begin
  select * into x from public.expenses where id = _id for update;
  select * into c from public.expense_categories where id = x.category_id;
  perform public.fin_ready(x.legal_entity_id);
  _memo := x.payee || coalesce(', ' || x.reference, '') || ': ' || x.description;
  if x.paid_from = 'account' then
    f := public.fin_account(x.legal_entity_id, x.financial_account_id); perform public.fin_check_funds(f, x.amount); _credit := f.account_id;
  elsif x.paid_from = 'on_credit' then
    _credit := public.posting_account(x.legal_entity_id, 'payable');
  else
    -- paid from station cash: the money already left the till through the station report, into "awaiting classification"
    _credit := public.posting_account(x.legal_entity_id, 'station_expenses');
    select coalesce(sum(l.debit - l.credit), 0) into _bal from public.journal_lines l where l.account_id = _credit and l.station_id = x.station_id;
    if _bal < x.amount then
      raise exception 'Only % of station cash expenses of this station are awaiting classification. Post the station report that paid for this expense first', public.dec2(_bal);
    end if;
  end if;
  _j := public.post_journal(x.legal_entity_id, x.expense_date, 'Expense #' || x.expense_number || ': ' || c.name || ', ' || x.payee, 'expense', x.id::text,
          public.fin_line(c.account_id, x.amount - x.tax_amount, 0, x.station_id, _memo)
       || public.fin_line(public.posting_account(x.legal_entity_id, 'purchase_tax_recoverable'), x.tax_amount, 0, x.station_id, 'Tax, ' || x.payee)
       || public.fin_line(_credit, 0, x.amount, case when x.paid_from = 'account' then null else x.station_id end, _memo), auth.uid());
  if x.paid_from = 'on_credit' then
    insert into public.party_documents (organization_id, legal_entity_id, party_id, side, doc_type, doc_date, due_date, number, description, amount, tax_amount, tax_code_id,
      counter_account_id, station_id, status, journal_entry_id, idempotency_key, source_expense_id, created_by, posted_by, posted_at)
    select x.organization_id, x.legal_entity_id, p.id, 'payable', 'invoice', x.expense_date, x.expense_date + p.payment_terms_days, x.reference, 'Expense #' || x.expense_number || ': ' || x.description,
      x.amount, x.tax_amount, x.tax_code_id, c.account_id, x.station_id, 'posted', _j, 'expense:' || x.id, x.id, x.created_by, auth.uid(), now()
      from public.parties p where p.id = x.party_id returning id into _doc;
  end if;
  update public.expenses set status = 'posted', journal_entry_id = _j, party_document_id = _doc, posted_by = auth.uid(), posted_at = now() where id = x.id;
  return _j;
end $$;

create function public.decide_expense(_id uuid, _approve boolean, _reason text default null) returns text
language plpgsql security definer set search_path = public as $$
declare x public.expenses;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into x from public.expenses where id = _id for update;
  if not found or not public.has_permission(x.organization_id, case when _approve then 'expenses.approve' else 'expenses.reject' end, x.legal_entity_id, x.station_id) then
    raise exception 'You are not allowed to decide this expense';
  end if;
  if x.status <> 'submitted' then raise exception 'Only an expense waiting for approval can be decided'; end if;
  if not _approve then
    if coalesce(btrim(_reason), '') = '' then raise exception 'A reason is required to reject an expense'; end if;
    insert into public.finance_approvals (organization_id, legal_entity_id, subject, subject_id, action, actor_id, reason) values (x.organization_id, x.legal_entity_id, 'expense', x.id, 'rejected', auth.uid(), btrim(_reason));
    update public.expenses set status = 'rejected', decided_reason = btrim(_reason) where id = x.id;
    return 'rejected';
  end if;
  if not public.fin_approve(x.organization_id, x.legal_entity_id, 'expense', x.id, x.created_by, x.amount) then return 'submitted'; end if;
  update public.expenses set status = 'approved' where id = x.id;
  if public.has_permission(x.organization_id, 'expenses.post', x.legal_entity_id) then perform public.fin_post_expense(x.id); return 'posted'; end if;
  return 'approved';
end $$;

create function public.post_expense(_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare x public.expenses; e public.legal_entities;
begin
  select * into x from public.expenses where id = _id for update;
  if not found then raise exception 'Expense not found'; end if;
  e := public.accounting_entity(x.legal_entity_id, 'expenses.post');
  if x.status = 'posted' then return x.journal_entry_id; end if;
  if x.status <> 'approved' then raise exception 'Only an approved expense can be posted'; end if;
  return public.fin_post_expense(x.id);
end $$;

create function public.reverse_expense(_id uuid, _reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare x public.expenses; e public.legal_entities; _j uuid;
begin
  select * into x from public.expenses where id = _id for update;
  if not found then raise exception 'Expense not found'; end if;
  e := public.accounting_entity(x.legal_entity_id, 'expenses.reverse');
  if x.status <> 'posted' then raise exception 'Only a posted expense can be reversed'; end if;
  if x.party_document_id is not null and public.party_open(x.party_document_id) <> x.amount then
    raise exception 'The supplier has already been paid for this expense. Reverse the payment first';
  end if;
  if exists (select 1 from public.bank_line_matches m join public.journal_lines l on l.id = m.journal_line_id where l.journal_entry_id = x.journal_entry_id) then
    raise exception 'This expense is matched to a bank statement line. Remove the match first';
  end if;
  _j := public.fin_reverse(x.journal_entry_id, _reason, x.organization_id);
  update public.party_documents set status = 'reversed', reversal_journal_entry_id = _j, reversed_by = auth.uid(), reversed_at = now(), reversal_reason = btrim(_reason) where id = x.party_document_id;
  update public.expenses set status = 'reversed', reversal_journal_entry_id = _j, reversed_by = auth.uid(), reversed_at = now(), reversal_reason = btrim(_reason) where id = x.id;
  return _j;
end $$;

-- ============ 4. WRITE-OFF OF DIFFERENCES UNDER REVIEW ============
create table public.difference_writeoffs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, station_id uuid not null,
  kind text not null check (kind in ('cash_shortage', 'stock_shortage', 'over')),
  writeoff_date date not null, amount numeric(20,2) not null check (amount > 0),
  case_id uuid references public.discrepancy_cases (id) on delete restrict, reason text not null,
  status text not null default 'pending' check (status in ('pending', 'posted', 'rejected', 'reversed')),
  journal_entry_id uuid references public.journal_entries (id) on delete restrict,
  reversal_journal_entry_id uuid references public.journal_entries (id) on delete restrict,
  created_by uuid not null, created_at timestamptz not null default now(), posted_by uuid, posted_at timestamptz,
  decided_reason text, reversed_by uuid, reversed_at timestamptz, reversal_reason text,
  unique (legal_entity_id, id),
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index difference_writeoffs_entity_idx on public.difference_writeoffs (organization_id, legal_entity_id, status);
create index difference_writeoffs_station_idx on public.difference_writeoffs (station_id);
create index difference_writeoffs_case_idx on public.difference_writeoffs (case_id);
create index difference_writeoffs_journal_idx on public.difference_writeoffs (journal_entry_id);
create index difference_writeoffs_reversal_idx on public.difference_writeoffs (reversal_journal_entry_id);

-- Balance of "differences under review" of a station: positive = shortages not yet explained, negative = overs.
create function public.fin_difference_balance(_entity uuid, _station uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l
    join public.account_mappings m on m.account_id = l.account_id and m.legal_entity_id = l.legal_entity_id and m.role = 'differences_under_review'
   where l.legal_entity_id = _entity and l.station_id = _station
$$;

create function public.request_difference_writeoff(_station uuid, _kind text, _date date, _amount numeric, _case uuid, _reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare s public.stations; e public.legal_entities; _id uuid; _bal numeric; _pending numeric;
begin
  select * into s from public.stations where id = _station;
  if not found then raise exception 'Station not found'; end if;
  e := public.accounting_entity(s.legal_entity_id, 'finance.create');
  if _kind not in ('cash_shortage', 'stock_shortage', 'over') then raise exception 'Choose what is written off'; end if;
  if _date is null or _date > public.fin_today(e.organization_id) then raise exception 'Enter a date that is not in the future'; end if;
  perform public.fin_amount(_amount);
  if length(btrim(coalesce(_reason, ''))) < 10 then raise exception 'Explain the write-off in at least 10 characters'; end if;
  if _case is not null and not exists (select 1 from public.discrepancy_cases c where c.id = _case and c.station_id = _station) then raise exception 'Choose a case of this station'; end if;
  _bal := public.fin_difference_balance(s.legal_entity_id, _station);
  select coalesce(sum(case when w.kind = 'over' then -w.amount else w.amount end), 0) into _pending from public.difference_writeoffs w where w.station_id = _station and w.status = 'pending';
  if _kind = 'over' and -(_bal - _pending) < _amount then raise exception 'Only % of overs are under review at %', public.dec2(greatest(-(_bal - _pending), 0)), s.name; end if;
  if _kind <> 'over' and (_bal - _pending) < _amount then raise exception 'Only % of shortages are under review at %', public.dec2(greatest(_bal - _pending, 0)), s.name; end if;
  insert into public.difference_writeoffs (organization_id, legal_entity_id, station_id, kind, writeoff_date, amount, case_id, reason, created_by)
  values (s.organization_id, s.legal_entity_id, s.id, _kind, _date, _amount, _case, btrim(_reason), auth.uid()) returning id into _id;
  return _id;
end $$;

create function public.decide_difference_writeoff(_id uuid, _approve boolean, _reason text default null) returns text
language plpgsql security definer set search_path = public as $$
declare w public.difference_writeoffs; e public.legal_entities; _j uuid; _rev uuid; _other uuid;
begin
  select * into w from public.difference_writeoffs where id = _id for update;
  if not found then raise exception 'Write-off not found'; end if;
  e := public.accounting_entity(w.legal_entity_id, case when _approve then 'finance.approve' else 'finance.reject' end);
  if w.status <> 'pending' then raise exception 'This write-off has already been decided'; end if;
  if not _approve then
    if coalesce(btrim(_reason), '') = '' then raise exception 'A reason is required to reject a write-off'; end if;
    insert into public.finance_approvals (organization_id, legal_entity_id, subject, subject_id, action, actor_id, reason) values (w.organization_id, w.legal_entity_id, 'difference_writeoff', w.id, 'rejected', auth.uid(), btrim(_reason));
    update public.difference_writeoffs set status = 'rejected', decided_reason = btrim(_reason) where id = w.id;
    return 'rejected';
  end if;
  if not public.fin_approve(w.organization_id, w.legal_entity_id, 'difference_writeoff', w.id, w.created_by, w.amount) then return 'pending'; end if;
  perform public.fin_ready(w.legal_entity_id);
  _rev := public.posting_account(w.legal_entity_id, 'differences_under_review');
  _other := public.posting_account(w.legal_entity_id, case w.kind when 'cash_shortage' then 'cash_loss' when 'stock_shortage' then 'stock_loss' else 'other_income' end);
  _j := public.post_journal(w.legal_entity_id, w.writeoff_date,
          case w.kind when 'over' then 'Over written back: ' else 'Shortage written off: ' end || (select s.name from public.stations s where s.id = w.station_id), 'difference_writeoff', w.id::text,
          case when w.kind = 'over' then public.fin_line(_rev, w.amount, 0, w.station_id, w.reason) || public.fin_line(_other, 0, w.amount, w.station_id, w.reason)
               else public.fin_line(_other, w.amount, 0, w.station_id, w.reason) || public.fin_line(_rev, 0, w.amount, w.station_id, w.reason) end, auth.uid(), w.reason);
  update public.difference_writeoffs set status = 'posted', journal_entry_id = _j, posted_by = auth.uid(), posted_at = now() where id = w.id;
  return 'posted';
end $$;

create function public.reverse_difference_writeoff(_id uuid, _reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare w public.difference_writeoffs; e public.legal_entities; _j uuid;
begin
  select * into w from public.difference_writeoffs where id = _id for update;
  if not found then raise exception 'Write-off not found'; end if;
  e := public.accounting_entity(w.legal_entity_id, 'ledger.reverse');
  if w.status <> 'posted' then raise exception 'Only a posted write-off can be reversed'; end if;
  _j := public.fin_reverse(w.journal_entry_id, _reason, w.organization_id);
  update public.difference_writeoffs set status = 'reversed', reversal_journal_entry_id = _j, reversed_by = auth.uid(), reversed_at = now(), reversal_reason = btrim(_reason) where id = w.id;
  return _j;
end $$;

-- ============ 5. GRANTS, RLS, AUDIT ============
revoke all on public.cash_transfers, public.bank_statement_imports, public.bank_statement_lines, public.bank_line_matches, public.expense_categories, public.expense_templates, public.expenses, public.difference_writeoffs from public, anon, authenticated;
grant select on public.cash_transfers, public.bank_statement_imports, public.bank_statement_lines, public.bank_line_matches, public.expense_categories, public.expense_templates, public.expenses, public.difference_writeoffs to authenticated;
grant all on public.cash_transfers, public.bank_statement_imports, public.bank_statement_lines, public.bank_line_matches, public.expense_categories, public.expense_templates, public.expenses, public.difference_writeoffs to service_role;
alter table public.cash_transfers enable row level security;
alter table public.bank_statement_imports enable row level security;
alter table public.bank_statement_lines enable row level security;
alter table public.bank_line_matches enable row level security;
alter table public.expense_categories enable row level security;
alter table public.expense_templates enable row level security;
alter table public.expenses enable row level security;
alter table public.difference_writeoffs enable row level security;
create policy cash_transfers_select on public.cash_transfers for select to authenticated
  using (organization_id in (select public.perm_org_ids('cash.view')) or legal_entity_id in (select public.perm_entity_ids('cash.view')) or station_id in (select public.perm_station_ids('cash.view')));
create policy bank_statement_imports_select on public.bank_statement_imports for select to authenticated
  using (organization_id in (select public.perm_org_ids('cash.view')) or legal_entity_id in (select public.perm_entity_ids('cash.view')));
create policy bank_statement_lines_select on public.bank_statement_lines for select to authenticated
  using (organization_id in (select public.perm_org_ids('cash.view')) or legal_entity_id in (select public.perm_entity_ids('cash.view')));
create policy bank_line_matches_select on public.bank_line_matches for select to authenticated
  using (organization_id in (select public.perm_org_ids('cash.view')) or legal_entity_id in (select public.perm_entity_ids('cash.view')));
create policy expense_categories_select on public.expense_categories for select to authenticated
  using (organization_id in (select public.user_org_ids()));
create policy expense_templates_select on public.expense_templates for select to authenticated
  using (organization_id in (select public.perm_org_ids('expenses.view')) or legal_entity_id in (select public.perm_entity_ids('expenses.view')) or station_id in (select public.perm_station_ids('expenses.view')));
create policy expenses_select on public.expenses for select to authenticated
  using (organization_id in (select public.perm_org_ids('expenses.view')) or legal_entity_id in (select public.perm_entity_ids('expenses.view')) or station_id in (select public.perm_station_ids('expenses.view')));
create policy difference_writeoffs_select on public.difference_writeoffs for select to authenticated
  using (organization_id in (select public.perm_org_ids('finance.view')) or legal_entity_id in (select public.perm_entity_ids('finance.view')));
create trigger audit_cash_transfers after insert or update or delete on public.cash_transfers for each row execute function public.audit_row();
create trigger audit_bank_statement_imports after insert or update or delete on public.bank_statement_imports for each row execute function public.audit_row();
create trigger audit_bank_line_matches after insert or delete on public.bank_line_matches for each row execute function public.audit_row();
create trigger audit_expense_categories after insert or update or delete on public.expense_categories for each row execute function public.audit_row();
create trigger audit_expense_templates after insert or update or delete on public.expense_templates for each row execute function public.audit_row();
create trigger audit_expenses after insert or update or delete on public.expenses for each row execute function public.audit_row();
create trigger audit_difference_writeoffs after insert or update or delete on public.difference_writeoffs for each row execute function public.audit_row();

revoke execute on function public.cash_side_label(uuid, uuid, text, uuid), public.fin_post_cash_transfer(uuid), public.expense_duplicates(uuid, uuid, text, numeric, date, text),
  public.fin_post_expense(uuid), public.fin_difference_balance(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.request_cash_transfer(uuid, date, uuid, text, uuid, text, uuid, numeric, numeric, text, text, text), public.decide_cash_transfer(uuid, boolean, text),
  public.post_cash_transfer(uuid), public.reverse_cash_transfer(uuid, text), public.import_bank_statement(uuid, text, jsonb), public.match_bank_line(uuid, uuid[]), public.unmatch_bank_line(uuid),
  public.bank_reconciliation(uuid, uuid, date), public.save_expense_category(uuid, uuid, text, uuid, boolean), public.save_expense_template(uuid, uuid, text, uuid, uuid, text, numeric, int, boolean),
  public.save_expense(uuid, uuid, uuid, uuid, date, numeric, uuid, text, text, text, text, uuid, uuid), public.expense_from_template(uuid, date), public.submit_expense(uuid, text),
  public.decide_expense(uuid, boolean, text), public.post_expense(uuid), public.reverse_expense(uuid, text), public.request_difference_writeoff(uuid, text, date, numeric, uuid, text),
  public.decide_difference_writeoff(uuid, boolean, text), public.reverse_difference_writeoff(uuid, text) from public, anon;
grant execute on function public.request_cash_transfer(uuid, date, uuid, text, uuid, text, uuid, numeric, numeric, text, text, text), public.decide_cash_transfer(uuid, boolean, text),
  public.post_cash_transfer(uuid), public.reverse_cash_transfer(uuid, text), public.import_bank_statement(uuid, text, jsonb), public.match_bank_line(uuid, uuid[]), public.unmatch_bank_line(uuid),
  public.bank_reconciliation(uuid, uuid, date), public.save_expense_category(uuid, uuid, text, uuid, boolean), public.save_expense_template(uuid, uuid, text, uuid, uuid, text, numeric, int, boolean),
  public.save_expense(uuid, uuid, uuid, uuid, date, numeric, uuid, text, text, text, text, uuid, uuid), public.expense_from_template(uuid, date), public.submit_expense(uuid, text),
  public.decide_expense(uuid, boolean, text), public.post_expense(uuid), public.reverse_expense(uuid, text), public.request_difference_writeoff(uuid, text, date, numeric, uuid, text),
  public.decide_difference_writeoff(uuid, boolean, text), public.reverse_difference_writeoff(uuid, text) to authenticated, service_role;
