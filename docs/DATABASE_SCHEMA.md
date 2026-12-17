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
