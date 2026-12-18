# Accounting rules

Status: the ledger core is built (Phase 1). Posting templates, costing and statements arrive in Phase 3 and need review by a qualified accountant before go-live. GoFuel AI does not claim statutory compliance or audit certification.

## Ledger core (built)
- Accrual-based double entry. Each legal entity has its own chart of accounts, monthly periods and journal numbering. Stations and fuel products are dimensions on journal lines.
- `post_journal` is the only way to create a posted entry. In one transaction it requires: at least two lines; each line exactly one positive amount with at most two decimals; total debits = total credits and greater than zero; every account active, postable and owned by the entity; every station owned by the entity; an open period covering the date; a source reference not posted before.
- People post manual journals with `post_manual_journal` (needs `ledger.post` for the entity and a reason) and correct with `reverse_journal` (needs `ledger.reverse` and a reason). A reversal is a new entry with debits and credits swapped, linked both ways to the original. A reversal cannot be reversed and an entry can be reversed once.
- Posted entries and lines cannot be edited or deleted by anyone.
- Periods: `open`, `closed`, `locked`. Posting into a closed or locked period is refused. Closing and reopening need `ledger.configure`; a locked period cannot be reopened.
- Money is `NUMERIC(20,2)` in TZS by default; quantities are `NUMERIC(20,3)` litres. No floating point in authoritative calculations.

## Default chart of accounts (seeded per legal entity)
1xxx assets (cash at station, petty cash, bank, mobile money clearing, receivables, petrol/diesel/kerosene/lubricant/store inventory, fuel in transit, supplier advances, property, equipment, accumulated depreciation), 2xxx liabilities (supplier payables, goods received not invoiced, other creditors, taxes, payroll, customer prepayments, bank facilities, accruals), 3xxx equity, 4xxx revenue by product, 5xxx cost of sales by product, 6xxx expenses. Each account has a type and a subtype (`cash`, `bank`, `inventory`, `receivable`, `payable`, `financing`, ...) used by reports.

## Dashboard definitions (built, revised in the Phase 1 hardening sprint)
All figures are calculated in Postgres `NUMERIC` by `dashboard_overview`, `ledger_totals` and `ledger_lines` from posted journal lines, and sent to the browser as exact decimal text. The browser does no financial arithmetic.

Each account carries an explicit profit-and-loss section in `chart_of_accounts.pl_section`. This mapping is a policy for an accountant to review, not a guess made at report time.

| Section | Meaning |
| --- | --- |
| `revenue` | Sales revenue |
| `cost_of_sales` | Cost of fuel and goods sold |
| `operating_expense` | Running costs of stations and head office |
| `other_income` | Income outside normal operations (account 4900 added) |
| `other_expense` | Costs outside normal operations (account 6900 added) |
| `financing_expense` | Interest and facility costs |
| `income_tax` | Income tax expense (account 7010 added) |

- Gross profit = revenue − cost of sales.
- Operating profit = gross profit − operating expenses. Financing expenses and income tax are never operating costs.
- Profit before tax = operating profit + other income − other expenses − financing expenses.
- Net profit after tax = profit before tax − income tax expense, shown only when income tax has been recorded in the period. No tax rate is assumed; otherwise the period is labelled "Pre-tax — no income tax recorded".
- Station figures stop at operating profit. Lines without a station (head office, financing, tax) are excluded from a single-station view, which is labelled as such, and never spread across stations.
- Margins and percentage changes are rounded in the database; a zero denominator gives no figure rather than zero.
- Reversals are ordinary posted lines and reduce the section they reverse.
- Currencies: a total is produced for one currency only. A scope that mixes currencies is refused with "Totals cannot be combined across currencies"; select one legal entity. No translation is performed.
- Comparison: a full calendar month is compared with the previous calendar month; a month to date with the same days of the previous month, clamped to its last day; any other range with the immediately preceding range of equal length. The exact dates and basis are shown.
- Litres sold = quantity on fuel revenue lines. Balances are cumulative to the period end.
- A period shows "Finalized" only when every accounting period it touches, within the person's scope, is closed; otherwise "Provisional".
- Journal count, last posting time and period status use the same scope as the figures.

## Posting templates (Phase 3, from the specification)
Cash sale: Dr station cash, Cr fuel revenue (tax separately per tax policy); Dr cost of sales, Cr inventory. Credit sale: Dr receivable instead of cash. Fuel purchase on credit: Dr inventory or goods-received clearing, Cr supplier payable or clearing. Customer payment: Dr cash/bank, Cr receivable. Supplier payment: Dr payable, Cr bank/cash. Bank deposit: Dr bank or deposits in transit, Cr station cash. Expense: Dr expense or asset, Cr cash/bank/payable. Approved shortage: Dr stock loss, Cr inventory. Depreciation: Dr depreciation, Cr accumulated depreciation. Internal consumption: Dr expense, Cr inventory. Branch transfer: move inventory between station dimensions, no revenue; intercompany rules between legal entities.

## Costing (Phase 3)
Moving weighted average by product and station: new cost = (existing value + acquisition value) ÷ total quantity. Quantity and value tracked together, negative stock prevented, accounting margin and replacement-cost margin reported separately.

## Demonstration ledger
The demo organization is seeded only through `post_journal`. It uses a fixed unit cost per product so that cost of sales and inventory agree exactly; this is a simplification for the demo, not the Phase 3 costing method.

## Phase 2 — boundary between operations and the ledger
- Phase 2 posts nothing to the ledger. `post_journal` remains the only way to create journals, and no Phase 2 function calls it. Operational sales are labelled "expected operational sales", never revenue.
- When operational records are approved they create rows in `pending_posting_events` with status "awaiting accounting": `fuel_sales`, `cash_custody` and `non_sale_dispensing` on shift approval; `fuel_delivery` on delivery approval; `stock_adjustment` and `stock_opening_balance` on adjustment approval; `stock_transfer` on dispatch and receipt.
- Each event has a stable reference unique per legal entity, for example `shift:<shift id>:v<report version>:r<run version>:fuel_sales` (events queued before the hardening of 18 December 2026 keep the earlier form `shift:<shift id>:v<report version>:fuel_sales`). A reopened report marks its events "superseded" and the new version creates new ones, so Phase 3 can consume each event exactly once by passing the reference to `post_journal` as its source reference, which already refuses duplicates.
- Event payloads hold litres, prices, payment types and the reconciliation run they came from. They hold no cost, tax or account codes: cost of sales needs the Phase 3 costing method, and tax treatment needs the accountant's review. No weighted average or tax rate is guessed.
- Stock is kept in litres only. Stock value is not shown until Phase 3.
- Transfers are limited to one legal entity; transfers between legal entities are refused until their financial treatment is agreed.
- The demonstration ledger (June to mid-December 2026) was generated in Phase 1 and is independent of the Phase 2 operational scenario at Mikocheni (14 to 16 December 2026). Phase 3 must not post the demonstration operational events for dates the legacy demonstration ledger already covers; the backfill rule is: consume only events of real organizations, and for the demonstration organization only events dated after the last legacy demonstration journal.

## Phase 2 hardening — consistency of approval, reconciliation and events (finding 6)
- **One transaction.** Approving a shift report locks the station, recalculates the report, refuses if the result differs from the stored current run ("reconcile it again"), and queues the events with the id, report version and run version of that run. Approval, run and events therefore always describe the same figures.
- **No recalculation in place.** An approved report cannot be reconciled again. It must be reopened by a second person with a reason; that reverses its stock movements with signed movements, marks its events `superseded` (never deleted or overwritten), starts a new report version, and withdraws the approval of later approved reports of the station, superseding their events too and flagging them for reconciliation. Fresh approval queues new, uniquely keyed events.
- **Locked days stay locked.** A report in an approved daily report cannot be reopened; an earlier report cannot be reopened when a later report of the station is locked.
- **Stale approval is refused.** A report cannot be approved while an earlier report of the station is being corrected, or before it has been reconciled again after such a correction. A day cannot be approved while any of its events does not match its shift's current run.
- **Status changes.** `awaiting_accounting` → `superseded` only (trigger); payloads cannot change. A posted event does not exist yet; when Phase 3 posts events, a posted event must never be superseded or rewritten: it needs an accounting reversal and correction. No ledger posting was added in this round.
- **Declarations.** Event payloads carry the count of declared, approved and rejected discounts, expenses and refunds. Operational figures remain "expected operational sales"; nothing is recognised from reported data.
- **Invariants checked after the round:** 0 duplicate references; 0 active events pointing to a run that is not current, of another report version, or of a report that is not approved or locked; 0 duplicate stock movements; every tank's book stock equals the sum of its movements; 4,223 demonstration journals, all balanced; November 2026 demonstration revenue TZS 2,438,382,710.00.
- **Event counts.** Outside the hardening test organization: 11 awaiting accounting and 3 superseded, the same 14 as before the round. The hardening test organization added 5 awaiting events (fuel sales and cash custody of one approved shift, three opening stock balances) and 3 test journals posted by the ledger concurrency check; the ledger therefore holds 4,226 journals in total, 4,223 of them in the demonstration organization as before.

## Phase 3, stage 1 — posting operational records (19 December 2026)
Not reviewed by an accountant. The full table of debits and credits is in `docs/PHASE3_STAGE1.md`, section 2.
- **One writer.** `post_operational_event` builds the lines and calls `post_journal` with source type `operational_event` and source id `<event id>:<attempt>`. A retry of a posted record returns the same journal. Nothing is posted automatically.
- **Preconditions.** The legal entity's account mapping is confirmed, a posting start date is set, the record is dated on or after it, tax treatment is chosen before any sales posting, the report has no undecided declarations, and every earlier unposted record of the station is posted first.
- **Recognition.** Revenue is sales by meter at the prices in effect, per product. Cost of sales is the moving weighted-average cost of the litres sold. Payments are debited as declared; the difference from sales by meter and the cash count difference go to "Station differences under review", never to an expense.
- **Stock value.** `inventory_cost_balances` holds quantity and value per station and product; `inventory_cost_movements` is its append-only history. Both change only inside a posting or a reversal (`cost_apply`). Issues above the valued quantity are refused.
- **Reversal.** `reverse_operational_posting` posts the reversal journal (original date if its period is open, otherwise today), reverses each stock value movement at its original value, and marks the record `reversed`. Later postings of the station must be reversed first. `reverse_journal` refuses journals that came from operational records.
- **Posted figures and operations.** A record that is `posted` cannot be superseded, and a report with a posted record cannot leave the approved state. After reversal the report can be reopened; its reversed records are then superseded and the new version queues new ones.
- **Periods.** A period cannot be closed while postable operational records dated in it are unposted. Posting and reversing into a closed period are refused by `post_journal`.
- **Statements.** `trial_balance`, `profit_and_loss`, `balance_sheet`, `account_statement`, `journal_list`, `journal_detail` and `inventory_valuation` read posted journal lines through `finance_scope`. The balance sheet shows the result of all periods as one line under equity because year-end closing entries do not exist yet. A station view never claims to balance.
- **Demonstration ledger.** Demonstration entities post operational records only from 17 December 2026; their existing 4,223 journals and all dashboard figures are unchanged.

## Phase 3, stage 2 — documents, approvals, closing (19 December 2026)
Full posting table: `docs/PHASE3_STAGE2.md` section 2. Rules in force:
- A movement of money, an expense, a supplier payment and a write-off are posted only after a person other than the one who recorded them approves; from the amount in `approval_rules`, a second, different person must approve too.
- Each document posts once (`post_journal` source `cash_transfer`, `expense`, `party_document`, `difference_writeoff`, id of the record) and is reversed only from the document (`reverse_cash_transfer`, `reverse_expense`, `reverse_party_document`, `reverse_difference_writeoff`); `reverse_journal` refuses these journals.
- Sales money is never posted by a movement: only money the ledger already holds can be moved, and a petty cash box cannot pay out more than it holds.
- A station cash expense is classified against "station expenses awaiting classification"; it never credits cash a second time.
- A bank statement line posts nothing; it is matched to ledger lines of the same bank account whose total equals it.
- Amounts are entered tax included; tax is `amount × rate ÷ (100 + rate)`. Stock, cash, bank and control accounts cannot be chosen on an invoice.
- Aging is worked out from open invoices by days past the due date and shown next to the control account; the difference is "not tied to a named customer or supplier".
- The year-end entry (`year_end_close`) moves the balances of income, cost and expense accounts to retained earnings on 31 December. `finance_perf_lines` leaves it out for profit and loss and the dashboard.
- A period closes only when `closing_checklist` has no blocking item; `lock_period` is final.
