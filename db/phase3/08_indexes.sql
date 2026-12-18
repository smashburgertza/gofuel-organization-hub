-- Phase 3 stage 2: indexes for the foreign keys of the new tables (no change to access or behaviour).
create index bank_statement_imports_entity_idx on public.bank_statement_imports (organization_id, legal_entity_id);
create index bank_statement_lines_entity_idx on public.bank_statement_lines (organization_id, legal_entity_id);
create index cash_transfers_station_fk_idx on public.cash_transfers (organization_id, legal_entity_id, station_id);
create index difference_writeoffs_station_fk_idx on public.difference_writeoffs (organization_id, legal_entity_id, station_id);
create index expense_categories_entity_idx on public.expense_categories (organization_id, legal_entity_id);
create index expense_templates_entity_idx on public.expense_templates (organization_id, legal_entity_id);
create index expense_templates_station_fk_idx on public.expense_templates (organization_id, legal_entity_id, station_id);
create index expenses_station_fk_idx on public.expenses (organization_id, legal_entity_id, station_id);
create index expenses_template_idx on public.expenses (legal_entity_id, template_id);
create index bank_line_matches_statement_idx on public.bank_line_matches (statement_line_id);
create index tax_codes_entity_idx on public.tax_codes (organization_id, legal_entity_id);
create index parties_entity_idx on public.parties (organization_id, legal_entity_id);
create index party_documents_station_fk_idx on public.party_documents (organization_id, legal_entity_id, station_id);
create index party_allocations_entity_idx on public.party_allocations (organization_id, legal_entity_id);
create index financial_accounts_station_fk_idx on public.financial_accounts (organization_id, legal_entity_id, station_id);
create index financial_accounts_account_idx on public.financial_accounts (legal_entity_id, account_id);
create index approval_rules_entity_idx on public.approval_rules (organization_id, legal_entity_id);
