# Implementation status

Last updated: 22 December 2026 (UX foundation)

## Procurement form preparation (22 December 2026)

The development branch includes a reusable controlled fuel-product line editor for future purchase requests, quotations and orders. It supports multiple product lines, scoped product choices supplied by the eventual checked setup RPC, exact quantity and price text, add/remove, format validation, and disabled controls during saving. It does not calculate financial totals, assume RPC argument names, persist drafts, register a planned screen as live, or call a procurement database function. The Lovable Phase 4A draft was still running with no committed backend diff at inspection. Integration remains blocked until the checked backend contract and database tests are available. No Lovable credits were used for the editor. Local verification: 60 unit tests, TypeScript and production build passed.

## Fuel receiving review UX (22 December 2026)

While Phase 4A procurement backend work is being prepared separately, the existing delivery review now filters its loaded records by decision status and measurement/capacity exceptions, combines these with supplier/reference search and missing-order-detail filters, and disables the approval action for above-safe-capacity exceptions while retaining rejection. The server's existing refusal remains authoritative. The screen still uses the existing fuel delivery records; no purchase order or goods receipt is simulated. Local checks: 56 unit tests, TypeScript and build passed; signed-in browser and database acceptance tests not rerun for this frontend-only change.

## Accounting approval queue UX (22 December 2026)

On the development branch: responsive approval records, explicit registered-company scope, search by description/person/station, and filters for all records, records ready for the signed-in member's decision, records ready to post, and records without an available action. Dashboard task links open the matching filter. The UI preserves exact decimal amounts and the RPC's per-record flags; unsupported subjects, inconsistent states and self-approval never expose a decision button. No database, approval policy, generated files, or live app changes were made.

Verification: 54 frontend tests (including six new approval-queue tests), TypeScript and production build; signed-in operational and accounting tests remain unverified in this workspace. See the open Phase 1 launch gates below. Phase 4 procurement and corporate credit still depend on Lovable-owned backend work; no Lovable credits were consumed by this change.

## UX foundation (22 December 2026)

The development branch now limits navigation and search to implemented screens the member may view, indexes those screens by route, module, plain-language aliases and selected Kiswahili terms, and uses "registered company" in the main user-facing scope controls. The shared operational and financial form dialog now warns before discarding edited values, protects browser close/reload, prevents closure while saving, and fits narrow phone viewports. New organizations receive a concrete first-station setup guide; the onboarding page explains the next three setup steps. Core shell, search, scope and form controls have English/Kiswahili labels.

Verification on the development branch: 46 unit tests passed; TypeScript check passed; production build passed; focused lint reported 0 errors and 6 pre-existing fast-refresh warnings; unauthenticated local browser smoke test passed at a 360 × 800 viewport. Signed-in browser suites were not rerun because their stored test sessions were not available in this workspace, and no live or production financial data was accessed.

Phase 4 remains unstarted because the generated client has no purchase-order, supplier-costing, corporate-credit, vehicle, driver, limit or authorization RPCs. The dependency-ordered frontend/backend split and four compact Lovable-owned backend tasks are recorded in `docs/V1_DELIVERY_PLAN.md`. No Lovable task was initiated and no credit spend was authorized.

## Super Admin suite (21 December 2026)
Built at the owner's request outside the phase order; full report in `docs/SUPER_ADMIN.md` (migrations 0041–0043). The Platform area now has: Organizations (create with owner invitation, stations, plan, trial, station limit, suspend and reactivate), Billing (invoices and payments recorded by hand, recurring revenue), Plans and prices, Usage, Support (requests both ways, people lookup, account suspension), Prices and connections, System, Team, Feature switches, Audit log. Members of an organization have "Contact support" in the account menu.

| Suite | Result |
| --- | --- |
| Super Admin database suite | 126 passed, 0 failed (first run) |
| Phase 3 stage 2 / stage 1 regression | 156 / 109 passed, 0 failed |
| Phase 2 / Phase 1 regression | 400 / 225 passed, 0 failed |
| Browser, desktop | 16 passed, 0 failed (after one correction to the script) |
| Browser, phone | 7 passed, 0 failed (after one layout fix) |
| Unit tests | see `docs/SUPER_ADMIN.md` |

Not built: AI usage and allowances (no AI feature exists yet), online payment, automatic emails, connections to outside services, a limited support role, access to a customer's records for support, stations reading the published price caps.

**Phase 3 (Accounting and Financial Control): every item of the specification's Phase 3 list has a built and tested part (stages 1 and 2). Not published, not production ready, not reviewed by an accountant. Details still not built and what is not verified are listed in `docs/PHASE3_STAGE2.md` sections 6 and 7.** The owner closed the Phase 2 gate on 19 December 2026 and, the same day, chose autopilot: work moves from phase to phase without a go-ahead message and pauses only for business decisions. Phase 4 has not been started.

## Phase 3, stage 2 (19 December 2026)
Approvals by a second person, bank accounts and petty cash, movements of money, bank statement import and matching, expenses, customers and suppliers with aging, tax codes and tax report, cash flow statement, closing checklist, period lock, year-end entry, write-offs, combined statements. Full report: `docs/PHASE3_STAGE2.md` (migrations 0033–0040).

| Suite | Result |
| --- | --- |
| Stage 2 database suite | 156 passed, 0 failed |
| Stage 1 database suite, regression | 109 passed, 0 failed |
| Phase 2 regression | 400 passed, 0 failed |
| Phase 1 regression | 225 passed, 0 failed |
| Browser, two people, desktop and phone | 17 passed, 0 failed (run in two parts after one defect was fixed) |
| Unit tests | 30 passed |

Live now in addition to stage 1: Cash Overview, Bank Accounts, Cash Transfers, Bank Reconciliation, Expense Dashboard, Expense Requests, Expense Categories, Accounts Receivable, Accounts Payable, Cash Flow Statement, Tax Management, Financial Closing, Consolidation, Pending Approvals. Still planned pages in Phase 3: Non-Fuel Sales, Sales Adjustments, Payment Methods. Every legal entity must confirm its account mapping again (six new accounts) before anything posts.

## Phase 3, stage 1 (19 December 2026)
Posting of approved operational records to the ledger, stock value at a moving weighted average, reversal, and the first financial statements. Full report with posting rules, migrations 0024–0032, tests, data counts, what is not built or verified and the owner decisions: **`docs/PHASE3_STAGE1.md`**.

| Suite | Result |
| --- | --- |
| Phase 3 database suite | 109 passed, 0 failed |
| Phase 2 regression | 400 passed, 0 failed |
| Phase 1 regression | 225 passed, 0 failed |
| Concurrency, independent sessions | 4 passed, 0 failed |
| Browser, desktop and phone | 17 passed, 0 failed |
| Unit tests | 27 passed |

Live now: Operational Postings, Accounting Settings, Journal Entries, Chart of Accounts, Trial Balance, Profit and Loss, Balance Sheet, Financial Periods, Inventory Valuation. Still planned in Phase 3: cash flow statement, receivables and payables, cash and bank, expenses, tax management, financial closing, consolidation, exports.

## Phase 2 hardening (18 December 2026)
Seven findings of the independent Phase 2 review were reproduced on commit `d02de2a` and fixed by migrations 0018–0023 with matching screen changes. Full report with before and after, role matrix, tests, data counts, what is not verified and the owner decisions: **`docs/PHASE2_HARDENING.md`**.

| Suite | Result |
| --- | --- |
| Phase 2 database suite | 400 passed, 0 failed |
| Phase 1 regression | 225 passed, 0 failed |
| Concurrency, independent sessions | 13 passed, 0 failed |
| Browser, desktop and phone | 21 passed, 0 failed |
| Unit tests; type check; production build | 26 passed; clean; exit 0 |

Statements below this section describe the 17 December state. Where the hardening changed a rule, the hardening report and the rule documents are authoritative. In particular: the raw result files named below were never saved in the repository; a corrected case now waits for independent closure instead of staying open with its old figure; evidence upload and download, shift submission, transfer receipt and ledger posting races have now been exercised.

## Phase 1 gates carried forward
| Gate | Status | Evidence |
| --- | --- | --- |
| Live owner sign-in to the Platform area | Open — owner action | Not exercised; nobody was impersonated |
| Sign-up confirmation, password reset and invitation email delivery | Open — owner action | No inbox receipt observed. Invitation links are shared manually and labelled so. Three invitations were created and accepted through the app in the Phase 2 walk-through by handing the link over, not by email |
| Multi-factor sign-in before production financial data | Open — not built | Pending against the specification |
| Review by a qualified Tanzanian accountant; tax completeness | Open — owner action | Net profit after tax is shown only when tax is recorded; Phase 2 posts nothing to the ledger |
| Two-session duplicate posting and period-close / post race on the ledger | Open | Not run. A true simultaneous test was run for one Phase 2 action only (see browser check 22) |
| Independent verification of test outputs | Open | Raw outputs are tracked in `docs/test-results/` |
| Removal of inactive test sign-ins | Open | Two sign-ins from Phase 1 remain. The three Phase 2 test users are temporary and are removed by the platform when the work session ends; this was not observed |
| Full security review | Open | — |

## What Phase 2 delivers
- **Station setup:** products, tanks (capacity, safe working level, minimum reserve), versioned calibration charts with approval, pumps, nozzles with their supplying tank (one tank, or several with stated shares totalling 100%), meter events (opening, rollover, reset, replacement, calibration) with approval, station operating calendar, shift patterns, tolerances, opening balances, effective-dated prices and manually entered regulatory caps.
- **Daily work:** guided six-step shift opening for phones, records during the shift (sales by payment type, collections, prepayments, deposits, expenses, transfers, refunds, non-sale dispensing, meter checkpoints, incidents), guided closing with a calculation preview, submission, review by a second person, correction requests, reopening with approval, re-reconciliation, daily station report and its approval, evidence files in private storage.
- **Engines in the database:** meter and sales engine, stock movement record and book balances, delivery measurement, transfers with in-transit quantity, GoFuel Verify reconciliation (versioned runs with a snapshot of every input), discrepancy cases, events awaiting accounting.
- **Screens made live (30 route files):** Operations Dashboard, Daily Operations, Open Shift, Close Shift, Shift History and shift detail, Pump Readings, Tank Readings, Daily Closing, Shift Reconciliation; Inventory Overview, Underground Tanks and tank details, Stock Movements, Fuel Deliveries, Stock Transfers, Tank Calibration, Inventory Adjustments, Variance Analysis; All Pumps, Nozzle Configuration, Meter History; Sales Dashboard, Payment Breakdown and fiscal comparison, Fuel Prices; Discrepancy Cases and case detail; Station Overview, Station Performance, Station Configuration; Products. Procurement, accounting, customers, suppliers, corporate, AI, hardware, people and offline screens still open the planned page.

## Migrations
`0007_phase2_fuel_infrastructure`, `0008_phase2_inventory_and_cases`, `0009_phase2_shifts_and_daily_records`, `0010_phase2_verify_engine_and_reports`, `0011_phase2_evidence_rules_and_demo_operations`, `0012_app_tests_phase2_operations_harness`, `0013`, `0015`, `0016`, `0017` (harness revisions), `0014_phase2_corrections_reopen_and_latest_gap`. Readable sources are in `db/phase2/` and `db/tests/phase2_harness.sql`. No migration drops or rewrites a Phase 1 object; `ops_reverse_source`, `approve_shift_reopen`, `fuel_overview` and `tank_variance_analysis` were replaced by later Phase 2 migrations.

## Test results (17 December 2026)
| Suite | Command | Result |
| --- | --- | --- |
| Phase 2 database harness, isolated fixtures, real `authenticated` role, rolled back | `select app_tests.phase2_operations();` | 286 passed, 0 failed (after migration 0017; no database change since). `docs/test-results/phase2_operations_db.json` |
| Phase 1 database harness, rerun after all Phase 2 migrations | `select app_tests.phase1_hardening();` | 225 passed, 0 failed. `docs/test-results/phase1_regression_after_phase2_db.json` |
| Unit tests | `bunx vitest run` | 26 passed, 0 failed (19 from Phase 1 kept; 2 navigation tests and 5 operations-helper tests added) |
| Type check and build | `tsgo -b --noEmit`; platform build after the last change | no errors; build OK |
| Lint | `bunx eslint . --rule 'prettier/prettier: off'` | 0 errors, 18 warnings (fast-refresh hints). With formatting rules on, `bun run lint` reports about 5,900 formatting differences across the whole project, old and new files alike; formatting was not changed in this phase |
| Browser walk-through | `db/tests/browser/*.py` | 24 passed, 0 failed in the final runs. `docs/test-results/phase2_browser.txt` |

Harness groups (286): accounting 4, anon 2, audit 1, baseline 4, calibration 18, case 10, cash 4, catalog 8, config 11, correction 16, daily 7, delivery 15, escalate 4, evidence 7, immutable 9, incident 1, meter 21, money 9, nonsale 6, price 11, rls 6, sales 3, scope 13, shift 45, stock 11, tank 9, tolerance 6, transfer 12, variance 1, verify 5, write 7.

Worked examples asserted in the harness with exact values: meter 1000.250 to 1500.750 = 500.500 L; rollover 99990 to 20 with modulus 100000 = 30 L only with an approved rollover event; 100 L at 3,000 + 50 L at 3,100 = TZS 455,000 and a refusal without the checkpoint; 10 L returned test and 5 L internal use excluded from sales, only the returned test restored to book; tank 10,000 + 5,000 + 10 − 1,200 − 200 = 13,610 expected, 13,590 physical, −20 L; chart 100 mm = 1,000 L, 200 mm = 2,500 L, 150 mm = 1,750 L and refusal outside the chart; delivery 8,000 to 12,700 with 300 dispensed = 5,000 L measured against 5,050 declared, −50 L; cash 100,000 + 2,000,000 + 150,000 + 50,000 + 20,000 − 40,000 − 1,800,000 − 30,000 − 10,000 = 440,000 expected, 430,000 counted, −10,000; sales gap 450,000 − 455,000 = −5,000.

### Failures found on the way
- First Phase 2 harness run: 273 passed, 13 failed. 12 were defects in the tests (a result read in the same statement as the action; one count not limited to the station) and 1 was a wrong expected value (−21 L instead of −19 L). An earlier fixture failure exposed a real defect: approving a reopening matched the wrong request. Fixed by migration `0014`.
- Browser walk-through: six runs stopped. Five were mistakes in the script (an address expectation, three ambiguous element matches, one formatting expectation). One was an application defect: the height check on the Tank Calibration screen called a database function that signed-in people may not call. The screen now uses the permitted function and checks against the approved chart only.

### Baseline preserved
4,223 journals in the ledger before and after; demo November 2026 revenue TZS 2,438,382,710.00 unchanged (queried after the walk-through); the test organization has 0 journals. Phase 2 writes nothing to `journal_entries`, `journal_lines` or `posting_events`.

## Skipped, blocked or not verified
- **Concurrency.** One true simultaneous test was run: eight parallel submissions of one stock adjustment with the same request key over separate connections left exactly one record. Simultaneous shift submission by two sessions, simultaneous transfer receipt and the Phase 1 ledger races (duplicate posting; period close against posting) were **not** run. Sequential retries of shift submission, delivery, transfer and reconciliation are covered by the harness.
- **Browser coverage.** Not exercised in the browser: stock transfers (needs two tanks of one product; covered by 12 harness checks), evidence upload and download (7 harness checks cover registration and access rules; no file was uploaded through the screen), meter rollover, reset and replacement, price change with a checkpoint during a shift, incident reporting, two-tank nozzle supply, the demonstration organization's seeded scenario (opening it would add entries to the demo audit trail).
- **Time to close.** The target of closing a shift in under 15 minutes was not measured; it needs a pilot with real managers.
- **Swahili.** Not added for the manager flow. No language switch is shown.
- **Offline.** Nothing is stored offline. The connection indicator shows the device's real state; a shift-opening draft is kept on the device and labelled "not yet saved". Real offline sync is Phase 8.
- **Names of colleagues.** A reviewer whose role does not include viewing users sees "Another team member" instead of the name of the person who entered a record.
- **Stale case after correction.** When a corrected report no longer shows a difference, the case opened by the earlier version stays open with its original figures until a reviewer closes it. In the walk-through the cash case stayed open after the cash count was corrected.
- **Regulatory prices.** No EWURA price is fetched or verified. A cap is used only if the organization typed it in; otherwise compliance is shown as not verified.
- **Stock value.** Not shown; costing is Phase 3.

## Left behind by testing
- A disposable organization "ZZ Browser Test 43180" with two stations, one tank, one shift, one delivery, three cases and its audit trail. It has no ledger entries. Organizations cannot be deleted by design; a platform administrator can suspend it.
- The existing second real organization and the demonstration organization's ledger were not touched. The demonstration organization gained the fictional Mikocheni operations scenario through migration `0011` (operational records only).

## Owner decisions and actions
1. The Phase 1 actions still stand: sign in as `ag@gofuel.africa` and open the Platform area; test password reset; choose a sender domain; accountant review.
2. Decide whether a reviewer should see colleagues' names without the permission to view users.
3. Decide whether a case should close itself when a corrected report removes the difference, or stay open for a person to close (current behaviour).
4. Decide the tolerances each station starts with. Until configured, every tolerance is zero and any difference opens a case.
5. Approve a pilot station to measure the time to close a shift.
6. Suspend or keep the test organization.

## Phases 3–9
Not started. Scope and gates are in the approved plan (`.lovable/plan/`).
