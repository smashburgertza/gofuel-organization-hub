# GoFuel AI — architecture and Phase 1 plan

GoFuel AI is a multi-tenant petroleum retail operating system for Tanzania: station operations, wet-stock, double-entry accounting, assurance and AI, built in nine gated phases. This plan fixes the architecture for all phases and scopes Phase 1 in full. Later phases start only after the previous one passes its acceptance tests and `IMPLEMENTATION_STATUS.md` is updated.

## Assumptions to confirm

1. Look: the uploaded screenshot shows a black top bar and a light sidebar; the specification says a black sidebar. The plan follows the specification (black sidebar, golden active item) and takes spacing, cards, tables and typography from the screenshot. Say so if you prefer the screenshot's light sidebar.
2. Demo stations follow the specification (Mikocheni, Ubungo, Kigamboni, Tegeta, Mbagala), not the names in the screenshot.
3. The first Platform Super Admin is your own account; I will ask for its email when Phase 1 is built.
4. Sign-up requires email confirmation. Anyone who signs up can create an organization on a free trial; employees join only by invitation.
5. English first, with all text held in translation files so Swahili is added without rework.
6. Multi-factor and phone sign-in are not in Phase 1; their availability on Lovable Cloud is verified before they are scheduled.

## Phase 1 — what you will be able to do

- Sign up, confirm email, sign in, reset a password, accept an invitation.
- Create an organization, its legal entities and stations through a guided onboarding.
- Invite people, give them one of the 20 default roles, and limit them to specific legal entities and stations.
- Use the full application shell: black collapsible sidebar with every section from the specification, organization / legal entity / station selectors, search, command palette, notifications area, profile.
- Open the Executive Dashboard and Finance Dashboard for the demo organization, with every figure calculated from seeded ledger entries, drill-down to the journal lines behind each figure, and a "provisional / finalized" label.
- Open the Platform Super Admin area: organizations, plans and prices (Core 50,000, Pro 120,000, Assurance from 250,000 TZS per station per month, Enterprise custom), feature flags, platform audit log.
- See every not-yet-built screen as a clearly labelled page naming the phase that delivers it. No dead buttons, no simulated integrations.

Dashboard cards that depend on Phase 2 data (cash shortages, fuel variances, reports submitted) show "Available with Fuel Operations" rather than invented numbers.

## Roadmap

| Phase | Scope | Gate |
| --- | --- | --- |
| 1 | Foundation, tenancy, roles, shell, ledger core, dashboards, demo org, platform admin | Tenant isolation and ledger balance tests pass |
| 2 | Products, tanks, pumps, nozzles, shifts, readings, daily reports, GoFuel Verify, manager mobile view | Meter, rollover, price-change and stock reconciliation tests pass |
| 3 | Chart of accounts UI, posting templates, weighted-average costing, AR, AP, cash and bank, statements, period close | Financial acceptance tests against independently calculated results |
| 4 | Suppliers, purchase-to-pay, deliveries, three-way match, corporate customers, credit reservations, fuel authorizations, customer portal | Duplicate and credit-limit tests pass |
| 5 | AI service layer, Ask GoFuel, AI CFO, AI Auditor, Smart Scan, Investigation Centre, briefings | AI cites records, refuses unauthorized actions |
| 6 | Goal Centre, forecasting, financial impact tracker | Backtests recorded, no double-counted benefits |
| 7 | HR, payroll, assets, maintenance, budgets, compliance, report library | Payroll rates configured by a qualified person |
| 8 | Offline sync, bank imports, mobile money, WhatsApp, fiscal and hardware adapters | Sync conflict and idempotency tests pass |
| 9 | Subscription billing, onboarding, migration tools, security audit, launch | Backup restore and performance tests pass |

## Technical details

### Stack
TanStack Start (React, TypeScript, Tailwind, shadcn/ui, Lucide, Recharts, TanStack Query, React Hook Form, Zod) on Lovable Cloud (Postgres, auth, private storage, row-level security). Modular monolith: one folder per domain (`tenancy`, `access`, `ledger`, `operations`, `inventory`, `procurement`, `customers`, `cash`, `people`, `assets`, `ai`, `assurance`, `platform`), each with its own server functions, schemas and tests. Money and quantities are `NUMERIC`; all authoritative calculations run in Postgres functions or server functions, never in the browser.

### Hierarchy and tenant keys
```text
Platform
  Organization (tenant)
    Legal Entity (own books)
      Station (profit centre)
        Tanks -> Pumps -> Nozzles -> Shifts -> Transactions
```
Every tenant table carries `organization_id`; entity- and station-scoped tables add `legal_entity_id` and `station_id`. Composite foreign keys `(organization_id, id)` stop a row from referencing another tenant's parent. Primary keys are UUIDs that a device can generate, timestamps are UTC, and operational rows carry a `business_date` in Africa/Dar_es_Salaam, so offline sync in Phase 8 needs no schema rework.

### Phase 1 tables
- Tenancy: `organizations`, `legal_entities`, `stations`, `profiles`, `organization_members`, `station_assignments`, `invitations`.
- Access: `roles`, `permissions`, `role_permissions`, `member_roles` (scoped to organization, legal entity or station), `platform_admins`.
- Ledger core: `fuel_products`, `chart_of_accounts`, `accounting_periods`, `journal_entries`, `journal_lines` (with station and product dimensions and quantity), `posting_events` (unique source reference).
- Platform: `subscription_plans`, `subscriptions`, `feature_flags`, `audit_logs` (append-only).

The remaining tables in section 35 of the specification are documented in `DATABASE_SCHEMA.md` now and created in the phase that uses them.

### Security model
- Row-level security on every table. Policies call security-definer helpers `is_member(org)`, `has_permission(org, key, entity, station)` and `is_platform_admin()`; roles never live on `profiles`.
- Permission keys are `module.action` with the actions from the specification (view, create, update draft, submit, approve, reject, post, reverse, export, manage users, configure).
- Every write goes through a server function that re-checks permission and scope; hidden buttons are never the control.
- Maker-checker: approval functions reject `approver = creator`.
- `audit_logs` records actor, time, record, old value, new value, reason and source; no update or delete policy exists for it.
- Platform support access to a tenant requires a time-limited, audited grant.

### Financial architecture
- One Postgres function, `post_journal`, is the only way to create posted entries. In one transaction it checks permission, legal-entity boundary, open period, debits = credits, and the unique `posting_events` reference, so a source event cannot post twice.
- Posted entries are immutable; corrections are reversals or adjustments linked to the original.
- Each legal entity has its own books; stations are dimensions on journal lines, which gives station profitability and group consolidation from the same ledger.
- The default chart of accounts from section 16 is seeded per legal entity.
- Posting templates, moving weighted-average costing and statements arrive in Phase 3 on this same core.
- Dashboard figures come from server-side aggregate queries over `journal_lines`; the demo organization is seeded by calling `post_journal`, so totals cannot disagree with the ledger.

### AI architecture (designed now, built in Phase 5)
Server-only calls through one provider-independent service using the Lovable AI Gateway. Agents get a fixed set of tenant-scoped tools that reuse the same permission checks as people; no free SQL. Figures come from deterministic tools, answers carry period, scope, freshness and source links. Runs, tool calls and usage are logged; restricted actions create approval requests instead of executing.

### Routes
A single navigation registry lists every section and screen from section 8 with its required permission, phase and status. It drives the sidebar, command palette, role-based visibility and the honest "planned for Phase N" page, so the full route map exists from Phase 1 without fake functionality. Platform Super Admin lives under `/platform`, separate from the tenant area.

### Design system
Tokens from section 4 (golden yellow #FFC107, gold #F5B400, deep gold #D99A00, black #101010 / #1A1A1A, background #F7F8FA, border #E5E7EB), Inter with tabular numerals, 10–12px card radius, thin borders, skeleton loaders, empty and error states, tables that become cards on small screens.

### Repository documents
`docs/PRODUCT_SPEC.md` (the uploaded specification), `ARCHITECTURE.md`, `DATABASE_SCHEMA.md`, `ACCOUNTING_RULES.md`, `RECONCILIATION_RULES.md`, `AI_AGENTS.md`, `SECURITY.md`, `INTEGRATIONS.md`, `TEST_PLAN.md`, `IMPLEMENTATION_STATUS.md`, updated at the end of every phase.

### Phase 1 acceptance tests
- A member of organization A cannot read or write any row of organization B.
- A station manager cannot read a station they are not assigned to.
- An unbalanced journal, a duplicate source reference and a posting into a closed period are each rejected.
- A posted journal cannot be updated or deleted; a reversal preserves the original.
- An expired or used invitation is rejected.
- Demo dashboard totals equal independently summed ledger lines.
- Every sidebar entry opens either a working screen or the labelled planned page.

### Build order inside Phase 1
1. Scaffold the app, enable Lovable Cloud, write the ten documents.
2. Design tokens and application shell with the navigation registry.
3. Tenancy and access tables, policies, helper functions, sign-in flows.
4. Onboarding, organization settings, legal entities, stations, users and roles, invitations.
5. Ledger core and `post_journal`, default chart of accounts.
6. Demo organization seed, Executive and Finance dashboards with drill-down.
7. Platform Super Admin area.
8. Tests, then `IMPLEMENTATION_STATUS.md`.

### External dependencies (none block Phase 1)
Qualified accountant review of posting rules and tax treatment (Phase 3), verified Tanzanian payroll rates (Phase 7), WhatsApp Business, mobile money, bank, fiscal and hardware provider access (Phase 8), a payment provider for subscriptions (Phase 9).
