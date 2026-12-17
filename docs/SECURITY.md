# Security

## Authentication (built)
Email and password with email confirmation, password reset, and invitation-based onboarding. Invitations are single-use, expire after 7 days, store only a hash of the token and can be accepted only by the invited, confirmed email address. Multi-factor and phone sign-in are not built; their availability is verified before they are scheduled.

## Authorization (built)
- Roles are never stored on profiles. `roles` → `role_permissions` → `permissions` (`module.action`), granted to a member through `member_roles` at one of three scopes: whole organization, one legal entity, one station.
- Row-level security is enabled on every table. Policies use security-definer helpers (`user_org_ids`, `perm_org_ids`, `perm_entity_ids`, `perm_station_ids`, `accessible_station_ids`, `accessible_entity_ids`, `has_permission`, `is_platform_admin`), all revoked from anonymous callers.
- A person sees only organizations they belong to, and only the legal entities and stations their roles or station assignments cover. Ledger rows need `ledger.view` at the matching scope.
- Role management goes through RPCs that require `users.manage`, refuse granting or removing a role with more access than the caller's own, refuse changing one's own status, and keep at least one owner.
- Suspended members and suspended accounts lose all access immediately.
- Platform administrators see organization names, plans and counts only; they have no policy on customer business tables. Time-limited, audited support access is planned for Phase 9.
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
- **Platform administrator.** `is_platform_admin` requires the exact address, a confirmed email and an account that is not suspended. The grant is made by the server when the sign-in system reports the email confirmed. There is no application call that grants it.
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
- **Evidence.** Private bucket `evidence`; the path must start with the organization and station ids, and storage policies check the caller's permission at that station for reading and uploading. Files are JPEG, PNG, WebP or PDF up to 10 MB, cannot be replaced or deleted by users, and are opened through links valid for two minutes.
- **Demonstration seed.** `seed_demo_operations` runs only inside a migration; the seed identity is accepted only when there is no signed-in caller, and a signed-in person cannot use it (harness check `escalate.seed_mode_cannot_be_used_by_a_signed_in_person`).
- **Known limits.** Evidence upload and download were not exercised in the browser. Files are not scanned for malware. No rate limiting. Multi-factor sign-in is not built.
