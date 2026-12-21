# Security

## Authentication (built)
Email and password with email confirmation, password reset, and invitation-based onboarding. Invitations are single-use, expire after 7 days, store only a hash of the token and can be accepted only by the invited, confirmed email address. Multi-factor and phone sign-in are not built; their availability is verified before they are scheduled.

## Authorization (built)
- Roles are never stored on profiles. `roles` → `role_permissions` → `permissions` (`module.action`), granted to a member through `member_roles` at one of three scopes: whole organization, one legal entity, one station.
- Row-level security is enabled on every table. Policies use security-definer helpers (`user_org_ids`, `perm_org_ids`, `perm_entity_ids`, `perm_station_ids`, `accessible_station_ids`, `accessible_entity_ids`, `has_permission`, `is_platform_admin`), all revoked from anonymous callers.
- A person sees only organizations they belong to, and only the legal entities and stations their roles or station assignments cover. Ledger rows need `ledger.view` at the matching scope.
- Role management goes through RPCs that require `users.manage`, refuse granting or removing a role with more access than the caller's own, refuse changing one's own status, and keep at least one owner.
- Suspended members and suspended accounts lose all access immediately.
- Platform administrators (Super Admins) see organization names, plans, counts, stations, and the names, emails and roles of people; they have no policy on customer business tables (accounts, journals, shifts, stock). Their own records (invoices to customers, payments, support requests and notes, published price caps) have no grants for application users and are reached only through `platform_*` functions that check `is_platform_admin()`. Customers do not see the audit entries of those records. Time-limited, audited support access to a customer's records is still planned for Phase 9.
- Column-level grants limit which fields can be changed directly (for example nobody can change `is_demo`, `status` or `organization_id` from the application).

## Audit trail (built)
`audit_logs` records actor, time, table, record, old value, new value, reason and source for organizations, legal entities, stations, members, roles, assignments, invitations, periods, plans, subscriptions, feature switches and platform administrators. Update and delete are blocked for everyone.

## Financial integrity (built)
See `ACCOUNTING_RULES.md`: single posting engine, balanced journals, idempotent source references, immutable posted records, closed-period protection.

## Phase 1 hardening (17 December 2026)
Findings and fixes; migration names and counts are in `IMPLEMENTATION_STATUS.md`.
- **Scoped aggregates.** `finance_scope` decides once which legal entities and stations a person may total, and `dashboard_overview`, `ledger_totals` and `ledger_lines` all use it for figures, charts, drill-downs and metadata. A legal-entity grant includes that entity's head-office lines; a station grant never does.
- **Scope validation.** `has_permission` and `assert_scope` check that a supplied legal entity belongs to the organization and a supplied station belongs to that entity, and refuse otherwise. Role grants and invitations are also constrained by foreign keys and a trigger.
- **Integrity constraints.** Journal lines, periods, reversals and posting events are tied to their legal entity; stations to their entity and organization.
- **Least privilege.** All table privileges for anonymous and signed-in roles were revoked and re-granted table by table and column by column. Anonymous visitors have no table access and can call only `get_invitation`. The invitation token hash is not readable. Default privileges for new tables are revoked, so a new table is closed until granted.
- **Self-escalation.** A person cannot verify their own email, change their own status, grant themselves a role or grant a role wider than their own.
- **Functions.** Every security-definer function has a fixed search path. Internal functions (`post_journal`, `sync_profile`, `assert_scope`, `finance_scope`, `finance_lines`, `scope_currency`) cannot be called by application users.
- **Platform administrator.** `is_platform_admin` requires the exact address, a confirmed email and an account that is not suspended. The grant is made by the server when the sign-in system reports the email confirmed. Since 21 December 2026 an existing Super Admin can add or remove an address with `platform_grant_admin` / `platform_revoke_admin` (audited, a reason is required to remove, nobody can remove themselves); nobody else can, and the grant table is still not writable directly.
- **Repository.** The tracked `.env` holds only the public project address and publishable key. The server-only key is read from the server environment in `client.server.ts`, which no browser code imports. Nothing needs rotating.
- **Not covered:** multi-factor sign-in is not built; two-session concurrency was not tested; no security scan by a third party has been run.

## Phase 1 acceptance results
Recorded in `IMPLEMENTATION_STATUS.md`.

## Later phases
Maker-checker approvals and segregation of duties (Phase 3), private evidence storage with signed links and file validation (Phase 5), webhook signature verification and replay protection (Phase 8), platform support access grants, security audit, backup and recovery testing (Phase 9).

## Phase 2 — fuel operations
- **Access.** All 34 new tables have row-level security. Application users may only read them, and only rows of stations where they hold `operations.view`, `inventory.view`, `pumps.view`, `sales.view`, `cash.view` or `assurance.view` as the table requires. Anonymous visitors have no privileges on them.
- **Writes.** Every write is a security-definer function with a fixed search path that resolves the station from the record itself (never from caller-supplied organization or entity ids), checks the permission at that station and raises a specific message. Internal helpers are not executable by application users.
- **Separation of duties.** The person who entered a calibration chart, meter event, stock adjustment or delivery cannot approve it; the person who submitted a shift report cannot review it or approve a daily report that contains it; a reopening is requested by one person and approved by another; a case cannot be closed by the person whose report raised it.
- **Immutability.** Stock movements, approvals, evidence records, incidents, status history, case events and reconciliation runs cannot be updated or deleted. Records of a handed-in report are frozen by trigger.
- **Evidence (as first built; replaced by the hardening rules below).** Private bucket `evidence`; the path must start with the organization and station ids, and storage policies check the caller's permission at that station for reading and uploading. Files are JPEG, PNG, WebP or PDF up to 10 MB, cannot be replaced or deleted by users, and are opened through links valid for two minutes.
- **Demonstration seed.** `seed_demo_operations` runs only inside a migration; the seed identity is accepted only when there is no signed-in caller, and a signed-in person cannot use it (harness check `escalate.seed_mode_cannot_be_used_by_a_signed_in_person`).
- **Known limits.** Evidence upload and download were exercised in the browser in the hardening round. Files are not scanned for malware. No rate limiting. Multi-factor sign-in is not built.

## Phase 2 hardening — least privilege (finding 1) and evidence (finding 7), 18 December 2026
Full role and action matrix, tests and results: `docs/PHASE2_HARDENING.md`.

- **Operations and money are separate rights.** `operations.*` and `pumps.*` cover readings, shifts and non-sale dispensing. Sales figures need `sales.view`, cash figures `cash.view`; `assurance.view` sees both. A general `operations.create` no longer records, removes or reads money.
- **Money entries.** `sale_*` categories need `sales.create`; every other category (collections, prepayments, deposits, expenses, refunds, transfers) needs `cash.create`; the cash count needs `cash.create`, the fiscal total `cash.create` or `sales.create`. Removing an entry needs the right of its category. Row-level security shows `sale_*` rows to `sales.view`, cash rows (and cash sales) to `cash.view`.
- **Approvals.** A discount needs `sales.approve`; a cash expense `cash.approve` or `expenses.approve`; a refund `cash.approve`; by a signed-in person who did not record the entry, recorded in `approvals`. A typed name is a declaration only.
- **Mixed records are not readable directly.** `shifts` money columns, `reconciliation_runs.result` and `overall_status`, and `daily_station_reports.totals` and `source_runs` have no column grant. They are served by `shift_view`, `shift_list`, `shift_preview`, `daily_report_list`, `ops_dashboard`, which remove sales and cash parts (totals, payment types, nozzle values, comparison rows, declarations, and the overall status derived from them) for people without the right, per station.
- **Row-level security by kind:** `reconciliation_results` by source; `pending_posting_events` by event type (finance, sales, cash or inventory right); `discrepancy_cases` and their history by case type; `approvals` of money entries; `evidence_files` by the kind of record they belong to.
- **References are checked:** people on a duty list must be active members with access to the station; nozzles on it must be in the shift; a case reviewer must be an active member who may review that kind of case at that station; evidence must belong to a record at the same station.
- **Opening float.** A person without `cash.create` cannot declare a float; the station's standard float is carried and marked as not confirmed.
- **Functions.** All security-definer functions pin `search_path`; internal helpers (`ops_*`, `shift_calc`, `user_can`, `money_category_perm`, `case_view_perms`, guards) are not executable by application users; `anon` can execute only `get_invitation` and has no table privilege. Checked after the round: 58 tables, all with row-level security; 0 direct write privileges for `authenticated` on operations tables.
- **Evidence.** Path `<organization>/<station>/<uploader id>/<file>`. Upload only into one's own folder at a station where one may record something. `register_evidence` takes the station and the permission from the record, requires the file to exist in storage, and takes type and size from storage, not from the caller; the storage tag is kept. A file can be read only once it is registered and only by people who may see its record. No update or delete policy exists; originals cannot be replaced or removed. Not built: malware scanning, a content hash calculated by GoFuel.
- **Provenance.** `independently_verified` and `hardware_sourced` cannot be written on readings, meter events, deliveries or non-sale entries (trigger).
- **Not changed, for the owner to decide:** the tank reading screen shows the book stock next to the field where the physical reading is typed; a station manager cannot approve expenses, refunds or discounts of their own station (needs a regional manager, finance manager, director or owner).

## Phase 3, stage 1 — accounting access (19 December 2026)
- The four new tables are read-only for signed-in people (select by `ledger.view` for settings and mapping, `finance.view` for stock value, at organization, legal entity or station scope) and have no anonymous privileges. All writes go through checked functions.
- Rights: `ledger.post` posts an operational record (organization, legal entity or the record's station); `ledger.reverse` reverses a posting; `ledger.configure` changes settings, mapping, the chart of accounts and period status. A station manager, cashier or attendant holds none of them; the browser and database checks confirm the refusals.
- Reads resolve scope through `finance_scope`; a person with a station grant sees only that station's lines of a journal and is told the journal is incomplete.
- Internal helpers (`post_journal`, `cost_apply`, `cost_quote`, `posting_line`, `posting_account`, `posting_block`, `accounting_settings_ensure`, guards) are not executable by signed-in people. Every new function pins its search path.
- Settings, mapping and chart changes are written to the audit log by trigger.

## Phase 3, stage 2 — cash, expenses, customers and suppliers (19 December 2026)
- 15 new tables, all with row-level security, select-only for signed-in users, no privilege for anonymous. Every write goes through a checked function that resolves the legal entity or station from the record.
- Reads: `cash.view`, `expenses.view` (also by station), `customers.view`, `suppliers.view`, `finance.view` for the legal entity. Expense categories are readable by members of the organization.
- Separation of duties is enforced in the database (`fin_approve`): the recorder cannot approve, nobody approves twice, and a failed posting leaves no approval behind. Hidden buttons are not the control.
- Internal functions (`fin_post_expense`, `fin_post_cash_transfer`, `fin_post_party_document`, `fin_reverse`, `fin_approve`, `fin_allocate`) are not executable by application users. Asserted in the stage 2 suite.
- Bank statements are parsed in the browser and validated again in the database; at most 2,000 lines per import; nothing in a file can post to the ledger.
- Not built: receipt attachments for expenses, export permissions on downloads (CSV is produced from what the person can already see).

## Suspension (21 December 2026)
- `organizations.status = 'suspended'` makes the organization read-only: the four permission helpers return only permissions ending in `.view` or `.export` for it. Only a Super Admin can suspend or reactivate, with a reason the customer sees.
- A Super Admin can suspend a person's account (`platform_set_user_suspended`); a suspended account reads nothing. Members of the Super Admin team cannot be suspended, and nobody can suspend themselves.
- `organizations.station_limit` is enforced by a trigger on `stations` for customers and Super Admins alike.
