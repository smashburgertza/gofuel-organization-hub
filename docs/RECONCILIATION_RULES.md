# Reconciliation rules (GoFuel Verify)

Status: pump, tank, sales and cash reconciliation are built in Phase 2 (formula version `gofuel-verify-1`). Fiscal, bank and mobile money feeds are Phase 8; until then those sources are entered by people or shown as unavailable.

## Sources and verification classes
Each comparison carries one class: manager reported, evidence attached, independently verified, hardware sourced, awaiting verification, inconsistent, unavailable. Nothing in Phase 2 is hardware sourced or independently verified, and the screens say so.

| Source | Expected | Actual | Class in Phase 2 |
| --- | --- | --- | --- |
| Meter sales | Saleable litres at the price in effect | The same figure; it is the basis for the others | Manager reported |
| Sales by payment type | Expected sales less approved discounts | Cash + mobile money + card + bank transfer + credit + other approved sales | Manager reported |
| Cash on hand | Expected closing cash | Counted closing cash | Manager reported |
| Fiscal total | Expected sales less approved discounts | Fiscal total entered with its reference | Manager reported, or unavailable when none was entered |
| Bank and mobile money | Electronic sales + cash deposits declared | — | Awaiting verification |
| Fuel stock, per tank | Expected book stock | Physical closing stock | Manager reported |

## Formulas
- **Gross dispensed** per nozzle = sum over consecutive readings (opening, checkpoints, closing) of `to − from`. A fall in the reading is accepted only when an approved meter event lies between the two readings: a rollover adds the configured modulus; a reset or replacement splits the stretch into `previous − from` and `to − new`. Otherwise submission is refused.
- **Price segments.** Each stretch is valued at the price in effect at its start. A price that takes effect during the shift requires a checkpoint reading at that moment on every nozzle of the product; without it submission is refused. A shift is never valued at the latest price.
- **Saleable litres** = gross dispensed − non-sale litres (test returned to tank, test not returned, internal use, other authorized) in the same stretch. Non-sale litres greater than gross litres are refused.
- **Expected sales** = Σ round(saleable litres × price, 2) per stretch.
- **Sales allocation gap** = declared sales by payment type − (expected sales − approved discounts).
- **Expected closing cash** = opening float + cash sales + debt collected in cash + cash prepayments + cash transfers in − cash expenses − cash deposits − cash transfers out − cash refunds. Card, mobile money, bank transfer and credit sales are not cash; collections and deposits are not sales.
- **Cash variance** = counted closing cash − expected closing cash.
- **Fiscal gap** = fiscal total − (expected sales − approved discounts), only when a fiscal total was entered. It is never added to sales.
- **Expected book stock** per tank = opening book stock + approved deliveries + transfers in + returns to tank − gross dispensed − transfers out ± approved adjustments, taken from the stock movement record for the period of the shift. A returned test is inside gross dispensing and is added back once as its own movement; internal use and unreturned tests are not added back.
- **Stock variance** = physical closing stock − expected book stock (negative is a shortage). Book stock is never overwritten by a physical reading.
- **Measured delivery** = reading after − reading before + dispensed during + other litres out − other litres in − returns during ± explained adjustment. **Delivery variance** = measured − declared. A delivery without both readings' times and the offloading times is marked not verified and needs a reason to approve.
- **Dip conversion.** Straight-line interpolation between the two neighbouring points of the tank's approved chart, heights in mm and volumes in litres; a height outside the chart is refused. No temperature or water correction is applied.
- **Variance analysis.** Gap now = variance at the latest reconciled closing on or before the date. Change over 1, 7 or 30 days = gap now − gap that many days earlier (the whole gap when there is no earlier reading). Percentage = change ÷ gross litres dispensed from the tank in the same period.

## Tolerances and status
Per station: fuel tolerance = the greater of an absolute number of litres and a percentage of the gross litres dispensed from that tank in the shift; cash, sales gap and delivery tolerances are absolute amounts; a critical multiple (default 5). Until a station is configured every tolerance is zero.

- |variance| ≤ tolerance: reconciled. A variance exactly on the tolerance is reconciled.
- |variance| > tolerance: unresolved discrepancy. |variance| > tolerance × critical multiple: critical exception.
- A source with no data is unavailable; a source that cannot be checked is awaiting verification. Neither is ever reported as reconciled.
- Overall status = the worst of its sources: critical exception, unresolved discrepancy, pending verification, reconciled.

## Rounding
Litres to 3 decimals, money to 2 decimals, each line rounded half away from zero before it is added; percentages to 4 decimals. All arithmetic is PostgreSQL `NUMERIC`; the browser receives decimal text and only formats it.

## Runs, cases and corrections
- Submitting a report stores a reconciliation run: report version, run version, formula version, time, who, and the full result with every reading, record and price used. Runs are never changed; a new run replaces the current one.
- Each unresolved or critical result opens one case keyed by station, type and source, so a retry or a re-run updates the same case instead of adding another. Cases have a severity, a response time, an optional reviewer, comments, evidence, closure with a resolution and reason, and can be reopened. A person cannot close a case raised by their own report.
- A variance is never classified as theft or a leak. A reported suspected leak opens a critical safety case and tells the station to follow its emergency procedure and arrange a qualified inspection.
- Report states: open, closing, submitted, under review, correction requested, approved, locked. A reviewer cannot approve a report they submitted. A correction request or an approved reopening reverses the report's stock movements with their original times, withdraws its events awaiting accounting, starts a new report version and flags later submitted shifts of the same nozzles and tanks for re-reconciliation.
- The daily station report counts each handed-in shift once through its current run, lists shift patterns with no report and reports not yet submitted, and can be approved only when every shift is approved and none is missing, by someone who submitted none of them. Approval locks the shifts.
