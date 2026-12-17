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

## Phase 1 acceptance results
Recorded in `IMPLEMENTATION_STATUS.md`.

## Later phases
Maker-checker approvals and segregation of duties (Phase 3), private evidence storage with signed links and file validation (Phase 5), webhook signature verification and replay protection (Phase 8), platform support access grants, security audit, backup and recovery testing (Phase 9).
