# Test plan

## How tests run
- Unit tests: `bunx vitest run` (`src/test/`).
- Database acceptance checks: `db/tests/phase1_acceptance.sql`, run as the database owner; it rolls itself back.
- Tenant isolation and role checks: run as the `authenticated` role with a real account's identity, then rolled back.
- Browser walk-through: Playwright against the running app with a temporary test account.

## Phase 1 acceptance criteria
| # | Criterion | Check |
| --- | --- | --- |
| 1 | A person outside an organization cannot read or write any of its rows | Database check as an outsider |
| 2 | A station-scoped role does not apply to another station | `src/test/access.test.ts`; station policies use the same rule |
| 3 | Unbalanced journal, duplicate source reference and closed-period posting are refused | Database check |
| 4 | A posted journal cannot be updated or deleted; a reversal preserves the original | Database check |
| 5 | The posting engine cannot be called directly by application users | Database check |
| 6 | Audit log entries cannot be changed or removed | Database check |
| 7 | An unknown invitation is refused; an invitation cannot be accepted by a different email | Browser walk-through |
| 8 | Dashboard totals equal independently summed ledger lines | Browser walk-through against a separate SQL sum |
| 9 | Every sidebar entry opens a working screen or the labelled planned page | `src/test/nav.test.ts` |
| 10 | A read-only viewer cannot add, post, reverse or rename | Database check as a viewer |
| 11 | Signed-out visitors are sent to sign in; non-administrators are refused the platform area | Browser walk-through |

## Later phases
Fuel operation tests (meter difference, rollover, replacement, mid-shift price change, calibration tests, returns, deliveries during dispensing, cumulative variance) in Phase 2; financial statement and costing tests against independently calculated results in Phase 3; credit reservation and duplicate document tests in Phase 4; AI grounding, refusal and prompt-injection tests in Phase 5; forecasting backtests in Phase 6; offline sync conflict and idempotency tests in Phase 8.
