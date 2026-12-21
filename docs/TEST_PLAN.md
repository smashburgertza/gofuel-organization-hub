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

## Phase 2 — fuel operations
| Suite | Where | How to run | Last result |
| --- | --- | --- | --- |
| Database harness | `db/tests/phase2_harness.sql` (installed as `app_tests.phase2_operations()` by migrations 0012–0017) | `select app_tests.phase2_operations();` as the database owner. It builds two organizations, three legal entities, four stations and eight people, runs every check as the `authenticated` role with that person's claims, compares each refusal with its exact message, then raises `TEST_RESULTS {json}` so everything rolls back | 286 passed, 0 failed |
| Phase 1 regression | `db/tests/phase1_hardening_harness.sql` | `select app_tests.phase1_hardening();` | 225 passed, 0 failed |
| Unit tests | `src/test/` | `bunx vitest run` | 26 passed |
| Browser walk-through | `db/tests/browser/` (`setup_org.py`, `setup_station.py`, `shift_flow.py`, `extras.py`) | Python Playwright against the development server with three signed-in test users; the scripts keep their progress in `state.json` and need fresh test users and a new organization for a new run | 24 passed |

Raw results of the 17 December run (`phase2_operations_db.json`, `phase1_regression_after_phase2_db.json`, `phase2_browser.txt`) were named here but were never saved in the repository; this was found in the hardening review. The results of the hardening round are saved and listed below.

Not covered, and why: see "Skipped, blocked or not verified" in `IMPLEMENTATION_STATUS.md`.

## Phase 2 hardening (18 December 2026)
| Suite | Where | How to run | Result | Raw output |
| --- | --- | --- | --- | --- |
| Phase 2 database suite, extended with 103 hardening checks (`h1.`–`h7.`) and 11 more evidence checks | `db/tests/phase2_harness.sql`, installed by migration 0023 | `select app_tests.phase2_operations();` as the database owner; always rolled back | 400 passed, 0 failed, 0 skipped | `docs/test-results/phase2_hardening_db.json` |
| Phase 1 regression | `db/tests/phase1_hardening_harness.sql` | `select app_tests.phase1_hardening();` | 225 passed, 0 failed, 0 skipped | `docs/test-results/phase1_regression_after_hardening_db.json` |
| Concurrency, independent database sessions | `db/tests/concurrency/run.py` | Three temporary signed-in test users (owner, director, pump attendant); each call is its own HTTPS request and database transaction, pairs released together by a barrier; an isolated test organization is created by the script | 13 passed, 0 failed, 0 skipped | `docs/test-results/phase2_hardening_concurrency.txt`, `.json` |
| Browser, desktop 1280×1800 and phone 390×844 | `db/tests/browser/hardening_check.py` | Python Playwright against the development server with the same three users | 21 passed, 0 failed | `docs/test-results/phase2_hardening_browser.txt`, 19 screenshots in `docs/test-results/screenshots/` |
| Unit tests | `src/test/` | `bunx vitest run` | 26 passed, 0 failed | — |
| Type check and production build | — | `oj typecheck -b --noEmit`; `bun run build` | no errors; build exit 0 | — |

People in the database suite (each check runs as the `authenticated` role with that person's claims): owner of organization A, station manager S11, station manager S12, regional manager of legal entity A1, cashier S11, internal auditor, pump attendant S12, inventory officer S12, viewer, owner of organization B, a confirmed account with no membership. Anonymous access is checked through the catalogue and by real unauthenticated requests in the concurrency script.

The fixture no longer depends on the time of day: the business day of the fixture stations is set so that the scenario's shifts fall on known days.

**Not covered in this round** (see `docs/PHASE2_HARDENING.md` for the full list): dedicated checks for assistant station manager, accountant, finance manager and external auditor; overlapping shifts on a shared tank; a backdated supply change into a handed-in report; an unavailable source on a case; the estimated-share label; lint; a formal accessibility audit; Swahili.

## Phase 3, stage 1 (19 December 2026)
| Suite | Where | Command | Result | Raw output |
| --- | --- | --- | --- | --- |
| Phase 3 database suite: real Phase 2 records in an isolated fixture, posted as real roles; always rolled back | `db/tests/phase3_harness.sql` (migration 0032) | `select app_tests.phase3_accounting();` as the database owner | 109 passed, 0 failed, 0 skipped | `docs/test-results/phase3/phase3_db.json` |
| Phase 2 regression | `db/tests/phase2_harness.sql` (migration 0031) | `select app_tests.phase2_operations();` | 400 passed, 0 failed | `docs/test-results/phase3/phase2_regression_after_phase3_db.json` |
| Phase 1 regression | `db/tests/phase1_hardening_harness.sql` | `select app_tests.phase1_hardening();` | 225 passed, 0 failed | `docs/test-results/phase3/phase1_regression_after_phase3_db.json` |
| Concurrency: four reversals and six postings of one record at once | `db/tests/concurrency/phase3_run.py` | needs a signed-in owner of the test organization | 4 passed, 0 failed | `docs/test-results/phase3/phase3_concurrency.txt` |
| Browser, desktop 1280 and phone 390 | `db/tests/browser/phase3_check.py` | needs two temporary test users | 17 passed, 0 failed | `docs/test-results/phase3/phase3_browser.txt` and screenshots |
Not run: lint; a formal accessibility audit; period close racing a posting.

## Phase 3, stage 2 (19 December 2026)
- Database: `select app_tests.phase3_finance();` (`db/tests/phase3b_harness.sql`), 156 checks with isolated fixtures and exact figures or refusal messages: set-up permissions, movements of money (approval by another person, two approvals, money not held, charges, reversal), bank statement import and matching, expenses (tax, station scope, similar expense, petty cash limit, station cash classification, on credit, reversal, recurring), customers and suppliers (invoice, payment, allocation limits, aging against the ledger, supplier payment approval), write-offs, cash flow, tax report, pending approvals, closing, lock, year-end entry, exposure.
- Browser: `db/tests/browser/phase3b_check.py`, two people (owner and finance manager), 17 checks, desktop and phone.
- Unit: `src/test/money.test.ts` (statement file reading, CSV text), `src/test/nav.test.ts` (which screens are live).
- Not automated: simultaneous sessions for stage 2; see `docs/PHASE3_STAGE2.md` section 7.

## Super Admin suite (21 December 2026)
`select app_tests.platform_admin();` (source `db/tests/platform_harness.sql`), 126 checks in one rolled-back transaction with its own Super Admin, invited owner and outsider: who may call each function, creation of an organization with its owner invitation, stations and the station limit, read-only suspension, subscription and recurring revenue, invoices and payments, support requests both ways, people lookup and account suspension, published price caps, usage and system figures, the Super Admin team, and exposure (row-level security, grants, anonymous access, pinned search path). On screen: `db/tests/browser/platform_check.py` (16 checks, desktop) and `db/tests/browser/platform_phone_check.py` (7 checks, 390 px).
