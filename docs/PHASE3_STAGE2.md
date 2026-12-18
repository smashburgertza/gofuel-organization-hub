# Phase 3, stage 2 — cash and bank, expenses, customers and suppliers, tax, cash flow, closing

Date: 19 December 2026 (Africa/Dar_es_Salaam). Built and tested for internal development. **Nothing was published. GoFuel AI is not production ready, and none of the accounting below has been reviewed by a qualified accountant.**

## 0. Decisions recorded
- 19 December 2026: the owner chose **autopilot with pauses for business decisions**: work moves through a phase and on to the next without a go-ahead message; it stops only for a real business decision. Phase reports are still written.
- 19 December 2026: the owner asked for all remaining Phase 3 work.

Every item of the specification's Phase 3 list (chart of accounts, journal architecture, automated posting rules, inventory costing, general ledger, expenses, accounts receivable, accounts payable, cash and banking, financial statements, financial period controls) now has a built and tested part. Section 6 lists the details inside those items that are still not built, and section 7 what is not verified.

## 1. What this stage delivers
| Area | Built |
| --- | --- |
| Approvals | The person who records a movement of money, an expense, a supplier payment or a write-off can never approve it. Per legal entity, an amount from which a second, different approver is needed. Every approval and rejection is kept |
| Bank accounts and petty cash | Each gets its own ledger account (1101–1149 bank, 1021–1029 petty cash). A petty cash box cannot pay out more than it holds |
| Movements of money | Station cash, deposits on the way and electronic receipts into a bank account or petty cash, between accounts, with charges. Money the ledger does not hold cannot be moved |
| Bank statements | CSV import (date, description, reference, amount); a repeated import adds nothing; statement lines are matched to ledger lines whose total equals them exactly; reconciliation figures |
| Expenses | Categories on expense accounts, recurring expenses (a person creates the month's draft), draft → sent → approved → posted, tax inside the amount, similar-expense warning that must be explained, payment from bank or petty cash, classification of station cash expenses, or on credit to a supplier |
| Customers and suppliers | Names and payment terms; invoices and credit notes; customer payments posted at once; supplier payments posted only after another person approves; payments set against invoices; aging (not due, 1–30, 31–60, 61–90, over 90 days) compared with the ledger |
| Tax | Tax codes with rates the business enters; tax report from the ledger for a period, by code |
| Statements | Cash flow statement (direct method), combined statements of several legal entities |
| Closing | Checklist per period; a period closes only when its expenses, movements, supplier payments and write-offs are decided; final lock; year-end entry to retained earnings; write-off of shortages and overs under review, optionally linked to a discrepancy case |
| Other | One Pending Approvals list; CSV download and print on the new reports |

Screens made live (14 addresses, 24 menu entries): Cash Overview (also Station Cash), Bank Accounts (also Petty Cash), Cash Transfers (also Bank Deposits), Bank Reconciliation (also Bank Transactions), Expense Dashboard (also Expense Reports), Expense Requests (also Record Expense, Expense Approvals), Expense Categories (also Recurring Expenses), Accounts Receivable, Accounts Payable, Cash Flow Statement, Tax Management (also Tax Settings), Financial Closing, Consolidation, Pending Approvals (also Approval Workflows).

## 2. Posting rules added (for accountant review)
| Record | Debit | Credit |
| --- | --- | --- |
| Movement of money | Destination (bank, petty cash, station cash, cash on the way), less charges; bank charges | Source (station cash, cash on the way, a clearing account, a bank account or petty cash) |
| Expense paid from bank or petty cash | Category's expense account, without tax; tax on purchases | The account's ledger account |
| Station cash expense classified | Category's expense account | Station expenses awaiting classification (the station report already took the cash) |
| Expense on credit | Category's expense account; tax on purchases | Supplier debts, and one supplier invoice is created |
| Customer invoice | Customer debts | Chosen income account; tax on sales |
| Customer payment | Bank or petty cash | Customer debts (no sales) |
| Supplier invoice | Chosen account (for delivered fuel: goods received not invoiced); tax on purchases | Supplier debts |
| Supplier payment (after approval) | Supplier debts | Bank or petty cash |
| Credit notes | The reverse of the invoice of the same side | |
| Shortage written off (after approval) | Approved cash losses or approved stock losses | Differences under review |
| Over written back (after approval) | Differences under review | Other income |
| Year-end entry | Every income account with a balance | Every cost and expense account with a balance; the difference to retained earnings |

- Amounts are entered tax included; tax is `amount × rate ÷ (100 + rate)` rounded to two decimals. No rate is supplied by GoFuel.
- Stock accounts, cash and bank accounts and the two control accounts cannot be chosen on an invoice: stock value changes only by posting deliveries, money only by payments.
- Journals of these documents cannot be reversed as plain journals; each document has its own reversal so that document and ledger stay together. A reversal is a new journal dated the day it is made.
- Profit and loss and the dashboard leave the year-end entry out, so a closed year still shows its result; trial balance and balance sheet include it.
- Cash flow: every journal that moved a cash or bank account is taken, and its other lines are grouped (sales and customers, stock and suppliers, operating expenses, taxes, staff, other; property and equipment; owners, borrowing). Clearing accounts of electronic sales are not money.

## 3. Migrations
| Migration | Source | Content |
| --- | --- | --- |
| 0033 | `db/phase3/05_subledgers_foundation.sql` | Account 1190, six posting roles, approvals, tax codes, bank and petty cash accounts, customers and suppliers, documents, allocations, aging |
| 0034 | `db/phase3/06_cash_bank_expenses.sql` | Movements of money, bank statements and matching, expenses, write-offs |
| 0035 | `db/phase3/07_reports_and_closing.sql` | Lists, pending approvals, cash flow, tax report, checklist, locking, year-end entry, combined statements |
| 0036 | `db/phase3/08_indexes.sql` | Indexes on the new foreign keys |
| 0037, 0040 | `db/tests/phase3b_harness.sql` | Stage 2 test suite and its extension |
| 0038 | `db/tests/phase3_harness.sql` | Three expected counts updated |
| 0039 | `db/phase3/09_fixes.sql` | Customer and supplier statement corrected; duplicate index removed |

New tables (15): `approval_rules`, `finance_approvals`, `tax_codes`, `financial_accounts`, `parties`, `party_documents`, `party_allocations`, `cash_transfers`, `bank_statement_imports`, `bank_statement_lines`, `bank_line_matches`, `expense_categories`, `expense_templates`, `expenses`, `difference_writeoffs`. Replaced functions: `posting_roles`, `legal_entity_after_insert`, `reverse_journal`, `set_period_status`, `profit_and_loss` and `dashboard_overview` (both now read `finance_perf_lines`). No table or column was dropped; no existing journal was rewritten.

## 4. Tests
| Suite | Passed | Failed | Skipped | Evidence |
| --- | --- | --- | --- | --- |
| Stage 2 database suite (`select app_tests.phase3_finance();`) | 156 | 0 | 0 | `docs/test-results/phase3b/phase3b_db.json` |
| Stage 1 database suite, regression | 109 | 0 | 0 | `docs/test-results/phase3b/phase3_stage1_regression.json` |
| Phase 2 regression | 400 | 0 | 0 | `docs/test-results/phase3b/phase2_regression.json` |
| Phase 1 regression | 225 | 0 | 0 | `docs/test-results/phase3b/phase1_regression.json` |
| Browser, two people, desktop and phone | 17 | 0 | 0 | `docs/test-results/phase3b/phase3b_browser.txt`, 17 screenshots |
| Unit tests | 30 | 0 | 0 | `bunx vitest run` |

The financial test that stage 1 could not cover is now covered with exact figures: **a supplier payment reduces payables** (supplier debts 1,059,000 → 659,000 after an approved payment of 400,000; nothing changes before approval). Also asserted: a customer payment reduces the debt without new sales; a bank deposit does not touch revenue; aging equals the control account; the cash flow statement equals the money accounts of the ledger; a year-end entry leaves the closed year's profit and loss intact.

Honest notes on the runs:
- The first browser run stopped at the supplier statement: `party_statement` failed on every call, and no database check had called it. It was corrected (migration 0039) and nine checks were added so that every list and statement function is called by the suite. The browser run continued from that step; no check was loosened.
- The stage 1 suite failed 3 of 109 after the new migrations because it counted 27 mapped accounts and 62 tables. The counts were updated (33 and 77); no business rule changed.
- Phase 2 and Phase 1 regressions were run after migrations 0033–0037 and not again after 0038–0040 (two test suites, one statement function, one index).
- Stage 2 suite dates are relative to today; in January and February part of its fixture falls in the previous year and the year-end checks would need adjusting.

## 5. Data before and after
| | Before | After |
| --- | --- | --- |
| Journals in the demonstration organization, unbalanced | 4,223 / 0 | 4,223 / 0 |
| Demonstration November 2026 revenue | TZS 2,438,382,710.00 | TZS 2,438,382,710.00 |
| Journals in total | 4,235 | 4,239 — 4 added in the test organization "Hardening Concurrency Test 20261218-214634" by the browser check (deposit, expense, supplier invoice, supplier payment) |
| Tables, all with row-level security | 62 | 77 |
| Functions callable by anonymous; anonymous table privileges; functions without a pinned search path | `get_invitation` / 0 / 0 | `get_invitation` / 0 / 0 |
| Chart of accounts | 68 per legal entity | 69 per legal entity (1190 Tax on purchases recoverable), plus one ledger account per bank account or petty cash box |
| Account mapping | 27 per legal entity | 33 per legal entity. **Adding the six accounts withdrew every earlier confirmation**: each legal entity must confirm its mapping again before anything posts. The test organization was confirmed again by the browser check; 4 of 5 legal entities are unconfirmed |
| Documents in the demonstration organization | 0 | 0 |

The test organization now also holds a bank account, a petty cash box, an expense category, a supplier, a tax code, an approval rule and two statement lines created by the browser check. Two temporary test users were added to it (owner; finance manager) and are removed by the platform when the work session ends.

## 6. Not built
- Automatic posting of operational records on approval (posting stays manual, one record at a time).
- Foreign currency, exchange rates and revaluation; statements in a second currency.
- Consolidation in the accounting sense: balances and sales between legal entities are not removed, and transfers between legal entities are still refused by operations.
- Landed costs, purchase price adjustments, supplier credits against stock, returns; replacement-cost margin. A supplier invoice does not change the value of stock already received.
- Non-Fuel Sales, Sales Adjustments and Payment Methods screens (still planned pages).
- Tying credit sales declared in station reports to a named customer: they sit in the customer debts account and are shown as "not tied to a named customer".
- Bank connection, automatic statement feeds, matching rules or suggestions; creating a posting straight from a statement line.
- Excel and PDF files: reports download as CSV and print through the browser.
- Approval chains by role or station, delegation, reminders; a scheduler for recurring expenses; expense attachments (receipts) and expense budgets.
- Withholding tax, fuel levies as separate taxes, tax returns; a fiscal year other than the calendar year; reversal of a year-end entry; accruals, prepayments and depreciation runs.
- Customer credit limits, vehicles, drivers, statements sent to customers, purchase orders (Phase 4).

## 7. Not verified
- No accountant has reviewed the mapping, the posting rules, the cash flow grouping or the tax handling.
- No test with independent simultaneous sessions was run for stage 2 (two people approving at once, two imports at once). Rows are locked and journals are unique per document, but this is not proven by a test.
- Not asserted by a check: credit notes (either side) and their allocation; a customer invoice with a station; an over written back; a write-off linked to a case and its reversal; expense with two approvals; posting by a person who can post but not approve (the "approved, not posted" state) through the screens; the 2,000-line import limit; aging as at an earlier date.
- Only an owner and a finance manager were exercised on screen. Refusals for accountant, station manager, viewer and another organization are asserted in the database suite only.
- The Record Expense, Recurring Expenses, write-off and year-end actions were not exercised on screen (database suite only).
- Accessibility was checked only through the roles and labels the browser checks use. Lint was not run. Swahili is not built.
- Phone layout: tables scroll sideways on a 390 px screen; usable, not optimised.

## 8. Decisions for the owner
These were built with a cautious default so that work could continue; each can be changed.
1. **Tax** — which tax codes and rates apply, and how fuel sales are taxed, for each real legal entity (with your accountant). Nothing is assumed.
2. **Approval amounts** — from which amount a second approver is needed for expenses, movements of money, supplier payments and write-offs. Default: one approval for every amount.
3. **Who approves** — today: finance manager, director, owner (and regional manager for expenses and cash). Accountants record and post but never approve.
4. **Confirm the account mapping again** for each real legal entity (six new accounts).
5. **Write-offs** — shortages go to "approved cash losses" or "approved stock losses", overs to "other income". Confirm, or name other accounts, including recovery from staff.
6. **Customer payments post without approval; supplier payments need approval.** Confirm.
7. **Posting of operational records stays manual** until an accountant has reviewed the rules. Say when it should become automatic.
8. Carried over from stage 1: delivery value typed at posting until supplier invoices are tied to deliveries (Phase 4); the test organization holds test journals and cannot be deleted.
