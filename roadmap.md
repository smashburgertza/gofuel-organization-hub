# Roadmap — Phase 2 fuel operations (no Phase 3, no publishing)

- [x] A Phase 1 gates carried forward and recorded as open
- [x] B Data and security foundation (migrations 0007–0011, 0014)
- [x] C Station configuration screens
- [x] D Manager daily operations: open, record, close, review, correct, daily report
- [x] E Meter and sales engine
- [x] F Inventory, deliveries, transfers, adjustments, variance
- [x] G GoFuel Verify reconciliation and discrepancy cases
- [x] H Accounting boundary: events awaiting accounting, nothing posted
- [x] I Screens live; other modules still planned
- [x] J Tests: database 286 of 286, Phase 1 regression 225 of 225, unit 26 of 26, browser 24 of 24
- [x] K Documents updated
- [ ] Simultaneous two-session shift submission, transfer receipt and ledger race tests — not run
- [ ] Browser checks of transfers, evidence upload, meter rollover/reset, in-shift price change, incidents — not run
- [ ] Swahili for the manager flow — not built
- [ ] Time to close under 15 minutes — needs a pilot
- [ ] Phase 1 owner gates (live administrator sign-in, email delivery, accountant review, multi-factor sign-in) — wait on the owner
- [ ] Independent review and owner go-ahead before Phase 3

## Phase 2 hardening (authorized 18 December 2026) — in progress, nothing applied
- [x] Read rules, migrations, tests; compared live functions with the repository (122 functions, no differences)
- [x] Confirmed finding 4 on live data: cash case e0027196 shows -10,000 while its current reconciliation shows 0.00
- [x] Found: `docs/test-results/` was never saved in the repository
- [ ] Findings 1, 3, 4, 5, 6, 7: draft SQL in `db/phase2/drafts/` — not applied, not tested
- [ ] Finding 2: per-tank stock gap analysis and dashboard — not written
- [ ] Backfill of the stale case, test harness, screens, concurrency tests, screenshots, documents — not started
