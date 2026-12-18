# Phase 2 hardening — acceptance-gate report

Date: 18 December 2026 (UTC). Baseline: commit `d02de2a7066095f1851147a752b204db91600d80`. Code state of this report: see "Commit" at the end.

**Update, 19 December 2026: the owner closed the Phase 2 gate and authorised Phase 3. No independent review of this round is on record; the lists under "Not verified or not built" and the owner decisions below still stand.**

Status when this report was written — **Gate: OPEN.** The seven findings are fixed in the database and on the screens and the checks below pass. The gate stays open for independent review, for the items listed under "Not verified or not built", and for the owner decisions at the end. Nothing was published. Phase 3 was not started. GoFuel AI is not production ready.

## 1. Findings: before and after
| # | Finding | Before (reproduced on the baseline) | After | Evidence |
| --- | --- | --- | --- | --- |
| 1 | Granular authorization | A pump attendant (`operations.create/view`, `pumps.create/view`) could read every money entry, cash count, reconciliation result, case and accounting event of the station, and could record and remove money entries | Readings and money are separate rights, enforced by row-level security, column grants and checked functions that remove sales and cash parts from embedded results | 37 `h1.` checks; real attendant session: 0 money rows, HTTP 403 on cash columns and on run figures, no accounting events, fuel-only results; screenshots 08–10 |
| 2 | Stock variance aggregation | `ops_dashboard` added the closing gap of every shift: the same −50 L on three shifts showed −150 L | Per tank: outstanding gap, gap at start, net change, movement towards shortage and towards surplus, readings usable / not comparable / missing; shortages and surpluses apart | 13 `h2.` checks with the three examples of the review; screenshots 01, 02, 06, 14 |
| 3 | Tank supply and time | `shift_calc` used the supply in effect at closing; `set_nozzle_tanks` had no open-shift guard | Supply copied at opening and immutable; change refused during a shift, in the future, or into a handed-in report; one station lock for opening, supply change, submission and review | 4 `h3.` checks; race run twice with both outcomes consistent |
| 4 | Discrepancy lifecycle | Live cash case showed −TZS 10,000 while its current run showed 0.00 | Original figure kept, current figure follows the latest run, corrected cases wait for independent closure, recurrence reopens the same case, history of every run | 22 `h4.` checks; the live case corrected by migration 0020; real-session scenario; screenshots 11, 12 |
| 5 | Daily report locking | `open_shift` did not refuse an approved business date; the business date could be chosen | Date derived by the server; opening, movements, readings, meter events, prices, reopening and reconciliation refused on an approved day; report row immutable; late-correction workflow not built and therefore refused | 12 `h5.` checks; race of day approval against a late opening; screenshots 07, 13 |
| 6 | Accounting event consistency | `shift_rereconcile` let an approved report get a new run while its queued events kept the old payload | No recalculation in place; reopening supersedes events and withdraws later approvals; events keyed by report and run version; approval recalculates and compares in one transaction | 14 `h6.` checks; double approval race queues each event once; invariants in section 6 |
| 7 | Evidence and verification | Any file attached to the shift marked several sources "evidence attached" | A file is linked to one record and raises only that record's source; storage existence, type and size checked from storage; own-folder uploads; no overwrite or delete; nobody can claim independent verification | 18 `evidence.` checks, 1 `h7.` check; real upload, signed link, forged upload, overwrite, delete and unregistered file in the browser run; screenshot 05 |

## 2. Role and action matrix (operations)
Rights come from `role_permissions`; the matrix below is what the functions and policies enforce at a station where the role is granted. R = may read, W = may do, — = refused by the database.

| Action or data | Pump attendant | Inventory officer | Cashier | Assistant manager | Station manager | Regional manager | Accountant | Finance manager | Internal auditor | External auditor | Viewer | Director / Owner |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Open a shift | W (no float) | — | — | W | W | W | — | — | — | — | — | W |
| Meter and non-sale records | W | — | — | W | W | W | — | — | — | — | — | W |
| Tank readings (shift and spot) | W (shift) | W | — | W | W | W | — | — | — | — | — | W |
| Read litres, tanks, fuel results, fuel cases | R | R | — | R | R | R | R (inventory) | R | R | R (inventory) | R | R |
| Cash sales entry | — | — | W | W | W | W | — | — | — | — | — | W |
| Credit, electronic sales, discount entry | — | — | W | W | W | W | — | — | — | — | — | W |
| Expense, refund, deposit, collection, prepayment, transfer entry | — | — | W | W | W | W | W | W | — | — | — | W |
| Remove a money entry | — | — | W (own kind) | W | W | W | W (cash) | W (cash) | — | — | — | W |
| Cash count; opening float | — | — | W | W | W | W | W | W | — | — | — | W |
| Read sales entries, sales gap, payment types | — | — | R | R | R | R | R | R | R | R | R | R |
| Read cash entries, cash count, deposits, cash case | — | — | R | R | R | R | R | R | R | R | R | R |
| Approve a discount | — | — | — | — | — | W | — | — | — | — | — | W |
| Approve an expense or refund | — | — | — | — | — | W | — | W | — | — | — | W |
| Submit a shift report | — | — | — | — | W | W | — | — | — | — | — | W |
| Review, approve, request correction, approve reopening, approve the day | — | — | — | — | — | W | — | — | — | — | — | W |
| Assign a reviewer, close or reopen a case | — | — | — | — | — | W | — | — | W | — | — | W |
| Comment on a case they may read | — | W (fuel) | W (money) | W | W | W | W (money) | W (money) | W | — | — | W |
| Events awaiting accounting | — | R (stock) | R (sales, cash) | R (own kinds) | R (own kinds) | R | R | R | R | R | R | R |
| Change tank supply, prices, tolerances | — | — | — | — | — | — | — | — | — | — | — | W |

Rules that hold for every role: nobody approves an entry they recorded, reviews a report they submitted, approves their own reopening request, approves a day containing a shift they submitted, or closes a case raised by their own report. Anonymous visitors have no table privilege and can call only the invitation lookup.

Tested with their own identity: owner, station manager (two stations), regional manager, cashier, internal auditor, pump attendant, inventory officer, viewer, owner of another organization, account with no membership, anonymous. **Not tested with a dedicated identity:** assistant station manager, accountant, finance manager, external auditor, director (the director was used as approver in the concurrency and browser runs).

## 3. Migrations
| Id | File | Content |
| --- | --- | --- |
| 0018 | `phase2_hardening_access_and_evidence` | Findings 1 and 7 (`db/phase2/07_hardening_access_evidence.sql`) |
| 0019 | `phase2_hardening_engine` | Findings 3, 4, 5, 6 and the calculation `gofuel-verify-2` (`08_hardening_engine.sql`) |
| 0020 | `phase2_hardening_stock_gap_and_case_correction` | Finding 2, dashboard, correction of existing cases (`09_hardening_stock_gap.sql`) |
| 0021 | `phase2_hardening_fixes` | Gap analysis failed for a tank with no earlier reading; two indexes (`10_hardening_fixes.sql`) |
| 0022 | `phase2_hardening_one_case_per_tank` | One open fuel case per tank; no litre totals for people who may not see litres (`11_hardening_one_case_per_tank.sql`) |
| 0023 | `app_tests_phase2_harness_revision_5_hardening` | Test suite only (`db/tests/phase2_harness.sql`) |

Live functions against the repository: before the round all 122 live functions matched their sources. Each migration of the round is a byte copy of its source file, so the live functions are the ones in `db/phase2/` and `db/tests/`. The parked drafts in `db/phase2/drafts/` were corrected, applied and removed.

## 4. Tests
| Suite | Passed | Failed | Skipped | Raw output |
| --- | --- | --- | --- | --- |
| Phase 2 database suite (286 earlier checks kept or updated, 114 added) | 400 | 0 | 0 | `docs/test-results/phase2_hardening_db.json` |
| Phase 1 regression | 225 | 0 | 0 | `docs/test-results/phase1_regression_after_hardening_db.json` |
| Concurrency with independent database sessions | 13 | 0 | 0 | `docs/test-results/phase2_hardening_concurrency.txt` |
| Browser, desktop and phone | 21 | 0 | 0 | `docs/test-results/phase2_hardening_browser.txt` |
| Unit tests | 26 | 0 | 0 | — |
| Type check; production build | clean; exit 0 | | | — |

Earlier checks whose expectation changed because the rule changed (9): two business-date refusals (new message); event reference format (now with run version) in three checks; the cashier's dashboard (now allowed, money only, no litres); the variance analysis (a missing baseline is unknown, not zero); the float message format; storage deletion (refused earlier by storage itself).

Failures on the way, all recorded: the gap analysis crashed for a tank with no earlier reading (fixed, 0021); 14 first-run failures of new checks, of which 13 were mistakes in the checks (results read in the same statement as the action, ordering by equal timestamps, two wrong expected counts) and 1 was a changed message; the browser script stopped six times on its own mistakes (station name, text matching, a shift already submitted by an earlier run) and never on an application defect. One design change came out of testing: a worsening fuel gap is now carried on the tank's open case instead of opening a second case.

### Concurrency (independent sessions, released together)
| Check | Outcome |
| --- | --- |
| Shift opening against a tank supply change, trial 1 | Shift opened on its recorded supply; the change was refused |
| Same, trial 2 | The change won; the opening was refused (reading for the new tank missing) |
| Two people receive 300 L + 300 L of a 500 L transfer | One accepted, one refused; 300 L received |
| The same receipt request twice | One receipt; book stock exact |
| Three submissions of one shift report | One run, one dispensing movement, the same run id returned three times |
| Two approvals of one report | One accepted, one refused; each accounting event queued once |
| The same journal request twice | One journal; the other request refused as already posted |
| Two different journal requests | Two balanced journals with distinct numbers |
| Day approval against a late shift opening | The opening won; the day stayed open and the approval was refused. The other order was not observed in a race; it is asserted in sequence (opening refused after approval) |

The period-close against posting race of Phase 1 was **not** run.

### Screens
19 screenshots in `docs/test-results/screenshots/`: owner desktop (01–07), pump attendant desktop and phone (08–10), independent reviewer desktop and phone (11–12), demonstration organization as read-only viewer (13–14). Colours and layout are unchanged (golden yellow `#FFC107`, black `#101010`, white `#FFFFFF`).

## 5. Data
| | Before | After |
| --- | --- | --- |
| Public tables, all with row-level security | 57 | 58 (`shift_nozzle_tanks`) |
| Journals in the demonstration organization, unbalanced | 4,223 / 0 | 4,223 / 0 |
| Journals in total | 4,223 | 4,226 (3 test journals in the hardening test organization) |
| Demonstration November 2026 revenue | TZS 2,438,382,710.00 | TZS 2,438,382,710.00 |
| Events outside the test organization: awaiting / superseded | 11 / 3 | 11 / 3 |
| Shifts, runs, stock movements, cases outside the test organization | 4 / 4 / 16 / 5 | 4 / 4 / 16 / 5 |
| Case history lines outside the test organization | 7 | 11 (3 recalculated, 1 awaiting closure, written by migration 0020) |
| Duplicate event references; active events on a run that is not current | 0 / 0 | 0 / 0 |
| Anonymous table privileges; functions callable by anonymous | 0 / `get_invitation` | 0 / `get_invitation` |
| Security-definer functions without a pinned search path | 0 | 0 |

Left behind by testing: two organizations named "Hardening Concurrency Test 20261218-…" (one empty after a setup mistake in the test; one with 2 stations, 3 tanks, 3 shifts, 1 transfer, 1 cash case awaiting closure, 7 small evidence files, 3 journals). The three test users are temporary. One test user joined the demonstration organization as a read-only viewer to take screenshots 13 and 14; that membership is audit-logged there. Organizations cannot be deleted by design; a platform administrator can suspend them.

## 6. Not verified or not built
- **Reviewer notification** when a case is reopened: no notification channel exists in Phase 2. The reopened case is counted on the dashboard and marked on the case; nobody is notified.
- **Late-correction workflow** for a closed day and a **segmented workflow** for a supply change during a shift: not built; both situations are refused.
- **Not asserted by a check:** overlapping shifts on a shared tank (the rule exists and marks the reading not comparable; the concurrency run did not produce two open shifts); a backdated supply change into a handed-in report; the "source unavailable" state of a case; the estimated-share label; a spot tank reading dated into a closed day; electronic collections and prepayments inside the amount awaiting settlement; zero throughput; several products in one gap analysis; the overdue count.
- **Exports:** Phase 2 has no export of operational data; none was added, so none was reviewed.
- **Backdated stock entries.** A movement recorded later with an earlier time changes the book figure of earlier opening and spot readings in the gap analysis (seen in the test data: a transfer dated two minutes before a shift opened). Closing readings of handed-in shifts are not affected. Whether to refuse backdating before an existing reading is not decided.
- **Evidence:** no malware scan; no content hash calculated by GoFuel (the storage tag is kept).
- **Lint** was not run in this round. **Accessibility** was not audited beyond the roles and labels the browser checks use. **Swahili** is not built; it remains an outstanding pilot requirement.
- **Phase 1 gates remain open:** real email delivery (confirmation, password reset, invitations), verified platform administrator sign-in, multi-factor sign-in, period-close against posting race, tax completeness, accountant sign-off on mappings, full security review. No email, DNS or credential setting was changed.
- **Earlier claim corrected:** the raw result files named in the 17 December report were never saved in the repository.

## 7. Decisions for the owner
1. **Fuel cases:** one open case per tank, updated by later shifts (built, as agreed on 18 December). Confirm it should stay.
2. **Who approves expenses, refunds and discounts.** A station manager cannot; a regional manager, finance manager (expenses, refunds), director or owner can. Existing entries with only a typed name show as "declared, not yet approved".
3. **Book stock shown to the person measuring a tank.** Unchanged; hiding it would make the reading independent of the book.
4. **Cashier and dashboards.** A cashier now sees the operations dashboard with money of their station and no litres.
5. **Backdated stock entries** (section 6).
6. **Tolerances** are unchanged; every unconfigured tolerance is still zero.
7. Suspend or keep the two test organizations.

## Commit
Code, migrations, tests and results of this round are in commit `20e5f46ab72eab1dcac55a2a680415373d4b8ece` (branch history: `230535f`, `6d7c8fe`, `3aef89c`, `9f5c0b9` applied the migrations; this commit adds the screens, tests, results and documents). The commit that records this line follows it and changes only this file.
