# Architecture

GoFuel AI is a modular monolith: one web application (TanStack Start, React, TypeScript, Tailwind, shadcn/ui) on Lovable Cloud (Postgres, authentication, private storage, row-level security).

## Hierarchy
```text
Platform
  Organization (tenant)
    Legal Entity (own books)
      Station (profit centre)
        Tanks -> Pumps -> Nozzles -> Shifts -> Transactions   (Phase 2)
```

## Where logic lives
| Concern | Location | Rule |
| --- | --- | --- |
| Authoritative money and quantity maths | Postgres functions (`post_journal`, `dashboard_overview`, `ledger_totals`, `ledger_lines`) | `NUMERIC` only, sent as exact decimal text; the browser only formats and never adds, subtracts or divides money |
| Authorization | Row-level security + security-definer helpers + checked RPCs | Never a hidden button |
| Writes with business rules | Postgres RPCs (`create_organization`, `create_invitation`, `accept_invitation`, `assign_member_role`, `post_manual_journal`, `reverse_journal`, ...) | Each re-checks the caller |
| Simple scoped CRUD (stations, legal entities) | Direct table writes | Allowed only by RLS policies and column-level grants |
| Secrets, AI, external services (Phase 5+) | Server functions in `src/lib/*.functions.ts` | Never in the browser |

## Code layout
- `src/routes/` — screens. Public: `/`, `/auth`, `/reset-password`, `/invite/$token`. Signed-in: `_authenticated/` (`onboarding`, `platform`, and `_app/` for everything inside the application shell).
- `src/lib/nav.ts` — the navigation registry: every section and screen of the specification with its permission module, phase and status. It drives the sidebar, command palette, role-based visibility and the labelled "planned" page.
- `src/lib/workspace.tsx` — current organization, legal-entity and station filters, the signed-in person's grants.
- `src/lib/access.ts` — client mirror of the permission scope rule, used only to show or hide controls.
- `src/lib/overview.ts`, `dates.ts`, `format.ts` — dashboard query, business dates (Africa/Dar_es_Salaam), display formatting.
- `src/components/app/` — shell and shared page building blocks.
- `drizzle/migrations/` — database migrations (managed by Lovable; never edited by hand).
- `db/tests/` — database checks: the isolated-fixture harness (`app_tests.phase1_hardening()`), catalogue checks and the original acceptance script. Results are kept in `docs/test-results/`.

## Conventions designed in from Phase 1
- Primary keys are UUIDs a device can generate; timestamps are UTC; operational rows will carry a `business_date`. Offline sync (Phase 8) needs no schema rework.
- Every tenant table has `organization_id`; composite foreign keys `(organization_id, id)` prevent cross-tenant references.
- All user-facing text is English first; Swahili is added through translation files in Phase 7.
- Domains (`tenancy`, `access`, `ledger`, `operations`, `inventory`, `procurement`, `customers`, `cash`, `people`, `assets`, `ai`, `assurance`, `platform`) stay separable so a service can be split out later if scale justifies it.

## Phase 2 additions
- **Operations domain.** `db/phase2/01`–`06` are the readable sources of migrations 0007–0011 and 0014: station setup, inventory and cases, shifts, the Verify engine and reports, evidence rules and the demonstration scenario, corrections.
- **Scope.** Operations functions use `ops_station` (one station, from the record) and `ops_scope` (the stations a person may see for a set of permissions, optionally narrowed to a legal entity or station that must belong to the organization). Finance functions keep `finance_scope`.
- **Client.** `src/lib/ops.ts` (function calls, label maps, result types; no arithmetic), `src/components/app/ops.tsx` (tables, form dialogs, status pills, connectivity), `ops-data.tsx`, `shift-table.tsx`, `tank-input.tsx`, `calc-view.tsx`. Screens read tables directly with numeric columns cast to text and write only through database functions.
- **Operations and ledger are separate.** Operational approval creates events awaiting accounting; the ledger is untouched until Phase 3.
- **Offline.** Not implemented. Idempotency keys and row versions are in place for Phase 8.
