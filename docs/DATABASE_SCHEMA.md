# Database schema

## Built in Phase 1
| Domain | Tables |
| --- | --- |
| Tenancy | `organizations`, `legal_entities`, `stations`, `profiles`, `organization_members`, `station_assignments`, `invitations` |
| Access | `roles`, `permissions`, `role_permissions`, `member_roles`, `platform_admins`, `platform_admin_grants` |
| Ledger core | `fuel_products`, `chart_of_accounts`, `accounting_periods`, `journal_entries`, `journal_lines`, `posting_events` |
| Platform | `subscription_plans`, `subscriptions`, `feature_flags`, `audit_logs` |
| Views | `ledger_lines_view` (security invoker) — no longer used by the app; application users have no access to it |
| Tests | schema `app_tests` (not reachable by application users) |

## Key relationships
```text
organizations 1─* legal_entities 1─* stations
organizations 1─* organization_members *─1 profiles (1─1 auth user)
organization_members 1─* member_roles *─1 roles *─* permissions
member_roles ─(optional)─> legal_entities | stations      scope of the role
legal_entities 1─* chart_of_accounts, accounting_periods, journal_entries
journal_entries 1─* journal_lines ─> chart_of_accounts, stations?, fuel_products?
journal_entries 1─1 posting_events (unique legal_entity + source_type + source_id)
organizations 1─1 subscriptions *─1 subscription_plans
```

## Integrity rules
- Composite foreign keys keep children inside their parent's organization and legal entity (a journal line's account and journal must belong to the same legal entity).
- `journal_lines`: exactly one of debit or credit is positive; amounts are `NUMERIC(20,2)`, quantities `NUMERIC(20,3)`.
- `journal_entries`, `journal_lines`, `posting_events`: insert only through `post_journal`; update and delete are blocked by trigger (the only permitted update is linking an entry to its reversal).
- `audit_logs`: update and delete are blocked by trigger.
- Foreign keys to organizations are `ON DELETE RESTRICT`; financial records are never deleted.

## Added in the Phase 1 hardening sprint
- `chart_of_accounts.pl_section`: the profit-and-loss section of each account, with a check constraint.
- `profiles.email_verified`: set only by the server from the sign-in system.
- Foreign keys tying journal lines, accounting periods, reversals, posting events, role grants and invitations to the right legal entity and station.
- Functions: `finance_scope`, `assert_scope`, `scope_currency`, `comparison_period`, `dashboard_overview` (new shape, exact decimal text), `ledger_totals`, `ledger_lines`.
- Table privileges are granted per table and column; a new table has none until a migration grants them.

## Planned tables by phase
The remaining tables from section 35 of `PRODUCT_SPEC.md` are created in the phase that uses them:
- Phase 2: tanks, calibration charts and points, pumps, nozzles, nozzle-tank assignments, meter events, fuel prices, shifts, shift assignments, pump and tank readings, shift and daily reports, incidents, sales records, sale lines and payments, payment methods, inventory balances and movements, stock adjustments, reconciliation runs and results.
- Phase 3: posting templates, accounting dimensions, tax codes, exchange rates, opening balances, financial accounts, cash sessions, counts and movements, bank deposits, statements, reconciliations, expenses and categories, approval requests and actions, inventory cost records, close tasks.
- Phase 4: suppliers and contracts, quotations, purchase requests and orders, goods receipts, supplier invoices, payments and credit notes, fuel deliveries and measurements, stock transfers, customers, vehicles, drivers, credit limits and reservations, fuel authorizations and redemptions, customer invoices, payments, credit notes, collection promises.
- Phase 5: AI agents, configurations, conversations, messages, runs, tool calls, recommendations, extraction jobs, usage records, anomaly events, investigation cases, events, comments, evidence and resolutions, documents.
- Phase 6: business goals, metrics, progress, actions, financial impact records, forecasting runs and results.
- Phase 7: employees, contracts, attendance, schedules, leave, salary structures, payroll, advances, loans, operational and fixed assets, depreciation, maintenance, budgets, regulatory price schedules, licences.
- Phase 8: integration connections and events, webhook events, synchronization operations, payment transactions and settlements, mobile money settlements, fiscal records, notifications, preferences and deliveries, background jobs.
- Phase 9: subscription entitlements, invoices and payments, support tickets, intercompany and consolidation entries.

## Built in Phase 2 (fuel operations)
| Domain | Tables |
| --- | --- |
| Station setup | `station_settings`, `shift_templates`, `tanks`, `tank_calibration_charts`, `tank_calibration_points`, `pumps`, `nozzles`, `nozzle_tank_assignments`, `meter_events`, `regulatory_price_schedules`, `fuel_prices` |
| Shifts | `shifts`, `shift_nozzles`, `shift_assignments`, `pump_readings`, `non_sale_dispensing`, `shift_money_records`, `operational_incidents`, `shift_status_history` |
| Inventory | `stock_movements` (append only), `tank_book_balances`, `tank_readings`, `stock_adjustments`, `fuel_deliveries`, `stock_transfers`, `stock_transfer_receipts` |
| Reconciliation | `reconciliation_runs`, `reconciliation_results`, `daily_station_reports`, `discrepancy_cases`, `discrepancy_case_events` |
| Shared | `approvals`, `evidence_files`, `pending_posting_events` |
| Storage | private bucket `evidence`, path `<organization>/<station>/<uploader id>/<file>` (hardening; earlier files keep `<organization>/<station>/<file>`) |

`fuel_products` gained `updated_at` and `row_version`; no Phase 1 table was otherwise altered.

### Phase 2 integrity rules
- Every table carries `organization_id` and, where it belongs to a station, `(organization_id, legal_entity_id, station_id)` with a composite foreign key to `stations`. Children reference their parent with the station in the key (`(station_id, shift_id)`, `(station_id, tank_id)`, `(shift_id, nozzle_id)`), so a row cannot point across stations or tenants.
- Application users have `select` only, limited by row-level security to stations where they hold a relevant view permission. Every write goes through a checked function.
- One approved calibration chart per tank; one current assignment per nozzle and tank; one current price per station and product; one active shift per nozzle; one opening and one closing meter reading per shift and nozzle; one current reconciliation run per shift; one case per station, type and source; one stock movement per tank, source and line; one delivery note number per station.
- `stock_movements`, `approvals`, `evidence_files`, `operational_incidents`, `shift_status_history`, `discrepancy_case_events` and reconciliation runs cannot be updated or deleted. Records of a shift cannot change while it is submitted, under review, approved or locked.
- Litres are `NUMERIC(14,3)`, money `NUMERIC(20,2)`, percentages `NUMERIC(7,4)`. Operational rows carry `idempotency_key` and, where they are edited, `row_version`; timestamps are UTC and the business date is derived in the organization's time zone from the station's business-day start.

### Phase 2 functions
Setup: `save_fuel_product`, `save_station_settings`, `save_shift_template`, `save_tank`, `save_pump`, `save_nozzle`, `set_nozzle_tanks`, `save_calibration_chart`, `decide_calibration_chart`, `tank_dip_volume`, `record_meter_event`, `decide_meter_event`, `save_regulatory_price`, `set_fuel_price`, `register_evidence`.
Inventory: `record_spot_tank_reading`, `request_stock_adjustment`, `decide_stock_adjustment`, `record_delivery`, `decide_delivery`, `dispatch_transfer`, `receive_transfer`.
Shifts: `open_shift`, `record_pump_reading`, `record_shift_tank_reading`, `record_non_sale`, `record_shift_money`, `void_shift_record`, `set_shift_closing`, `record_incident`, `shift_preview`, `shift_submit`, `shift_begin_review`, `shift_review`, `request_shift_reopen`, `approve_shift_reopen`, `shift_rereconcile`, `daily_report_refresh`, `daily_report_approve`.
Cases: `case_assign`, `case_comment`, `case_close`, `case_reopen`.
Read models: `fuel_overview`, `ops_dashboard`, `tank_variance_analysis`.
Internal (not callable by application users): `ops_actor`, `ops_station`, `ops_scope`, `ops_move`, `ops_reverse_source`, `ops_tank_reading`, `ops_open_case`, `ops_outbox`, `ops_write_run`, `ops_reopen`, `shift_calc`, `chart_volume`, `seed_demo_operations`.

## Phase 2 hardening (migrations 0018–0023, 18 December 2026)
Sources: `db/phase2/07_hardening_access_evidence.sql` (0018), `08_hardening_engine.sql` (0019), `09_hardening_stock_gap.sql` (0020), `10_hardening_fixes.sql` (0021), `11_hardening_one_case_per_tank.sql` (0022), `db/tests/phase2_harness.sql` (0023). Each migration is a byte copy of its source file.

- **New table `shift_nozzle_tanks`** (58 public tables in total): the tank supply of each nozzle as it was when the shift opened; read only, immutable, row-level security by station.
- **New columns.** `shift_money_records`: `decision`, `decided_by`, `decided_at`, `decision_reason`. `discrepancy_cases`: `original_amount`, `original_litres`, `original_severity`, `current_state`, `current_run_id`, `current_verification`, `current_checked_at`, `reopened_count`, `last_reopened_at`; status `awaiting_closure`; resolution `corrected_at_source`. `discrepancy_case_events`: types `recalculated`, `awaiting_closure`, `carried`, `stale`. `daily_station_reports`: `source_runs`. `evidence_files`: `storage_etag`; subject types `pump_reading`, `tank_reading`, `cash_count`, `fiscal_report`, `daily_report`.
- **Column grants** on `shifts`, `reconciliation_runs`, `daily_station_reports` (no direct read of money columns, run results or report totals).
- **Triggers.** `ops_day_lock_guard` (stock movements, tank readings, meter events, prices), `fuel_price_time_guard`, `non_sale_time_guard`, `daily_report_guard`, `discrepancy_case_guard`, `ops_provenance_guard`, snapshot immutability.
- **New functions.** Callable: `decide_shift_money`, `shift_view`, `shift_list`, `daily_report_list`, `station_business_day`, `tank_gap_analysis`. Internal: `ops_lock_station`, `ops_can`, `ops_require`, `user_can`, `money_category_perm`, `case_view_perms`, `ops_redact_calc`, `ops_has_evidence`, `ops_case_sync`, `ops_cases_stale`, `ops_tank_observations`, `ops_tank_gaps`, `ops_gap_totals`.
- **Replaced functions.** `open_shift`, `set_nozzle_tanks`, `shift_calc` (formula `gofuel-verify-2`), `ops_write_run`, `ops_open_case`, `ops_reopen`, `shift_submit`, `shift_review`, `approve_shift_reopen`, `shift_rereconcile`, `shift_preview`, `record_shift_money`, `void_shift_record`, `set_shift_closing`, `register_evidence`, `case_assign`, `case_comment`, `case_close`, `case_reopen`, `daily_report_refresh`, `daily_report_approve`, `ops_dashboard`, `tank_variance_analysis`.
- **Data changed by migration:** `shift_nozzle_tanks` filled for the 4 existing shifts (13 rows) from the supply in effect when each opened; original figures written on the 5 existing cases; 4 history lines added (3 `recalculated`, 1 `awaiting_closure`). No row deleted; no journal, movement, run or event rewritten.

## Phase 3, stage 1 (migrations 0024–0032, 19 December 2026)
- `accounting_settings` (one row per legal entity): costing method, tax treatment of sales and rate, posting start date, mapping confirmation.
- `account_mappings`: posting role (and product for stock, sales, cost of sales) to account; unique per legal entity, role and product.
- `inventory_cost_balances` (station, product, quantity, value) and `inventory_cost_movements` (append-only, linked to the journal, the operational record and the movement it reverses).
- `pending_posting_events`: added `queue_no`, `journal_entry_id`, `posted_at`, `posted_by`, `posting_note`, `posting_attempt`, `posting_input`, `reversal_journal_entry_id`, `reversed_at`, `reversed_by`, `reversal_reason`; states `awaiting_accounting`, `posted`, `reversed`, `superseded`.
- `chart_of_accounts`: accounts 1030, 1160, 1170, 1180, 1250, 3090, 4095, 4910, 6180, 6190 added to every legal entity; audit trigger added.
- Functions for people: `post_operational_event`, `reverse_operational_posting`, `save_accounting_settings`, `set_account_mapping`, `confirm_account_mappings`, `save_account`, `accounting_setup`, `posting_queue`, `journal_list`, `journal_detail`, `account_statement`, `trial_balance`, `profit_and_loss`, `balance_sheet`, `inventory_valuation`, `inventory_cost_history`, `period_list`, `chart_list`.
- Triggers: `shifts_posted_guard` (a posted report stays approved), `fuel_products_seed_mappings`, guards on the stock value tables.

## Phase 3, stage 2 (migrations 0033–0040, 19 December 2026)
| Table | Purpose |
| --- | --- |
| `approval_rules`, `finance_approvals` | Amount from which a second approval is needed per subject; every approval and rejection |
| `tax_codes` | Code, name, rate, sales / purchases / both |
| `financial_accounts` | Bank accounts and petty cash boxes, each linked to its own ledger account |
| `parties`, `party_documents`, `party_allocations` | Customers and suppliers; invoices, credit notes, payments; payments set against invoices |
| `cash_transfers` | Movements of money between a posting role or a financial account and another |
| `bank_statement_imports`, `bank_statement_lines`, `bank_line_matches` | Imported statements, their lines (unique per account by a content key), and matches to journal lines (a journal line is matched once) |
| `expense_categories`, `expense_templates`, `expenses` | Categories, recurring expenses, expenses from draft to posted or reversed |
| `difference_writeoffs` | Write-offs of shortages and overs under review, optionally linked to `discrepancy_cases` |

Every table carries `organization_id` and `legal_entity_id` with composite foreign keys. Read functions: `fin_setup`, `cash_overview`, `cash_transfer_list`, `bank_reconciliation`, `expense_setup`, `expense_list`, `expense_summary`, `party_list`, `party_statement`, `party_aging`, `writeoff_list`, `pending_approvals`, `cash_flow_statement`, `tax_report`, `closing_checklist`, `year_end_status`, `consolidated_statements`.

## Super Admin suite (migration 0041)
- `organizations`: `station_limit`, `suspended_at`, `suspended_reason`.
- `platform_invoices` (one per organization and period; `amount = station_count × unit_price`; status issued, paid, void) and `platform_payments` (amount, date, method, reference; part payments allowed).
- `support_tickets` (source customer or platform, priority, status, assignee) and `support_ticket_notes` (internal, or shown to the customer).
- `platform_price_caps` (region, product, maximum price per litre, dates, source, withdrawal). Not read by stations yet.
- No grants for application users on these five tables; all access is through `platform_*` functions, `raise_support_ticket` and `my_support_tickets`. Readable source: `db/platform/01_super_admin.sql`.
