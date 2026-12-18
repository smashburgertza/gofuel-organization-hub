# Roadmap — Phase 3 accounting and financial control (in progress; no publishing)

Phase 2 gate closed by the owner on 19 December 2026. Open Phase 2 hardening items and Phase 1 owner gates are listed in `docs/PHASE2_HARDENING.md` and `docs/IMPLEMENTATION_STATUS.md` and still stand.

## Stage 1 — done (`docs/PHASE3_STAGE1.md`)
- [x] Accounting settings, account mapping and its confirmation
- [x] Posting of approved operational records, in date order, once each
- [x] Stock value at moving weighted average; reversal of a posting
- [x] Posted reports protected from reopening until reversed
- [x] Journal entries, manual journal, chart of accounts, periods
- [x] Trial balance, profit and loss, balance sheet, account statement, stock valuation
- [x] Tests: database 109, regressions 400 and 225, concurrency 4, browser 17, unit 27

## Remaining Phase 3 work — not started
- [ ] Cash and bank: financial accounts, deposit confirmation, bank statement import, reconciliation, petty cash, cash transfers
- [ ] Expenses: categories, recording, limits and approvals, duplicate detection, posting
- [ ] Accounts receivable and payable ledgers with aging
- [ ] Cash flow statement
- [ ] Write-off workflow for differences under review, linked to discrepancy cases
- [ ] Tax codes and tax management
- [ ] Financial closing checklist, year-end entries, period locking
- [ ] Consolidation, transactions between legal entities, foreign currency
- [ ] Exports (PDF, Excel, CSV); Pending Approvals; Approval Workflows; Payment Methods; Tax Settings
- [ ] Costing: landed costs, price adjustments, supplier credits, returns, replacement-cost margin

## Waiting on the owner
- [ ] Decisions 1–8 in `docs/PHASE3_STAGE1.md` (tax treatment, write-offs, manual or automatic posting, who may post)
- [ ] Review of mapping and posting rules by a qualified accountant
- [ ] Phase 1 owner gates (administrator sign-in, email delivery, multi-factor sign-in)
- [ ] Phase 2 hardening owner decisions 2–7
