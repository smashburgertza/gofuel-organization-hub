# Reconciliation rules (GoFuel Verify)

Status: designed, not built. Implementation is Phase 2 (pump, tank, cash) and Phase 8 (fiscal, bank and mobile money feeds).

## Sources and verification classes
Five sources are cross-checked: pump and nozzle readings, tank inventory movements, fiscal sales records, recorded cash/electronic/credit sales, and independently verified bank and mobile money settlements. Each carries one class: manager reported, evidence attached, independently verified, hardware sourced, awaiting verification, inconsistent, unavailable.

## Formulas
- Gross dispensed litres = closing meter − opening meter, with explicitly configured rollover; meter replacement or reset only through an approved meter event.
- Saleable litres = gross dispensed − verified non-sale dispensing (tests, returns to tank, internal use).
- Expected sales = Σ saleable litres × the selling price effective when dispensed. A price change inside a shift needs an intermediate reading or transaction-level data; a whole shift is never priced at the latest price.
- Expected closing stock = opening book stock + received + inbound transfers + verified returns − gross dispensing − outbound transfers ± approved adjustments. Non-sale dispensing already inside gross meter movement is not deducted twice.
- Stock variance = physical closing stock − expected closing stock (negative = shortage). Reported in litres, as a percentage of gross throughput for the same period and tank, at inventory cost and at retail value, daily and rolling 7 and 30 days.
- Expected closing cash = opening cash + cash sales + cash debtor collections + cash transfers in − approved cash expenses − cash deposits − cash transfers out − approved cash refunds.
- Cash variance = actual closing cash − expected closing cash. Debt collections and deposits are never revenue.

## Rules
- A variance is not classified as theft automatically, and book stock is never overwritten by a physical reading. Approved adjustments create traceable stock movements and journals.
- A suspected leak triggers an urgent safety escalation for qualified human review.
- Outcomes: reconciled, reconciled with approved adjustments, awaiting independent verification, unresolved discrepancy, critical exception. Unresolved exceptions open one investigation case per source event.
- Every source record has a unique identifier; reprocessing the same record never posts twice.
