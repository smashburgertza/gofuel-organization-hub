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
- [x] Simultaneous shift submission, transfer receipt and ledger posting race tests — run in the hardening round (period close against posting still not run)
- [ ] Browser checks of transfers, meter rollover/reset, in-shift price change, incidents — not run (evidence upload run in the hardening round)
- [ ] Swahili for the manager flow — not built
- [ ] Time to close under 15 minutes — needs a pilot
- [ ] Phase 1 owner gates (live administrator sign-in, email delivery, accountant review, multi-factor sign-in) — wait on the owner
- [ ] Independent review and owner go-ahead before Phase 3

## Phase 2 hardening (authorized 18 December 2026) — done, gate open for independent review
- [x] Findings 1–7 fixed by migrations 0018–0023 with matching screens (`docs/PHASE2_HARDENING.md`)
- [x] Stale cash case corrected: original −10,000 kept, now 0, awaiting independent closure
- [x] Database suite 400 of 400, Phase 1 regression 225 of 225, concurrency 13 of 13, browser 21 of 21, unit 26 of 26, production build
- [x] Raw results and screenshots saved in `docs/test-results/`
- [ ] Reviewer notification when a case reopens — no notification channel exists yet
- [ ] Controlled late-correction workflow for a closed day; segmented supply change during a shift — not built, both refused
- [ ] Checks not written: shared-tank overlap, backdated supply change, unavailable source, assistant manager / accountant / finance manager / external auditor identities
- [ ] Owner decisions 1–7 in `docs/PHASE2_HARDENING.md`
- [ ] Independent review and owner go-ahead before Phase 3
