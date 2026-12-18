# Reconciliation rules (GoFuel Verify)

Status: pump, tank, sales and cash reconciliation are built in Phase 2. Formula version `gofuel-verify-2` applies from the Phase 2 hardening of 18 December 2026; runs stored earlier keep `gofuel-verify-1` and are not recalculated. Fiscal, bank and mobile money feeds are Phase 8; until then those sources are entered by people or shown as unavailable.

## Sources and verification classes
Each comparison carries one class: manager reported, evidence attached, independently verified, hardware sourced, awaiting verification, inconsistent, unavailable. Nothing in Phase 2 is hardware sourced or independently verified, and the screens say so.

| Source | Expected | Actual | Class in Phase 2 |
| --- | --- | --- | --- |
| Meter sales | Saleable litres at the price in effect | The same figure; it is the basis for the others | Manager reported |
| Sales by payment type | Expected sales less approved discounts | Cash + mobile money + card + bank transfer + credit + other approved sales | Manager reported |
| Cash on hand | Expected closing cash | Counted closing cash | Manager reported |
| Fiscal total | Expected sales less approved discounts | Fiscal total entered with its reference | Manager reported, or unavailable when none was entered |
| Bank and mobile money | Electronic sales + cash deposits + debt collections and prepayments paid electronically, each counted once | — | Awaiting verification |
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
- **Variance analysis.** Replaced in the hardening round by the stock gap rules below. The earlier rule treated a missing earlier reading as a gap of zero; a missing baseline is now unknown.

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

## Stock gap: a balance, not a flow (hardening, finding 2)
Litres dispensed and sales are flows: they can be added over shifts and days. A stock gap is a balance: physical stock minus book stock of one tank at one moment. It is carried from reading to reading and is never added across readings or shifts.

- **Observation.** One comparison of physical and book stock of a tank at the same cutoff. Sources: the closing reading of a handed-in shift (figures of its current run), and opening and spot readings compared with the book at the same instant.
- **Usable observation.** `valid`; `estimated_allocation` (a nozzle supplied by several tanks: the litres per tank are an estimate from the configured shares, not a measurement); `cutoff_misaligned` (tank and closing meters read more than 30 minutes apart). The last two are counted as approximate.
- **Not comparable, left out of every figure and listed with its reason:** another shift was drawing from the tank and its litres are not in the book at that cutoff (`overlapping_shift`, `shift_in_progress`); a delivery into the tank is waiting for a decision; the report must be reconciled again; the tank has no book stock yet.
- **Per tank, for a range of business dates:**
  - gap at start (baseline) = gap at the last usable observation before the first date. None: **not known**, never zero;
  - outstanding gap = gap at the last usable observation on or before the last date, with its time and whether it was read on the last day (`current`), earlier (`stale`) or never (`unknown`);
  - net change = outstanding gap − gap at start; not known without a baseline (the change since the first reading inside the range is shown separately and labelled);
  - movement towards shortage and movement towards surplus = the negative and the positive steps between consecutive usable observations, added separately;
  - denominator = litres dispensed from the tank in the range (dispensing movements net of their reversals); percentage = net change ÷ that;
  - days in the range without a usable observation; number of observations usable, approximate, not comparable and with evidence.
- **Totals.** Tanks are worked out one by one first. Station, product and network totals add shortages (negative gaps) and surpluses (positive gaps) separately, and worsening and improving net changes separately, so one cannot hide the other.
- **Examples (asserted in the harness).** −50 L at three consecutive readings: outstanding −50 L, not −150 L. Baseline −50 L and ending −50 L: net change 0. Worsening to −70 L: net change −20 L. Back to 0: net change +50 L against the baseline, movement towards shortage −20 L and towards surplus +70 L reported separately.
- **In a shift report.** Each tank shows the gap at closing, the gap at opening and the change in the shift. Shift totals show tanks short and tanks over separately; they are balances at closing, not litres lost in the shift.
- **Wording.** A gap is a difference to explain (readings, calibration, deliveries, timing, temperature). No figure is called a loss, theft or a verified shortage. Readings are entered by station staff; nothing is independently verified.
- **Where used.** `tank_gap_analysis` (Variance Analysis screen), `ops_dashboard` (`stock_gap`), the daily report (`totals.stock_gap` for that day), Station Performance. No screen sums shift gaps any more.

## Tank supply and time consistency (hardening, finding 3)
- The tank supply of each nozzle (tanks and shares) is copied into `shift_nozzle_tanks` when the shift opens. The shift is always calculated from that copy; it cannot be edited.
- `set_nozzle_tanks` is refused while the nozzle is in a shift that is open, closing or being corrected; it cannot be dated in the future, nor at or before a time already covered by a handed-in report of that nozzle. Opening, supply changes, submission, review and day approval take the same station lock, so the two cannot interleave.
- A supply change during a shift is not supported: close and submit the shift, change the supply, open the next shift. A measured boundary with a separately approved segmented workflow is not built.
- Shares must total 100; a tank holds the nozzle's product at the nozzle's station; rounding is to 3 decimals with the last tank taking the remainder, so the tanks of a nozzle add up exactly to its gross litres.
- Readings and non-sale entries must be timed inside the shift; a closing reading used as the opening of a later shift cannot change; a price cannot take effect inside a handed-in report.
- Book stock below zero at closing opens a `negative_book_stock` case; a reading above safe capacity stays a critical safety exception. Neither is described as theft.

## Cases: original figure, current figure, independent closure (hardening, finding 4)
- One case per shift, type and tank (`source_key`). For fuel, one **open** case per tank: a later shift updates that case (event `carried`) instead of opening another for the same litres.
- A case keeps `original_amount`, `original_litres`, `original_severity` for ever (trigger). `amount`, `litres`, `severity`, `current_state`, `current_run_id`, `current_verification` follow the latest run.
- `current_state`: `outstanding`; `within_tolerance`; `source_unavailable` (the comparison could not be made: nothing is resolved, the last figure is kept); `stale` (the report is being corrected or must be reconciled again).
- When a recalculation shows zero or within tolerance, an open case becomes `awaiting_closure`. It is not closed and nothing is described as recovered. Only a person who did not raise it, with the review right for that kind of case, can close it; resolution `corrected_at_source` is accepted only while the state is `within_tolerance`.
- When a difference beyond tolerance returns, a closed case is reopened automatically (`reopened_count`, `last_reopened_at`, a new response time) with the earlier closure kept in the history; a case awaiting closure goes back to open or assigned.
- Every run writes one history line (`recalculated`, `awaiting_closure`, `carried`, `stale`, `reopened`); the same run twice writes nothing. Comments, evidence, assignments and closures are never removed.
- Correction of existing records (migration 0020): every case received its original figures from the figures it was opened with; every shift case was compared once with its shift's current run. The cash case of the earlier test organization (−TZS 10,000, current run 0.00) became `awaiting_closure` with amount 0.00 and original −10,000.00. Nothing was deleted or closed.

## Closed days (hardening, finding 5)
- A shift's business date is derived from its opening time, the station's business-day start and the organization's time zone. It cannot be chosen.
- After a daily report is approved: no shift can be opened on that date; no stock movement, tank reading, meter event or price can be dated in it; its shifts cannot be reopened or reconciled again; the report row cannot be changed or regenerated. A second approval request changes nothing.
- Approval needs: every shift pattern reported, every shift approved, no report needing reconciliation, every accounting event matching its shift's current run, no delivery, adjustment or meter event of that day waiting for a decision, earlier days approved first, and an approver who submitted none of the shifts.
- The approved report keeps its version, totals and the list of source runs (`source_runs`).
- Late entries: a controlled late-correction workflow (reason, new version, reapproval) is **not built**. Late changes are refused with a message that says so.

## Evidence and verification (hardening, finding 7)
- An evidence file is linked to one record: shift report in general, cash count, fiscal report, one meter reading, one tank reading, one money entry, delivery, transfer, adjustment, meter event, calibration chart, incident, case, daily report.
- A source is `evidence_attached` only when a file is linked to the record behind that source: meter sales — every closing meter reading; fuel stock — that tank's closing reading; cash — the cash count; fiscal — the fiscal report; payment types — every non-cash sale entry. A file attached to the shift in general raises nothing.
- `independently_verified` and `hardware_sourced` cannot be set by anyone: no bank, mobile money, fiscal device or tank gauge connection exists. Evidence supports a claim; it is not proof of payment.
- Discounts, cash expenses and refunds are declarations until a second signed-in person with the approval right decides each one. Rejected entries are left out of the figures; undecided ones are counted and reported as not approved, and approving the report then needs a stated reason.
