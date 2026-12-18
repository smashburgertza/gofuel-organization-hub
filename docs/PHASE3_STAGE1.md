# Phase 3, stage 1 — posting, stock value and statements

Date: 19 December 2026 (Africa/Dar_es_Salaam). **Phase 3 is in progress, not complete.** This stage is built and tested for internal development. Nothing was published. GoFuel AI is not production ready, and none of the accounting below has been reviewed by a qualified accountant.

## 0. Gate decision recorded
The owner closed the Phase 2 acceptance gate and authorised Phase 3 on 19 December 2026 (message "close the Phase 2 gate and commence Phase 3"). This is an owner decision. No independent review of the hardening round (`docs/PHASE2_HARDENING.md`) is on record, its "not verified or not built" list still stands, and its owner decisions 2 to 7 were left as built. The Phase 1 gates (email delivery, platform administrator sign-in, multi-factor sign-in, accountant review, tax completeness, full security review) remain open.

## 1. What this stage delivers
| Area | Built |
| --- | --- |
| Accounting settings per legal entity | Tax on sales (not chosen / none / included in prices at a rate the business enters), posting start date, confirmation of the account mapping |
| Account mapping | 18 general posting accounts and 3 per product (stock, sales, cost of sales); 10 accounts added to every chart; a change withdraws the confirmation |
| Posting of operational records | Opening stock, fuel delivery, fuel sales, cash custody, fuel dispensed without a sale, stock adjustment, stock transfer. One record at a time, in date order, by a person with the right to post |
| Stock value | Moving weighted average by station and product; quantity and value move together; history of every change |
| Reversal | A posting is reversed with a reason (latest first); the reversal journal and the stock value correction are written together; the record can then be posted again or reopened in operations |
| Protection of posted figures | A posted report cannot be reopened, nor its approval withdrawn, until its posting is reversed |
| Statements | Journal list and detail with source record, account statement with running balance, trial balance, profit and loss with comparison, balance sheet, stock valuation |
| Ledger tools | Manual journal and reversal on screen, chart of accounts maintenance, period list with close and reopen |

Screens made live (9): Operational Postings, Accounting Settings, Journal Entries, Chart of Accounts, Trial Balance, Profit and Loss, Balance Sheet, Financial Periods, Inventory Valuation.

## 2. Posting rules (for accountant review)
Journal date is the business date of the record. Station and product are dimensions on the lines. Amounts are `NUMERIC`, rounded to two decimals.

| Record | Debit | Credit |
| --- | --- | --- |
| Opening stock | Stock (product), value entered at posting | Opening balance equity |
| Fuel delivery | Stock (product), measured litres at the value entered at posting | Goods received not invoiced |
| Fuel sales | Cash, mobile money clearing, card clearing, bank transfer clearing, customer debts, other clearing — as declared by payment type; approved discounts; cost of sales at average cost | Sales by meter at the prices in effect (per product, with litres); tax on sales when included in prices; stock at average cost |
| …difference between declared payments and sales by meter | Station differences under review (when payments are lower) | Station differences under review (when higher) |
| Cash custody | Cash for debts collected and prepayments in cash; clearing for those paid electronically; cash in transit for bank deposits and handovers; station expenses awaiting classification; refunds | Customer debts; customer prepayments; station cash |
| …counted cash differs from expected | Station differences under review (short) | Station differences under review (over) |
| Dispensed without a sale | Internal fuel use and testing, at average cost (tests returned to the tank: nothing) | Stock |
| Stock adjustment | Approved stock losses (loss) or stock (gain), at average cost | Stock (loss) or stock gains (gain) |
| Stock transfer | Stock at the receiving station for the litres received; differences under review for litres not received | Stock at the sending station for the litres dispatched, at its average cost |

- Sales by payment type are only in the fuel sales posting; cash custody never repeats them. After both postings the ledger's station cash moves by exactly counted cash minus opening float.
- A bank deposit moves cash to "cash in transit". The bank account is debited only when someone records it (today: a manual journal); no bank statement is connected.
- Shortages and overs are never expensed and never called a loss by a posting. They stay in "Station differences under review" until a person writes them off or collects them by journal.
- A report with discounts, expenses or refunds that nobody approved or rejected is not posted; it must be reopened, decided and approved again.
- Tax: nothing is separated until the legal entity chooses. With "included in prices" the tax is `amount × rate ÷ (100 + rate)`, per product, and discounts and refunds reduce it. No rate is supplied by GoFuel.
- Average cost: new value = old value + receipt value; an issue takes `litres × value ÷ quantity`, and the last litres take all remaining value. An issue larger than the valued quantity is refused. A gain cannot be valued when no value is on record.
- Order: a record cannot be posted before an earlier unposted record of the same station (business date, then order of arrival). A posting cannot be reversed while later postings of the station stand.
- Records dated before the posting start date are never posted. The demonstration entities start on 17 December 2026, the day after their existing ledger ends, so their six operational records stay unposted and demonstration figures are unchanged.

## 3. Migrations
| Migration | Source | Content |
| --- | --- | --- |
| 0024 | `db/phase3/01_posting_and_costing.sql` | Settings, mapping, stock value tables, queue states, posting, reversal, guards |
| 0025 | `db/phase3/02_statements_and_ledger_tools.sql` | Statements, journal views, valuation, periods, chart maintenance |
| 0026, 0028, 0030, 0032 | `db/tests/phase3_harness.sql` | Phase 3 test suite and three revisions |
| 0027 | `db/phase3/03_fixes.sql` | Reason shown first for records before the start date |
| 0029 | `db/phase3/04_queue_amounts.sql` | Queue returns declared amount and difference as exact amounts |
| 0031 | `db/tests/phase2_harness.sql` | Two Phase 2 checks made independent of the time of day |

New tables (4): `accounting_settings`, `account_mappings`, `inventory_cost_balances`, `inventory_cost_movements`. `pending_posting_events` gained posting and reversal columns and the states `posted` and `reversed`. `reverse_journal`, `set_period_status`, `pending_posting_guard` and `legal_entity_after_insert` were replaced. No table or column was dropped; no existing journal or event was rewritten.

## 4. Tests
| Suite | Passed | Failed | Skipped | Evidence |
| --- | --- | --- | --- | --- |
| Phase 3 database suite (`select app_tests.phase3_accounting();`) | 109 | 0 | 0 | `docs/test-results/phase3/phase3_db.json` |
| Phase 2 regression | 400 | 0 | 0 | `docs/test-results/phase3/phase2_regression_after_phase3_db.json` |
| Phase 1 regression | 225 | 0 | 0 | `docs/test-results/phase3/phase1_regression_after_phase3_db.json` |
| Concurrency, independent sessions | 4 | 0 | 0 | `docs/test-results/phase3/phase3_concurrency.txt` |
| Browser, desktop and phone | 17 | 0 | 0 | `docs/test-results/phase3/phase3_browser.txt`, 19 screenshots in `docs/test-results/phase3/screenshots/` |
| Unit tests | 27 | 0 | 0 | `bunx vitest run` |

The specification's financial tests, each with exact figures in the database suite: every posted journal balances; a duplicate source posts once; sales give revenue by meter and stock at average cost; a customer payment reduces the debt without new sales; a bank deposit does not increase revenue; a transfer creates no revenue; costing (1,000 L at 2,500 plus 500 L at 2,800 gives 2,600; 290 L sold cost 754,000); closed periods reject posting and reversal; a reversal keeps the original. **Not covered: "supplier payments reduce payables" — there is no supplier payment function yet.**

Honest notes on the runs:
- The first Phase 3 trial failed 12 of 104 checks; all were test statements that read a result in the same statement as the action. No engine change was needed.
- A Phase 2 regression run at 22:47 UTC on 18 December failed 2 of 400 checks whose expected figures depended on the time of day (same run at 22:26 UTC: 400 passed). The two checks were corrected in the test (migration 0031); no business rule changed.
- The browser check was run in three parts after two locator corrections; see the result file.

## 5. Data before and after
| | Before | After |
| --- | --- | --- |
| Journals in the demonstration organization, unbalanced | 4,223 / 0 | 4,223 / 0 |
| Demonstration November 2026 revenue | TZS 2,438,382,710.00 | TZS 2,438,382,710.00 (also shown by the new profit and loss screen) |
| Journals in total | 4,226 | 4,235 — 9 added in the test organization "Hardening Concurrency Test 20261218-214634" by the browser and concurrency checks |
| Operational records of that test organization | 5 awaiting | 5 posted (fuel sales at its third attempt and cash custody at its second, after the reversal checks) |
| Stock value records | none | 8, all in that test organization; its valuation equals its ledger stock accounts (41,340,000.00) |
| Demonstration operational records | 6 awaiting | 6 awaiting, reported as before the posting start date |
| Tables, all with row-level security | 58 | 62 |
| Functions callable by anonymous; anonymous table privileges; functions without a pinned search path | `get_invitation` / 0 / 0 | `get_invitation` / 0 / 0 |
| Chart of accounts | 58 accounts per legal entity | 68 per legal entity (10 added to each of the 5 legal entities, including demonstration entities; no balances) |

Two temporary test users were added to the test organization (owner; station manager) and one joined the demonstration organization as a read-only viewer; they are removed by the platform when the work session ends.

## 6. Not built yet in Phase 3
Cash flow statement; accounts receivable and payable ledgers with aging; cash and bank (financial accounts, confirmation of deposits, bank statement import and reconciliation, petty cash, cash transfers); expenses (categories, limits, approvals, duplicate detection, posting); tax codes and tax management; financial closing checklist, year-end closing entries and period locking on screen; consolidation and transactions between legal entities; foreign currency and exchange rates; PDF, Excel and CSV exports; a write-off workflow that links a difference under review to its discrepancy case; landed costs, purchase price adjustments, supplier credits and returns in costing; replacement-cost margin; Pending Approvals, Approval Workflows, Payment Methods and Tax Settings screens; non-fuel sales. Each of these still opens the labelled planned page.

## 7. Not verified
- No accountant has reviewed the mapping, the posting rules or the tax handling.
- Not asserted by a check: a stock adjustment of type "correction"; tests not returned to the tank; several products in one sales record; a transfer received in full; posting by a person with a station-only grant; period close racing a posting; the 200-record limit of the posting list.
- Cross-entity transfers are still refused by operations, so no intercompany posting exists.
- The transfer posting is dated at dispatch and records no in-transit interval.
- Accessibility was checked only through the roles and labels the browser checks use. Lint was not run. Swahili is not built.
- Phone layout: the posting list scrolls sideways on a 390 px screen; it is usable, not optimised.

## 8. Decisions for the owner
1. **Tax on sales** for each real legal entity (with your accountant). Until chosen, sales cannot be posted.
2. **Shortages and overs** stay under review until a person journals them. Confirm, or ask for a write-off workflow tied to cases.
3. **Posting is manual**, one record at a time. Confirm, or ask for automatic posting on approval once the rules are reviewed.
4. **Who may do what:** an accountant posts; only a finance manager, director or owner confirms the mapping, changes settings, reverses and closes periods.
5. **Delivery value** is typed by the person posting, against "goods received not invoiced", until supplier invoices exist (Phase 4).
6. **Station cash expenses** go to one account "Station expenses awaiting classification" until the expenses module exists.
7. The test organization now holds test journals. Organizations cannot be deleted; a platform administrator can suspend it.
8. Order of the remaining Phase 3 work (section 6).
