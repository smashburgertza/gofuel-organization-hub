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

## Dashboard definitions (built)
All figures are sums of posted journal lines for the organization, the stations the person may see, and the period.
- Revenue = credits − debits on revenue accounts.
- Gross profit = revenue − cost of sales.
- Operating profit = gross profit − expenses other than financing expenses.
- Net profit = operating profit − financing expenses. No income tax is computed.
- Litres sold = quantity on fuel revenue lines.
- Balances (cash, bank, inventory, receivables, payables, assets, liabilities) are cumulative to the period end.
- Change percentages compare with the immediately preceding period of the same length.
- A period shows "Finalized" only when every accounting period it touches is closed; otherwise "Provisional".

## Posting templates (Phase 3, from the specification)
Cash sale: Dr station cash, Cr fuel revenue (tax separately per tax policy); Dr cost of sales, Cr inventory. Credit sale: Dr receivable instead of cash. Fuel purchase on credit: Dr inventory or goods-received clearing, Cr supplier payable or clearing. Customer payment: Dr cash/bank, Cr receivable. Supplier payment: Dr payable, Cr bank/cash. Bank deposit: Dr bank or deposits in transit, Cr station cash. Expense: Dr expense or asset, Cr cash/bank/payable. Approved shortage: Dr stock loss, Cr inventory. Depreciation: Dr depreciation, Cr accumulated depreciation. Internal consumption: Dr expense, Cr inventory. Branch transfer: move inventory between station dimensions, no revenue; intercompany rules between legal entities.

## Costing (Phase 3)
Moving weighted average by product and station: new cost = (existing value + acquisition value) ÷ total quantity. Quantity and value tracked together, negative stock prevented, accounting margin and replacement-cost margin reported separately.

## Demonstration ledger
The demo organization is seeded only through `post_journal`. It uses a fixed unit cost per product so that cost of sales and inventory agree exactly; this is a simplification for the demo, not the Phase 3 costing method.
