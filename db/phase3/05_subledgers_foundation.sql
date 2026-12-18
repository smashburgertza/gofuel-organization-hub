-- Phase 3 stage 2 (1 of 3): accounts and posting roles added for the remaining accounting work, approval rules,
-- tax codes, financial accounts (bank and petty cash), customers and suppliers with their documents.
--   * Every journal is still written by post_journal. Each document posts at most once (source "<type>", id of the record).
--   * No tax rate, bank, customer or supplier is assumed: the business enters them.
--   * Money leaving the business (supplier payments) is posted only after a second person approves it.
--   * Application users only read these tables; every change goes through a checked function.

-- ============ 1. ACCOUNTS AND POSTING ROLES ============
create function public.seed_chart_phase3b(_entity uuid) returns void
language sql security definer set search_path = public as $$
  insert into public.chart_of_accounts (organization_id, legal_entity_id, code, name, account_type, subtype, normal_balance, pl_section)
  select e.organization_id, e.id, v.code, v.name, v.account_type, v.subtype, v.normal_balance, v.pl_section
  from public.legal_entities e, (values
    ('1190','Tax on purchases recoverable','asset','tax','debit',null)
  ) as v(code, name, account_type, subtype, normal_balance, pl_section)
  where e.id = _entity
  on conflict (legal_entity_id, code) do nothing
$$;
select public.seed_chart_phase3b(e.id) from public.legal_entities e;

create or replace function public.posting_roles() returns table (role text, label text, per_product boolean, default_code text, sort int)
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
    ('cost_of_sales', 'Cost of sales', true, null, 21),
    ('payable', 'Supplier debts', false, '2010', 22),
    ('purchase_tax_recoverable', 'Tax on purchases', false, '1190', 23),
    ('cash_loss', 'Approved cash losses', false, '6150', 24),
    ('other_income', 'Overs written back and other income', false, '4900', 25),
    ('bank_charges', 'Bank and transfer charges', false, '6110', 26),
    ('retained_earnings', 'Retained earnings', false, '3020', 27)
  ) as v(role, label, per_product, default_code, sort)
$$;

create or replace function public.legal_entity_after_insert() returns trigger
language plpgsql security definer set search_path = public as $$
declare _today date := (now() at time zone 'Africa/Dar_es_Salaam')::date;
begin
  perform public.seed_default_chart(new.id);
  perform public.seed_chart_additions(new.id);
  perform public.seed_chart_phase3(new.id);
  perform public.seed_chart_phase3b(new.id);
  perform public.ensure_periods(new.id, date_trunc('year', _today)::date, (date_trunc('year', _today) + interval '1 year - 1 day')::date);
  perform public.accounting_settings_ensure(new.id);
  return new;
end $$;
-- New roles are mapped to their default accounts. Where a mapping had been confirmed, the confirmation is withdrawn
-- (existing rule), so a person reviews the six new accounts before anything else is posted.
select public.accounting_settings_ensure(e.id) from public.legal_entities e;

-- ============ 2. SMALL HELPERS ============
create function public.fin_today(_org uuid) returns date language sql stable security definer set search_path = public as $$
  select (now() at time zone coalesce((select o.timezone from public.organizations o where o.id = _org), 'Africa/Dar_es_Salaam'))::date
$$;

-- One journal line for a known account, as a one-element array, or nothing when the amount is zero.
create function public.fin_line(_account uuid, _debit numeric, _credit numeric, _station uuid, _memo text) returns jsonb
language plpgsql immutable set search_path = public as $$
begin
  if coalesce(_debit, 0) < 0 or coalesce(_credit, 0) < 0 then raise exception 'A posting amount cannot be negative'; end if;
  if coalesce(_debit, 0) = 0 and coalesce(_credit, 0) = 0 then return '[]'::jsonb; end if;
  return jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('account_id', _account, 'station_id', _station,
    'debit', nullif(round(coalesce(_debit, 0), 2), 0), 'credit', nullif(round(coalesce(_credit, 0), 2), 0), 'memo', _memo)));
end $$;

-- The books must be set up before any document is posted.
create function public.fin_ready(_entity uuid) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.accounting_settings s where s.legal_entity_id = _entity and s.mappings_confirmed_at is not null) then
    raise exception 'The account mapping of this legal entity has not been confirmed yet';
  end if;
end $$;

create function public.fin_amount(_v numeric, _what text default 'The amount') returns numeric language plpgsql immutable set search_path = public as $$
begin
  if _v is null or _v <= 0 then raise exception '% must be greater than zero', _what; end if;
  if round(_v, 2) <> _v then raise exception '% cannot have more than two decimals', _what; end if;
  return _v;
end $$;

-- Reverses the journal of a document. Only the document's own reversal function calls it.
create function public.fin_reverse(_journal uuid, _reason text, _org uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare je public.journal_entries; _lines jsonb;
begin
  if coalesce(btrim(_reason), '') = '' then raise exception 'A reason is required to reverse this'; end if;
  select * into je from public.journal_entries where id = _journal;
  if not found then raise exception 'Nothing has been posted for this record'; end if;
  if je.reversed_by_entry_id is not null then raise exception 'This has already been reversed'; end if;
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('account_id', l.account_id, 'station_id', l.station_id, 'product_id', l.product_id,
           'debit', nullif(l.credit, 0), 'credit', nullif(l.debit, 0), 'quantity', l.quantity, 'memo', l.memo)) order by l.line_no)
    into _lines from public.journal_lines l where l.journal_entry_id = _journal;
  return public.post_journal(je.legal_entity_id, public.fin_today(_org), 'Reversal of journal #' || je.entry_number || ': ' || je.description,
           'reversal', _journal::text, _lines, auth.uid(), btrim(_reason), _journal);
end $$;

-- Journals that belong to a document are reversed from that document, so the document and the ledger stay together.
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
  if _je.source_type in ('expense', 'cash_transfer', 'party_document', 'difference_writeoff') then
    raise exception 'This journal belongs to a recorded document. Reverse it from the screen of that document so that both stay together';
  end if;
  if _je.source_type = 'year_end_close' then raise exception 'A year-end closing entry cannot be reversed here'; end if;
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'account_id', l.account_id, 'station_id', l.station_id, 'product_id', l.product_id,
           'debit', l.credit, 'credit', l.debit, 'quantity', l.quantity, 'memo', l.memo)) order by l.line_no)
    into _lines from public.journal_lines l where l.journal_entry_id = _entry;
  return public.post_journal(_je.legal_entity_id, coalesce(_date, (now() at time zone 'Africa/Dar_es_Salaam')::date),
           'Reversal of journal #' || _je.entry_number || ': ' || _je.description, 'reversal', _entry::text, _lines, auth.uid(), _reason, _entry);
end $$;

-- ============ 3. APPROVAL RULES AND THE RECORD OF APPROVALS ============
create table public.approval_rules (
  legal_entity_id uuid not null, organization_id uuid not null,
  subject text not null check (subject in ('expense', 'cash_transfer', 'supplier_payment', 'difference_writeoff')),
  second_approval_from numeric(20,2) check (second_approval_from > 0),
  updated_at timestamptz not null default now(), updated_by uuid,
  primary key (legal_entity_id, subject),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create index approval_rules_org_idx on public.approval_rules (organization_id);

create table public.finance_approvals (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null,
  subject text not null check (subject in ('expense', 'cash_transfer', 'supplier_payment', 'difference_writeoff')),
  subject_id uuid not null, action text not null check (action in ('approved', 'rejected')),
  actor_id uuid not null, reason text, created_at timestamptz not null default now(),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create unique index finance_approvals_once on public.finance_approvals (subject, subject_id, actor_id) where action = 'approved';
create index finance_approvals_subject_idx on public.finance_approvals (subject, subject_id);
create index finance_approvals_entity_idx on public.finance_approvals (organization_id, legal_entity_id);

create function public.fin_required_approvals(_entity uuid, _subject text, _amount numeric) returns int
language sql stable security definer set search_path = public as $$
  select case when exists (select 1 from public.approval_rules r where r.legal_entity_id = _entity and r.subject = _subject
                              and r.second_approval_from is not null and _amount >= r.second_approval_from) then 2 else 1 end
$$;

-- Records one approval. The person who recorded the item can never approve it, and nobody approves twice.
-- Returns true when the item now has every approval it needs.
create function public.fin_approve(_org uuid, _entity uuid, _subject text, _id uuid, _creator uuid, _amount numeric) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() = _creator then raise exception 'You recorded this yourself. Another person must approve it'; end if;
  if exists (select 1 from public.finance_approvals a where a.subject = _subject and a.subject_id = _id and a.actor_id = auth.uid() and a.action = 'approved') then
    raise exception 'You have already approved this. A second person must give the other approval';
  end if;
  insert into public.finance_approvals (organization_id, legal_entity_id, subject, subject_id, action, actor_id) values (_org, _entity, _subject, _id, 'approved', auth.uid());
  return (select count(*) from public.finance_approvals a where a.subject = _subject and a.subject_id = _id and a.action = 'approved')
         >= public.fin_required_approvals(_entity, _subject, _amount);
end $$;

create function public.save_approval_rule(_entity uuid, _subject text, _second_from numeric) returns void
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities;
begin
  e := public.accounting_entity(_entity, 'finance.configure');
  if _subject not in ('expense', 'cash_transfer', 'supplier_payment', 'difference_writeoff') then raise exception 'Unknown kind of approval'; end if;
  if _second_from is not null then perform public.fin_amount(_second_from, 'The amount from which a second approval is needed'); end if;
  insert into public.approval_rules (legal_entity_id, organization_id, subject, second_approval_from, updated_by)
  values (_entity, e.organization_id, _subject, _second_from, auth.uid())
  on conflict (legal_entity_id, subject) do update set second_approval_from = excluded.second_approval_from, updated_at = now(), updated_by = auth.uid();
end $$;

-- ============ 4. TAX CODES ============
create table public.tax_codes (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null,
  code text not null, name text not null,
  rate_pct numeric(7,4) not null check (rate_pct >= 0 and rate_pct < 100),
  applies_to text not null check (applies_to in ('sales', 'purchases', 'both')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), updated_by uuid,
  unique (legal_entity_id, code), unique (legal_entity_id, id),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create index tax_codes_org_idx on public.tax_codes (organization_id);

create function public.save_tax_code(_entity uuid, _id uuid, _code text, _name text, _rate numeric, _applies text, _active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; t public.tax_codes;
begin
  e := public.accounting_entity(_entity, 'ledger.configure');
  _code := upper(btrim(coalesce(_code, ''))); _name := btrim(coalesce(_name, ''));
  if _code !~ '^[A-Z0-9-]{2,12}$' then raise exception 'Enter a tax code of 2 to 12 letters or digits'; end if;
  if length(_name) < 2 or length(_name) > 80 then raise exception 'Enter a name between 2 and 80 characters'; end if;
  if _rate is null or _rate < 0 or _rate >= 100 then raise exception 'Enter the rate, from 0 to less than 100 percent'; end if;
  if _applies not in ('sales', 'purchases', 'both') then raise exception 'Choose whether the code is for sales, purchases or both'; end if;
  if exists (select 1 from public.tax_codes x where x.legal_entity_id = _entity and x.code = _code and x.id is distinct from _id) then raise exception 'A tax code with this code already exists'; end if;
  if _id is null then
    insert into public.tax_codes (organization_id, legal_entity_id, code, name, rate_pct, applies_to, is_active, updated_by)
    values (e.organization_id, _entity, _code, _name, round(_rate, 4), _applies, coalesce(_active, true), auth.uid()) returning id into _id;
    return _id;
  end if;
  select * into t from public.tax_codes where id = _id and legal_entity_id = _entity for update;
  if not found then raise exception 'Tax code not found'; end if;
  if (t.rate_pct <> round(_rate, 4) or t.code <> _code) and (exists (select 1 from public.party_documents d where d.tax_code_id = t.id) or exists (select 1 from public.expenses x where x.tax_code_id = t.id)) then
    raise exception 'This tax code has been used. Add a new code for a new rate and switch this one off';
  end if;
  update public.tax_codes set code = _code, name = _name, rate_pct = round(_rate, 4), applies_to = _applies, is_active = coalesce(_active, true), updated_at = now(), updated_by = auth.uid() where id = _id;
  return _id;
end $$;

-- Tax inside an amount that includes it. Returns 0 without a code.
create function public.fin_tax(_entity uuid, _tax_code uuid, _amount numeric, _side text) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare t public.tax_codes;
begin
  if _tax_code is null then return 0; end if;
  select * into t from public.tax_codes where id = _tax_code and legal_entity_id = _entity;
  if not found or not t.is_active then raise exception 'Choose an active tax code of this legal entity'; end if;
  if t.applies_to not in (_side, 'both') then raise exception 'The tax code % is not for %', t.code, _side; end if;
  return round(_amount * t.rate_pct / (100 + t.rate_pct), 2);
end $$;

-- ============ 5. FINANCIAL ACCOUNTS (bank and petty cash) ============
create table public.financial_accounts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null,
  kind text not null check (kind in ('bank', 'petty_cash')),
  name text not null, bank_name text, account_number text,
  station_id uuid, account_id uuid not null, is_active boolean not null default true,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid,
  unique (legal_entity_id, id), unique (account_id), unique (legal_entity_id, name),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict,
  foreign key (legal_entity_id, account_id) references public.chart_of_accounts (legal_entity_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index financial_accounts_org_idx on public.financial_accounts (organization_id, legal_entity_id);
create index financial_accounts_station_idx on public.financial_accounts (station_id);

-- Each bank account and petty cash box gets its own ledger account, so its balance can be reconciled on its own.
create function public.save_financial_account(_entity uuid, _id uuid, _kind text, _name text, _bank_name text, _account_number text, _station uuid, _active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; f public.financial_accounts; _acc uuid; _code text; _lo int; _hi int;
begin
  e := public.accounting_entity(_entity, 'cash.configure');
  _name := btrim(coalesce(_name, ''));
  if length(_name) < 2 or length(_name) > 80 then raise exception 'Enter a name between 2 and 80 characters'; end if;
  if _station is not null and not exists (select 1 from public.stations s where s.id = _station and s.legal_entity_id = _entity) then raise exception 'Choose a station of this legal entity'; end if;
  if exists (select 1 from public.financial_accounts x where x.legal_entity_id = _entity and lower(x.name) = lower(_name) and x.id is distinct from _id) then raise exception 'An account with this name already exists'; end if;
  if _id is null then
    if _kind not in ('bank', 'petty_cash') then raise exception 'Choose a bank account or a petty cash box'; end if;
    if _kind = 'bank' and coalesce(btrim(_bank_name), '') = '' then raise exception 'Enter the name of the bank'; end if;
    perform pg_advisory_xact_lock(hashtextextended(_entity::text, 0));
    if _kind = 'bank' then _lo := 1101; _hi := 1149; else _lo := 1021; _hi := 1029; end if;
    select g::text into _code from generate_series(_lo, _hi) g
     where not exists (select 1 from public.chart_of_accounts a where a.legal_entity_id = _entity and a.code = g::text) order by g limit 1;
    if _code is null then raise exception 'No free account code is left for this kind of account. Add the ledger account in the chart of accounts first'; end if;
    insert into public.chart_of_accounts (organization_id, legal_entity_id, code, name, account_type, subtype, normal_balance)
    values (e.organization_id, _entity, _code, _name, 'asset', case _kind when 'bank' then 'bank' else 'cash' end, 'debit') returning id into _acc;
    insert into public.financial_accounts (organization_id, legal_entity_id, kind, name, bank_name, account_number, station_id, account_id, is_active, created_by, updated_by)
    values (e.organization_id, _entity, _kind, _name, nullif(btrim(coalesce(_bank_name, '')), ''), nullif(btrim(coalesce(_account_number, '')), ''), _station, _acc, coalesce(_active, true), auth.uid(), auth.uid())
    returning id into _id;
    return _id;
  end if;
  select * into f from public.financial_accounts where id = _id and legal_entity_id = _entity for update;
  if not found then raise exception 'Account not found'; end if;
  if not coalesce(_active, true) and (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l where l.account_id = f.account_id) <> 0 then
    raise exception 'This account still holds a balance. Move the money out before switching it off';
  end if;
  update public.financial_accounts set name = _name, bank_name = nullif(btrim(coalesce(_bank_name, '')), ''), account_number = nullif(btrim(coalesce(_account_number, '')), ''),
         station_id = _station, is_active = coalesce(_active, true), updated_at = now(), updated_by = auth.uid() where id = _id;
  update public.chart_of_accounts set name = _name where id = f.account_id;
  return _id;
end $$;

-- A usable financial account of the entity, locked for the posting that follows.
create function public.fin_account(_entity uuid, _id uuid) returns public.financial_accounts
language plpgsql security definer set search_path = public as $$
declare f public.financial_accounts;
begin
  select * into f from public.financial_accounts where id = _id and legal_entity_id = _entity for update;
  if not found or not f.is_active then raise exception 'Choose an active bank account or petty cash box of this legal entity'; end if;
  return f;
end $$;

create function public.fin_balance(_account uuid) returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l where l.account_id = _account
$$;

-- A petty cash box cannot pay out more than it holds.
create function public.fin_check_funds(f public.financial_accounts, _out numeric) returns void language plpgsql stable security definer set search_path = public as $$
begin
  if f.kind = 'petty_cash' and public.fin_balance(f.account_id) < _out then
    raise exception '% holds % and cannot pay out %', f.name, public.dec2(public.fin_balance(f.account_id)), public.dec2(_out);
  end if;
end $$;

-- ============ 6. CUSTOMERS AND SUPPLIERS ============
create table public.parties (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null,
  kind text not null check (kind in ('customer', 'supplier')),
  name text not null, tax_identification_number text, phone text, email text,
  payment_terms_days int not null default 0 check (payment_terms_days between 0 and 365),
  is_active boolean not null default true,
  created_at timestamptz not null default now(), created_by uuid, updated_at timestamptz not null default now(), updated_by uuid,
  unique (legal_entity_id, id),
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create unique index parties_name_once on public.parties (legal_entity_id, kind, lower(name));
create index parties_org_idx on public.parties (organization_id, legal_entity_id);

create function public.party_module(_kind text) returns text language sql immutable set search_path = public as $$
  select case _kind when 'customer' then 'customers' when 'supplier' then 'suppliers' end
$$;

create function public.save_party(_entity uuid, _id uuid, _kind text, _name text, _tin text, _phone text, _email text, _terms int, _active boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare e public.legal_entities; p public.parties;
begin
  if _id is not null then select * into p from public.parties where id = _id and legal_entity_id = _entity; if not found then raise exception 'Record not found'; end if; _kind := p.kind; end if;
  if _kind not in ('customer', 'supplier') then raise exception 'Choose a customer or a supplier'; end if;
  e := public.accounting_entity(_entity, public.party_module(_kind) || case when _id is null then '.create' else '.update' end);
  _name := btrim(coalesce(_name, ''));
  if length(_name) < 2 or length(_name) > 120 then raise exception 'Enter a name between 2 and 120 characters'; end if;
  if coalesce(_terms, 0) < 0 or coalesce(_terms, 0) > 365 then raise exception 'Payment terms are between 0 and 365 days'; end if;
  if exists (select 1 from public.parties x where x.legal_entity_id = _entity and x.kind = _kind and lower(x.name) = lower(_name) and x.id is distinct from _id) then
    raise exception 'A % with this name already exists', _kind;
  end if;
  if _id is null then
    insert into public.parties (organization_id, legal_entity_id, kind, name, tax_identification_number, phone, email, payment_terms_days, is_active, created_by, updated_by)
    values (e.organization_id, _entity, _kind, _name, nullif(btrim(coalesce(_tin, '')), ''), nullif(btrim(coalesce(_phone, '')), ''), nullif(btrim(coalesce(_email, '')), ''), coalesce(_terms, 0), coalesce(_active, true), auth.uid(), auth.uid())
    returning id into _id;
  else
    update public.parties set name = _name, tax_identification_number = nullif(btrim(coalesce(_tin, '')), ''), phone = nullif(btrim(coalesce(_phone, '')), ''), email = nullif(btrim(coalesce(_email, '')), ''),
           payment_terms_days = coalesce(_terms, 0), is_active = coalesce(_active, true), updated_at = now(), updated_by = auth.uid() where id = _id;
  end if;
  return _id;
end $$;

-- Invoices and opening balances raise what is owed; payments and credit notes lower it.
create table public.party_documents (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null, party_id uuid not null,
  side text not null check (side in ('receivable', 'payable')),
  doc_type text not null check (doc_type in ('invoice', 'credit_note', 'payment')),
  doc_date date not null, due_date date, number text, description text not null,
  amount numeric(20,2) not null check (amount > 0), tax_amount numeric(20,2) not null default 0 check (tax_amount >= 0),
  tax_code_id uuid, counter_account_id uuid, financial_account_id uuid, station_id uuid,
  status text not null check (status in ('pending', 'posted', 'rejected', 'reversed')),
  journal_entry_id uuid references public.journal_entries (id) on delete restrict,
  reversal_journal_entry_id uuid references public.journal_entries (id) on delete restrict,
  idempotency_key text not null, source_expense_id uuid, pending_allocations jsonb,
  created_by uuid not null, created_at timestamptz not null default now(), posted_by uuid, posted_at timestamptz,
  decided_reason text, reversed_by uuid, reversed_at timestamptz, reversal_reason text,
  unique (legal_entity_id, id), unique (legal_entity_id, idempotency_key),
  check ((doc_type = 'payment') = (financial_account_id is not null)),
  foreign key (legal_entity_id, party_id) references public.parties (legal_entity_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict,
  foreign key (legal_entity_id, tax_code_id) references public.tax_codes (legal_entity_id, id) on delete restrict,
  foreign key (legal_entity_id, counter_account_id) references public.chart_of_accounts (legal_entity_id, id) on delete restrict,
  foreign key (legal_entity_id, financial_account_id) references public.financial_accounts (legal_entity_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id, station_id) references public.stations (organization_id, legal_entity_id, id) on delete restrict
);
create index party_documents_party_idx on public.party_documents (party_id, doc_date);
create index party_documents_entity_idx on public.party_documents (organization_id, legal_entity_id, side, status);
create index party_documents_journal_idx on public.party_documents (journal_entry_id);
create index party_documents_reversal_idx on public.party_documents (reversal_journal_entry_id);
create index party_documents_tax_idx on public.party_documents (legal_entity_id, tax_code_id);
create index party_documents_counter_idx on public.party_documents (legal_entity_id, counter_account_id);
create index party_documents_fin_idx on public.party_documents (legal_entity_id, financial_account_id);
create index party_documents_station_idx on public.party_documents (station_id);

create table public.party_allocations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, legal_entity_id uuid not null,
  credit_document_id uuid not null, invoice_document_id uuid not null,
  amount numeric(20,2) not null check (amount > 0), allocated_on date not null,
  created_by uuid, created_at timestamptz not null default now(), voided_at timestamptz,
  foreign key (legal_entity_id, credit_document_id) references public.party_documents (legal_entity_id, id) on delete restrict,
  foreign key (legal_entity_id, invoice_document_id) references public.party_documents (legal_entity_id, id) on delete restrict,
  foreign key (organization_id, legal_entity_id) references public.legal_entities (organization_id, id) on delete restrict
);
create index party_allocations_credit_idx on public.party_allocations (legal_entity_id, credit_document_id);
create index party_allocations_invoice_idx on public.party_allocations (legal_entity_id, invoice_document_id);
create index party_allocations_org_idx on public.party_allocations (organization_id);

-- What is still open on a document: an invoice not yet settled, or a payment or credit not yet used.
create function public.party_open(_doc uuid, _as_of date default null) returns numeric
language sql stable security definer set search_path = public as $$
  select d.amount - coalesce((select sum(a.amount) from public.party_allocations a
                               where a.voided_at is null and (_as_of is null or a.allocated_on <= _as_of)
                                 and ((d.doc_type = 'invoice' and a.invoice_document_id = d.id) or (d.doc_type <> 'invoice' and a.credit_document_id = d.id))), 0)
    from public.party_documents d where d.id = _doc
$$;

create function public.fin_allocate(_credit public.party_documents, _allocations jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a jsonb; inv public.party_documents; _amt numeric;
begin
  if _allocations is null or jsonb_typeof(_allocations) <> 'array' then return; end if;
  for a in select * from jsonb_array_elements(_allocations) loop
    _amt := public.fin_amount((a->>'amount')::numeric, 'The amount set against an invoice');
    select * into inv from public.party_documents where id = (a->>'document_id')::uuid and legal_entity_id = _credit.legal_entity_id for update;
    if not found or inv.party_id <> _credit.party_id or inv.side <> _credit.side or inv.doc_type <> 'invoice' or inv.status <> 'posted' then
      raise exception 'An amount can only be set against a posted invoice of the same %', case _credit.side when 'receivable' then 'customer' else 'supplier' end;
    end if;
    if _amt > public.party_open(inv.id) then raise exception 'Invoice % has only % open', coalesce(inv.number, 'without a number'), public.dec2(public.party_open(inv.id)); end if;
    if _amt > public.party_open(_credit.id) then raise exception 'Only % of this % is still unused', public.dec2(public.party_open(_credit.id)), replace(_credit.doc_type, '_', ' '); end if;
    insert into public.party_allocations (organization_id, legal_entity_id, credit_document_id, invoice_document_id, amount, allocated_on, created_by)
    values (_credit.organization_id, _credit.legal_entity_id, _credit.id, inv.id, _amt, greatest(_credit.doc_date, inv.doc_date), auth.uid());
  end loop;
end $$;

-- Writes the journal of a party document and marks it posted.
create function public.fin_post_party_document(_doc uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare d public.party_documents; p public.parties; f public.financial_accounts; _lines jsonb; _ctl uuid; _j uuid; _net numeric; _who text;
begin
  select * into d from public.party_documents where id = _doc for update;
  select * into p from public.parties where id = d.party_id;
  perform public.fin_ready(d.legal_entity_id);
  _ctl := public.posting_account(d.legal_entity_id, d.side);
  _net := d.amount - d.tax_amount;
  _who := p.name || coalesce(', ' || d.number, '');
  if d.doc_type = 'payment' then
    f := public.fin_account(d.legal_entity_id, d.financial_account_id);
    if d.side = 'receivable' then
      _lines := public.fin_line(f.account_id, d.amount, 0, null, 'Received from ' || _who) || public.fin_line(_ctl, 0, d.amount, d.station_id, 'Received from ' || _who);
    else
      perform public.fin_check_funds(f, d.amount);
      _lines := public.fin_line(_ctl, d.amount, 0, d.station_id, 'Paid to ' || _who) || public.fin_line(f.account_id, 0, d.amount, null, 'Paid to ' || _who);
    end if;
  elsif (d.side = 'receivable') = (d.doc_type = 'invoice') then
    -- customer invoice, or supplier credit note: the control account is debited
    _lines := public.fin_line(_ctl, d.amount, 0, d.station_id, _who) || public.fin_line(d.counter_account_id, 0, _net, d.station_id, d.description)
           || public.fin_line(public.posting_account(d.legal_entity_id, case d.side when 'receivable' then 'sales_tax_payable' else 'purchase_tax_recoverable' end), 0, d.tax_amount, d.station_id, 'Tax, ' || _who);
  else
    -- supplier invoice, or customer credit note: the control account is credited
    _lines := public.fin_line(d.counter_account_id, _net, 0, d.station_id, d.description)
           || public.fin_line(public.posting_account(d.legal_entity_id, case d.side when 'receivable' then 'sales_tax_payable' else 'purchase_tax_recoverable' end), d.tax_amount, 0, d.station_id, 'Tax, ' || _who)
           || public.fin_line(_ctl, 0, d.amount, d.station_id, _who);
  end if;
  _j := public.post_journal(d.legal_entity_id, d.doc_date,
          case d.side when 'receivable' then 'Customer ' else 'Supplier ' end || replace(d.doc_type, '_', ' ') || ': ' || _who, 'party_document', d.id::text, _lines, auth.uid());
  update public.party_documents set status = 'posted', journal_entry_id = _j, posted_by = auth.uid(), posted_at = now() where id = d.id;
  return _j;
end $$;

-- Records an invoice or a credit note. The amount includes tax when a tax code is chosen.
create function public.record_party_document(_party uuid, _doc_type text, _date date, _due date, _number text, _description text, _amount numeric,
  _account uuid, _tax_code uuid, _station uuid, _key text, _allocations jsonb default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.parties; e public.legal_entities; d public.party_documents; a public.chart_of_accounts; _side text; _tax numeric; _id uuid;
begin
  select * into p from public.parties where id = _party;
  if not found then raise exception 'Record not found'; end if;
  e := public.accounting_entity(p.legal_entity_id, public.party_module(p.kind) || '.post');
  _side := case p.kind when 'customer' then 'receivable' else 'payable' end;
  if coalesce(btrim(_key), '') = '' then raise exception 'A request key is required'; end if;
  select id into _id from public.party_documents where legal_entity_id = p.legal_entity_id and idempotency_key = _key;
  if found then return _id; end if;
  if _doc_type not in ('invoice', 'credit_note') then raise exception 'Choose an invoice or a credit note'; end if;
  if not p.is_active then raise exception '% is switched off', p.name; end if;
  if _date is null then raise exception 'Enter the date of the document'; end if;
  if _date > public.fin_today(e.organization_id) then raise exception 'The date cannot be in the future'; end if;
  if coalesce(btrim(_description), '') = '' then raise exception 'Describe what the document is for'; end if;
  perform public.fin_amount(_amount);
  if _station is not null and not exists (select 1 from public.stations s where s.id = _station and s.legal_entity_id = p.legal_entity_id) then raise exception 'Choose a station of this legal entity'; end if;
  select * into a from public.chart_of_accounts where id = _account and legal_entity_id = p.legal_entity_id and is_active and is_postable;
  if not found then raise exception 'Choose the account the document is for'; end if;
  if a.subtype in ('inventory', 'cash', 'bank', 'receivable') or a.id in (public.posting_account(p.legal_entity_id, 'receivable'), public.posting_account(p.legal_entity_id, 'payable')) then
    raise exception 'The account % cannot be used here. Stock value changes only by posting deliveries, and money accounts only by payments', a.name;
  end if;
  if _doc_type = 'invoice' and _number is not null and btrim(_number) <> '' and exists (select 1 from public.party_documents x
       where x.party_id = p.id and x.doc_type = 'invoice' and x.status in ('pending', 'posted') and lower(x.number) = lower(btrim(_number))) then
    raise exception 'Invoice % of % has already been recorded', btrim(_number), p.name;
  end if;
  _tax := public.fin_tax(p.legal_entity_id, _tax_code, _amount, case _side when 'receivable' then 'sales' else 'purchases' end);
  insert into public.party_documents (organization_id, legal_entity_id, party_id, side, doc_type, doc_date, due_date, number, description, amount, tax_amount, tax_code_id,
    counter_account_id, station_id, status, idempotency_key, created_by)
  values (p.organization_id, p.legal_entity_id, p.id, _side, _doc_type, _date, case when _doc_type = 'invoice' then coalesce(_due, _date + p.payment_terms_days) end,
    nullif(btrim(coalesce(_number, '')), ''), btrim(_description), _amount, _tax, _tax_code, a.id, _station, 'pending', _key, auth.uid())
  returning * into d;
  perform public.fin_post_party_document(d.id);
  if _doc_type = 'credit_note' then perform public.fin_allocate(d, _allocations); end if;
  return d.id;
end $$;

-- Money received from a customer is posted at once. Money paid to a supplier waits for another person's approval.
create function public.record_party_payment(_party uuid, _date date, _amount numeric, _financial_account uuid, _reference text, _key text, _allocations jsonb default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.parties; e public.legal_entities; d public.party_documents; f public.financial_accounts; _side text; _id uuid; a jsonb;
begin
  select * into p from public.parties where id = _party;
  if not found then raise exception 'Record not found'; end if;
  e := public.accounting_entity(p.legal_entity_id, public.party_module(p.kind) || case p.kind when 'customer' then '.post' else '.create' end);
  _side := case p.kind when 'customer' then 'receivable' else 'payable' end;
  if coalesce(btrim(_key), '') = '' then raise exception 'A request key is required'; end if;
  select id into _id from public.party_documents where legal_entity_id = p.legal_entity_id and idempotency_key = _key;
  if found then return _id; end if;
  if _date is null then raise exception 'Enter the date of the payment'; end if;
  if _date > public.fin_today(e.organization_id) then raise exception 'The date cannot be in the future'; end if;
  perform public.fin_amount(_amount);
  f := public.fin_account(p.legal_entity_id, _financial_account);
  if _allocations is not null and jsonb_typeof(_allocations) = 'array' and
     (select coalesce(sum((x->>'amount')::numeric), 0) from jsonb_array_elements(_allocations) x) > _amount then
    raise exception 'The amounts set against invoices are more than the payment';
  end if;
  insert into public.party_documents (organization_id, legal_entity_id, party_id, side, doc_type, doc_date, number, description, amount, financial_account_id, status, idempotency_key, created_by, pending_allocations)
  values (p.organization_id, p.legal_entity_id, p.id, _side, 'payment', _date, nullif(btrim(coalesce(_reference, '')), ''),
    case _side when 'receivable' then 'Payment received into ' else 'Payment from ' end || f.name, _amount, f.id, 'pending', _key, auth.uid(),
    case when _side = 'payable' and jsonb_typeof(_allocations) = 'array' then _allocations end)
  returning * into d;
  if _side = 'receivable' then
    perform public.fin_post_party_document(d.id);
    perform public.fin_allocate(d, _allocations);
  else
    -- checked now so that a mistake is refused at entry, applied when the payment is approved
    for a in select * from jsonb_array_elements(coalesce(_allocations, '[]'::jsonb)) loop
      if not exists (select 1 from public.party_documents i where i.id = (a->>'document_id')::uuid and i.party_id = p.id and i.side = 'payable' and i.doc_type = 'invoice' and i.status = 'posted'
                        and public.party_open(i.id) >= (a->>'amount')::numeric) then
        raise exception 'An amount can only be set against a posted invoice of the same supplier, up to what is open on it';
      end if;
    end loop;
  end if;
  return d.id;
end $$;

create function public.decide_supplier_payment(_doc uuid, _approve boolean, _reason text default null) returns text
language plpgsql security definer set search_path = public as $$
declare d public.party_documents; e public.legal_entities;
begin
  select * into d from public.party_documents where id = _doc for update;
  if not found or d.side <> 'payable' or d.doc_type <> 'payment' then raise exception 'Payment not found'; end if;
  e := public.accounting_entity(d.legal_entity_id, case when _approve then 'suppliers.approve' else 'suppliers.reject' end);
  if d.status <> 'pending' then raise exception 'This payment has already been decided'; end if;
  if not _approve then
    if coalesce(btrim(_reason), '') = '' then raise exception 'A reason is required to reject a payment'; end if;
    insert into public.finance_approvals (organization_id, legal_entity_id, subject, subject_id, action, actor_id, reason) values (d.organization_id, d.legal_entity_id, 'supplier_payment', d.id, 'rejected', auth.uid(), btrim(_reason));
    update public.party_documents set status = 'rejected', decided_reason = btrim(_reason) where id = d.id;
    return 'rejected';
  end if;
  if not public.fin_approve(d.organization_id, d.legal_entity_id, 'supplier_payment', d.id, d.created_by, d.amount) then return 'pending'; end if;
  perform public.fin_post_party_document(d.id);
  select * into d from public.party_documents where id = _doc;
  perform public.fin_allocate(d, d.pending_allocations);
  return 'posted';
end $$;

create function public.allocate_party_credit(_credit uuid, _invoice uuid, _amount numeric) returns void
language plpgsql security definer set search_path = public as $$
declare c public.party_documents; e public.legal_entities;
begin
  select * into c from public.party_documents where id = _credit for update;
  if not found or c.doc_type = 'invoice' or c.status <> 'posted' then raise exception 'Choose a posted payment or credit note'; end if;
  e := public.accounting_entity(c.legal_entity_id, case c.side when 'receivable' then 'customers.post' else 'suppliers.post' end);
  perform public.fin_allocate(c, jsonb_build_array(jsonb_build_object('document_id', _invoice, 'amount', _amount)));
end $$;

create function public.reverse_party_document(_doc uuid, _reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare d public.party_documents; e public.legal_entities; _j uuid;
begin
  select * into d from public.party_documents where id = _doc for update;
  if not found then raise exception 'Document not found'; end if;
  e := public.accounting_entity(d.legal_entity_id, case d.side when 'receivable' then 'customers.reverse' else 'suppliers.reverse' end);
  if d.status <> 'posted' then raise exception 'Only a posted document can be reversed'; end if;
  if d.source_expense_id is not null then raise exception 'This invoice came from an expense. Reverse the expense instead'; end if;
  if d.doc_type = 'invoice' and public.party_open(d.id) <> d.amount then
    raise exception 'Payments or credits have been set against this invoice. Reverse them first';
  end if;
  _j := public.fin_reverse(d.journal_entry_id, _reason, d.organization_id);
  update public.party_allocations set voided_at = now() where credit_document_id = d.id and voided_at is null;
  update public.party_documents set status = 'reversed', reversal_journal_entry_id = _j, reversed_by = auth.uid(), reversed_at = now(), reversal_reason = btrim(_reason) where id = d.id;
  return _j;
end $$;

-- ============ 7. READS ============
create function public.fin_setup(_org uuid, _entity uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _ok boolean := false; _perm text;
begin
  foreach _perm in array array['cash.view', 'expenses.view', 'finance.view', 'customers.view', 'suppliers.view', 'ledger.view'] loop
    begin
      select * into sc from public.finance_scope(_org, _perm, _entity, null);
      if _entity = any(sc.entity_ids) then _ok := true; exit; end if;
    exception when others then null; end;
  end loop;
  if _entity is null or not _ok then raise exception 'Select a legal entity you can view'; end if;
  return jsonb_build_object(
    'currency', (select e.currency_code from public.legal_entities e where e.id = _entity),
    'today', public.fin_today(_org),
    'mapping_confirmed', exists (select 1 from public.accounting_settings s where s.legal_entity_id = _entity and s.mappings_confirmed_at is not null),
    'can', (select jsonb_object_agg(k, public.has_permission(_org, k, _entity)) from unnest(array['cash.create', 'cash.approve', 'cash.reject', 'cash.post', 'cash.reverse', 'cash.configure',
              'expenses.create', 'expenses.approve', 'expenses.reject', 'expenses.post', 'expenses.reverse', 'expenses.configure', 'finance.create', 'finance.approve', 'finance.reject', 'finance.configure',
              'customers.create', 'customers.post', 'customers.reverse', 'suppliers.create', 'suppliers.post', 'suppliers.approve', 'suppliers.reject', 'suppliers.reverse', 'ledger.configure', 'ledger.manage', 'ledger.post']) k),
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name, 'account_type', a.account_type, 'subtype', a.subtype) order by a.code), '[]'::jsonb)
                 from public.chart_of_accounts a where a.legal_entity_id = _entity and a.is_active and a.is_postable),
    'financial_accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'name', f.name, 'bank_name', f.bank_name, 'account_number', f.account_number,
                 'station_id', f.station_id, 'station_name', s.name, 'is_active', f.is_active, 'account_code', a.code, 'balance', public.dec2(public.fin_balance(f.account_id))) order by f.kind, f.name), '[]'::jsonb)
                 from public.financial_accounts f join public.chart_of_accounts a on a.id = f.account_id left join public.stations s on s.id = f.station_id where f.legal_entity_id = _entity),
    'tax_codes', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'code', t.code, 'name', t.name, 'rate_pct', t.rate_pct::text, 'applies_to', t.applies_to, 'is_active', t.is_active) order by t.code), '[]'::jsonb)
                 from public.tax_codes t where t.legal_entity_id = _entity),
    'stations', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.name), '[]'::jsonb) from public.stations s where s.legal_entity_id = _entity),
    'approval_rules', (select coalesce(jsonb_agg(jsonb_build_object('subject', v.subject, 'second_approval_from', public.dec2(r.second_approval_from)) order by v.ord), '[]'::jsonb)
                 from unnest(array['expense', 'cash_transfer', 'supplier_payment', 'difference_writeoff']) with ordinality v(subject, ord)
                 left join public.approval_rules r on r.legal_entity_id = _entity and r.subject = v.subject));
end $$;

create function public.party_list(_org uuid, _entity uuid, _kind text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _side text := case _kind when 'customer' then 'receivable' else 'payable' end;
begin
  if _kind not in ('customer', 'supplier') then raise exception 'Choose customers or suppliers'; end if;
  select * into sc from public.finance_scope(_org, public.party_module(_kind) || '.view', _entity, null);
  if _entity is null or not (_entity = any(sc.entity_ids)) then raise exception 'Select a legal entity you can view'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'tax_identification_number', p.tax_identification_number, 'phone', p.phone, 'email', p.email,
      'payment_terms_days', p.payment_terms_days, 'is_active', p.is_active,
      'balance', public.dec2(coalesce((select sum(case when d.doc_type = 'invoice' then d.amount else -d.amount end) from public.party_documents d where d.party_id = p.id and d.status = 'posted'), 0)),
      'pending', (select count(*) from public.party_documents d where d.party_id = p.id and d.status = 'pending')) order by lower(p.name)), '[]'::jsonb)
    from public.parties p where p.legal_entity_id = _entity and p.kind = _kind);
end $$;

create function public.party_statement(_org uuid, _party uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.parties; sc record;
begin
  select * into p from public.parties where id = _party and organization_id = _org;
  if not found then raise exception 'Record not found'; end if;
  select * into sc from public.finance_scope(_org, public.party_module(p.kind) || '.view', p.legal_entity_id, null);
  if not (p.legal_entity_id = any(sc.entity_ids)) then raise exception 'You do not have access to this information'; end if;
  return jsonb_build_object('id', p.id, 'name', p.name, 'kind', p.kind,
    'balance', public.dec2(coalesce((select sum(case when d.doc_type = 'invoice' then d.amount else -d.amount end) from public.party_documents d where d.party_id = p.id and d.status = 'posted'), 0)),
    'rows', (select coalesce(jsonb_agg(q.j order by q.doc_date desc, q.created_at desc), '[]'::jsonb) from (
        select d.doc_date, d.created_at, jsonb_build_object('id', d.id, 'doc_type', d.doc_type, 'doc_date', d.doc_date, 'due_date', d.due_date, 'number', d.number, 'description', d.description,
          'amount', public.dec2(d.amount), 'tax_amount', public.dec2(d.tax_amount), 'open', public.dec2(case when d.status = 'posted' then public.party_open(d.id) else 0 end), 'status', d.status,
          'entry_number', je.entry_number, 'journal_entry_id', d.journal_entry_id, 'created_by', pr.full_name, 'is_mine', d.created_by = auth.uid(),
          'approvals', (select count(*) from public.finance_approvals fa where fa.subject = 'supplier_payment' and fa.subject_id = d.id and fa.action = 'approved'),
          'approvals_needed', public.fin_required_approvals(d.legal_entity_id, 'supplier_payment', d.amount),
          'from_expense', d.source_expense_id is not null, 'reversal_reason', coalesce(d.reversal_reason, case when d.status = 'rejected' then d.decided_reason end),
          'balance', public.dec2(sum(case when d.status <> 'posted' then 0 when d.doc_type = 'invoice' then d.amount else -d.amount end) over (order by d.doc_date, d.created_at))) as j
        from public.party_documents d left join public.journal_entries je on je.id = d.journal_entry_id left join public.profiles pr on pr.id = d.created_by where d.party_id = p.id) q));
end $$;

-- What is owed, by age past the due date. The control account of the ledger is shown next to it: sales on credit
-- posted from station reports are in the ledger but not yet tied to a named customer.
create function public.party_aging(_org uuid, _entity uuid, _side text, _as_of date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare sc record; _d date; _ctl numeric; _sub numeric;
begin
  if _side not in ('receivable', 'payable') then raise exception 'Choose receivables or payables'; end if;
  select * into sc from public.finance_scope(_org, case _side when 'receivable' then 'customers.view' else 'suppliers.view' end, _entity, null);
  if _entity is null or not (_entity = any(sc.entity_ids)) then raise exception 'Select a legal entity you can view'; end if;
  _d := coalesce(_as_of, public.fin_today(_org));
  select coalesce(sum(case _side when 'receivable' then l.debit - l.credit else l.credit - l.debit end), 0) into _ctl
    from public.journal_lines l join public.account_mappings m on m.account_id = l.account_id and m.legal_entity_id = l.legal_entity_id and m.role = _side
   where l.legal_entity_id = _entity and l.entry_date <= _d;
  return (
    with docs as (
      select d.party_id, d.doc_type, d.due_date, public.party_open(d.id, _d) as open
        from public.party_documents d
       where d.legal_entity_id = _entity and d.side = _side and d.doc_date <= _d and d.journal_entry_id is not null
         and (d.status = 'posted' or (d.status = 'reversed' and (d.reversed_at at time zone 'Africa/Dar_es_Salaam')::date > _d))),
    per as (
      select p.id, p.name,
        coalesce(sum(o.open) filter (where o.doc_type = 'invoice' and o.due_date >= _d), 0) as not_due,
        coalesce(sum(o.open) filter (where o.doc_type = 'invoice' and _d - o.due_date between 1 and 30), 0) as d30,
        coalesce(sum(o.open) filter (where o.doc_type = 'invoice' and _d - o.due_date between 31 and 60), 0) as d60,
        coalesce(sum(o.open) filter (where o.doc_type = 'invoice' and _d - o.due_date between 61 and 90), 0) as d90,
        coalesce(sum(o.open) filter (where o.doc_type = 'invoice' and _d - o.due_date > 90), 0) as older,
        coalesce(sum(o.open) filter (where o.doc_type <> 'invoice'), 0) as unused
      from docs o join public.parties p on p.id = o.party_id group by p.id, p.name)
    select jsonb_build_object('as_of', _d, 'currency', (select e.currency_code from public.legal_entities e where e.id = _entity),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('party_id', r.id, 'name', r.name, 'not_due', public.dec2(r.not_due), 'd30', public.dec2(r.d30), 'd60', public.dec2(r.d60),
                 'd90', public.dec2(r.d90), 'older', public.dec2(r.older), 'unused', public.dec2(r.unused),
                 'balance', public.dec2(r.not_due + r.d30 + r.d60 + r.d90 + r.older - r.unused)) order by lower(r.name))
               from per r where r.not_due + r.d30 + r.d60 + r.d90 + r.older <> 0 or r.unused <> 0), '[]'::jsonb),
      'totals', (select jsonb_build_object('not_due', public.dec2(coalesce(sum(r.not_due), 0)), 'd30', public.dec2(coalesce(sum(r.d30), 0)), 'd60', public.dec2(coalesce(sum(r.d60), 0)),
                 'd90', public.dec2(coalesce(sum(r.d90), 0)), 'older', public.dec2(coalesce(sum(r.older), 0)), 'unused', public.dec2(coalesce(sum(r.unused), 0)),
                 'balance', public.dec2(coalesce(sum(r.not_due + r.d30 + r.d60 + r.d90 + r.older - r.unused), 0)),
                 'ledger', public.dec2(_ctl), 'not_assigned', public.dec2(_ctl - coalesce(sum(r.not_due + r.d30 + r.d60 + r.d90 + r.older - r.unused), 0))) from per r)));
end $$;

-- ============ 8. GRANTS, RLS, AUDIT ============
revoke all on public.approval_rules, public.finance_approvals, public.tax_codes, public.financial_accounts, public.parties, public.party_documents, public.party_allocations from public, anon, authenticated;
grant select on public.approval_rules, public.finance_approvals, public.tax_codes, public.financial_accounts, public.parties, public.party_documents, public.party_allocations to authenticated;
grant all on public.approval_rules, public.finance_approvals, public.tax_codes, public.financial_accounts, public.parties, public.party_documents, public.party_allocations to service_role;
alter table public.approval_rules enable row level security;
alter table public.finance_approvals enable row level security;
alter table public.tax_codes enable row level security;
alter table public.financial_accounts enable row level security;
alter table public.parties enable row level security;
alter table public.party_documents enable row level security;
alter table public.party_allocations enable row level security;
create policy approval_rules_select on public.approval_rules for select to authenticated
  using (organization_id in (select public.perm_org_ids('finance.view')) or legal_entity_id in (select public.perm_entity_ids('finance.view')));
create policy finance_approvals_select on public.finance_approvals for select to authenticated
  using (organization_id in (select public.perm_org_ids('finance.view')) or legal_entity_id in (select public.perm_entity_ids('finance.view')));
create policy tax_codes_select on public.tax_codes for select to authenticated
  using (organization_id in (select public.perm_org_ids('finance.view')) or legal_entity_id in (select public.perm_entity_ids('finance.view')));
create policy financial_accounts_select on public.financial_accounts for select to authenticated
  using (organization_id in (select public.perm_org_ids('cash.view')) or legal_entity_id in (select public.perm_entity_ids('cash.view')));
create policy parties_select on public.parties for select to authenticated
  using ((kind = 'customer' and (organization_id in (select public.perm_org_ids('customers.view')) or legal_entity_id in (select public.perm_entity_ids('customers.view'))))
      or (kind = 'supplier' and (organization_id in (select public.perm_org_ids('suppliers.view')) or legal_entity_id in (select public.perm_entity_ids('suppliers.view')))));
create policy party_documents_select on public.party_documents for select to authenticated
  using ((side = 'receivable' and (organization_id in (select public.perm_org_ids('customers.view')) or legal_entity_id in (select public.perm_entity_ids('customers.view'))))
      or (side = 'payable' and (organization_id in (select public.perm_org_ids('suppliers.view')) or legal_entity_id in (select public.perm_entity_ids('suppliers.view')))));
create policy party_allocations_select on public.party_allocations for select to authenticated
  using (organization_id in (select public.perm_org_ids('finance.view')) or legal_entity_id in (select public.perm_entity_ids('finance.view')));
create trigger audit_approval_rules after insert or update or delete on public.approval_rules for each row execute function public.audit_row();
create trigger audit_finance_approvals after insert or update or delete on public.finance_approvals for each row execute function public.audit_row();
create trigger audit_tax_codes after insert or update or delete on public.tax_codes for each row execute function public.audit_row();
create trigger audit_financial_accounts after insert or update or delete on public.financial_accounts for each row execute function public.audit_row();
create trigger audit_parties after insert or update or delete on public.parties for each row execute function public.audit_row();
create trigger audit_party_documents after insert or update or delete on public.party_documents for each row execute function public.audit_row();
create trigger audit_party_allocations after insert or update or delete on public.party_allocations for each row execute function public.audit_row();

revoke execute on function public.seed_chart_phase3b(uuid), public.fin_today(uuid), public.fin_line(uuid, numeric, numeric, uuid, text), public.fin_ready(uuid), public.fin_amount(numeric, text),
  public.fin_reverse(uuid, text, uuid), public.fin_required_approvals(uuid, text, numeric), public.fin_approve(uuid, uuid, text, uuid, uuid, numeric), public.fin_tax(uuid, uuid, numeric, text),
  public.fin_account(uuid, uuid), public.fin_balance(uuid), public.fin_check_funds(public.financial_accounts, numeric), public.party_module(text), public.party_open(uuid, date),
  public.fin_allocate(public.party_documents, jsonb), public.fin_post_party_document(uuid) from public, anon, authenticated;
revoke execute on function public.save_approval_rule(uuid, text, numeric), public.save_tax_code(uuid, uuid, text, text, numeric, text, boolean),
  public.save_financial_account(uuid, uuid, text, text, text, text, uuid, boolean), public.save_party(uuid, uuid, text, text, text, text, text, int, boolean),
  public.record_party_document(uuid, text, date, date, text, text, numeric, uuid, uuid, uuid, text, jsonb), public.record_party_payment(uuid, date, numeric, uuid, text, text, jsonb),
  public.decide_supplier_payment(uuid, boolean, text), public.allocate_party_credit(uuid, uuid, numeric), public.reverse_party_document(uuid, text),
  public.fin_setup(uuid, uuid), public.party_list(uuid, uuid, text), public.party_statement(uuid, uuid), public.party_aging(uuid, uuid, text, date) from public, anon;
grant execute on function public.save_approval_rule(uuid, text, numeric), public.save_tax_code(uuid, uuid, text, text, numeric, text, boolean),
  public.save_financial_account(uuid, uuid, text, text, text, text, uuid, boolean), public.save_party(uuid, uuid, text, text, text, text, text, int, boolean),
  public.record_party_document(uuid, text, date, date, text, text, numeric, uuid, uuid, uuid, text, jsonb), public.record_party_payment(uuid, date, numeric, uuid, text, text, jsonb),
  public.decide_supplier_payment(uuid, boolean, text), public.allocate_party_credit(uuid, uuid, numeric), public.reverse_party_document(uuid, text),
  public.fin_setup(uuid, uuid), public.party_list(uuid, uuid, text), public.party_statement(uuid, uuid), public.party_aging(uuid, uuid, text, date) to authenticated, service_role;
