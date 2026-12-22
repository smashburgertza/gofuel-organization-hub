# Roadmap — Phase 3 accounting and financial control (built in two stages; no publishing)

The owner chose autopilot on 19 December 2026: phases follow each other without a go-ahead message; work pauses only for business decisions. Open Phase 1 and Phase 2 owner items are listed in `docs/IMPLEMENTATION_STATUS.md` and `docs/PHASE2_HARDENING.md` and still stand.

## Stage 1 — done (`docs/PHASE3_STAGE1.md`)
- [x] Settings, account mapping, posting of operational records, stock value, reversal, journals, chart, periods
- [x] Trial balance, profit and loss, balance sheet, account statement, stock valuation

## Stage 2 — done (`docs/PHASE3_STAGE2.md`)
- [x] Approvals by a second person and approval amounts
- [x] Bank accounts, petty cash, movements of money, bank statement import and matching
- [x] Expenses: categories, recurring, approval, similar-expense check, posting, reversal
- [x] Customers and suppliers: invoices, credit notes, payments, aging against the ledger
- [x] Tax codes and tax report; cash flow statement; combined statements
- [x] Closing checklist, period lock, year-end entry, write-off of differences under review
- [x] Pending Approvals; CSV download and print
- [x] Tests: database 156 and 109, regressions 400 and 225, browser 17, unit 30

## Left inside Phase 3 (not built; see `docs/PHASE3_STAGE2.md` section 6)
- [ ] Automatic posting on approval — waits on the accountant's review of the rules
- [ ] Foreign currency; elimination of balances between legal entities
- [ ] Landed costs, price adjustments, supplier credits, returns — belongs with supplier invoices tied to deliveries (Phase 4)
- [ ] Non-Fuel Sales, Sales Adjustments, Payment Methods screens
- [ ] Excel and PDF files; tests with simultaneous sessions for stage 2; lint and accessibility audit

## Waiting on the owner
- [ ] Decisions 1–8 in `docs/PHASE3_STAGE2.md` (tax, approval amounts, who approves, mapping confirmation, write-off accounts)
- [ ] Review of mapping and posting rules by a qualified accountant
- [ ] Phase 1 owner gates (administrator sign-in, email delivery, multi-factor sign-in)
- [ ] Phase 2 hardening owner decisions 2–7

## Super Admin suite — done 21 December 2026 (`docs/SUPER_ADMIN.md`)
- [x] Organizations, stations, plan and trial, station limit, read-only suspension, owner invitations
- [x] Invoices and payments by hand, recurring revenue; usage; support both ways; people lookup; published prices; system figures; team
- [ ] Waiting on the owner: decisions 1–5 in `docs/SUPER_ADMIN.md`
- [ ] Not built: AI usage (Phase 5), connections and online payment (Phase 8–9), limited support role, support access to customer records (Phase 9)

## Next
- [ ] Phase 4 — Procurement and Corporate Accounts (backend not started; dependency order and scoped Lovable tasks in `docs/V1_DELIVERY_PLAN.md`)
