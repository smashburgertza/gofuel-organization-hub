# Test plan

## How tests run
| Suite | Command | What it proves |
| --- | --- | --- |
| Database harness | `select app_tests.phase1_hardening();` as the database owner | Access, ledger, finance and date rules with isolated fixtures, as the real `authenticated` role with each person's identity. It always ends by raising `TEST_RESULTS {json}`, so the transaction is rolled back. Source: `db/tests/phase1_hardening_harness.sql`. |
| Catalogue checks | `db/tests/phase1_catalog_checks.sql` (read only) | Row-level security on every table, fixed search paths, function and table privileges |
| Unit tests | `bunx vitest run` | Display formatting of exact decimal text, business dates, navigation registry, control visibility |
| Browser walk-through | Playwright against the running app with a temporary read-only test account in the demo organization | Figures on screen equal an independent SQL sum; scope, comparison labels, drill-downs, phone layout |

The harness result is machine readable: `{"passed": n, "failed": n, "failures": [{id, got, want}], "passed_ids": [...]}`. A check passes only when the result equals the expected value or the expected refusal message; an unexpected error is a failure.

## Fixtures
Two organizations (A and B); organization A has two legal entities (A1, A2); stations S11 and S12 under A1, S21 under A2, SB1 under B; people with owner, entity-scoped, station-scoped, read-only, unverified, suspended and no-membership identities; eight journals including the prior month. Fixture ids start with `f0000000-`; none remain after a run.

## Harness coverage (225 checks)
| Group | Checks | Covers |
| --- | --- | --- |
| `scope` | 29 | Aggregates, metadata and ledger functions for organization, entity and station grants; sibling station, separate entity, unrelated organization, mismatched ids |
| `fin` | 29 | Profit-and-loss sections and totals against hand-calculated values; zero denominators; negative results; large amounts; unallocated lines; station totals |
| `invite` | 19 | Create, accept, expired, already used, wrong email, unverified email, scope of the invited role |
| `admin` | 19 | Platform administrator: ordinary, unverified, suspended and look-alike addresses refused; exact verified address accepted; no grant path |
| `post` | 16 | Balanced posting, cross-entity account, cross-tenant station, unauthorized poster |
| `rls` | 16 | Direct reads across organizations, entities and stations |
| `dates` | 16 | Calendar month, month to date, clamping, leap years, year boundary, custom range, Africa/Dar_es_Salaam |
| `escalate` | 11 | Self-verification, self-role, wider-than-own grants, own status |
| `ledger` | 11 | Drill-down totals equal the dashboard figure; paging limit |
| `reversal` | 9 | Reversal preserves the original, once only, nets to zero in totals |
| `perm`, `catalog`, `demo` | 7 each | Scope validation in `has_permission`; privileges; demo baseline unchanged |
| `write`, `immutable`, `audit` | 5 each | Direct writes; posted journals and audit log cannot be changed |
| `currency` | 4 | Mixed currencies refused; single entity allowed |
| `session`, `integrity`, `period`, `org`, `chart`, `idempotency` | 3, 2, 2, 1, 1, 1 | Suspended members lose access; constraints; closed period; unverified organization creation; section mapping; duplicate source reference |

## Not automated
- Two sessions posting the same source reference simultaneously.
- Receipt of confirmation, reset and invitation emails.
- The owner's live sign-in to the platform area.

## Later phases
Fuel operation tests (meter difference, rollover, replacement, mid-shift price change, calibration tests, returns, deliveries during dispensing, cumulative variance) in Phase 2; financial statement and costing tests against independently calculated results in Phase 3; credit reservation and duplicate document tests in Phase 4; AI grounding, refusal and prompt-injection tests in Phase 5; forecasting backtests in Phase 6; offline sync conflict and idempotency tests in Phase 8.
