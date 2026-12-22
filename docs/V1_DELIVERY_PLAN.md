# Commercial V1 delivery plan

Updated 22 December 2026. This is the dependency-ordered backlog after the UX foundation work on `gofuel/ux-2-foundation`. It does not promise that the full V1 fits within 130 Lovable credits.

## Delivery rule

- Codex/GitHub owns frontend screens, permission-aware navigation, unit tests, type checks, builds and browser tests.
- Lovable owns schema changes, migrations, generated database types, secrets, connectors and the AI gateway.
- No Lovable task is started until the remaining balance and a hard task limit are independently visible and the owner authorizes that spend.
- New screens remain planned until their checked RPCs exist and pass isolated database tests. No placeholder totals or simulated integrations.

## 1. Procurement and supplier costing

### Lovable task P4-A — purchasing and receipt matching

One bounded backend change: purchase requests, quotations, purchase orders and lines, approval state, goods-received notes tied to existing fuel deliveries, and three-way matching to existing supplier invoices. Add tenant keys, least-privilege grants, checked RPCs, idempotency keys and isolated rollback tests. Reuse existing suppliers, approval rules, `post_journal`, operational delivery records and goods-received-not-invoiced accounting. Do not post or value stock in the browser.

### Lovable task P4-B — landed cost and supplier adjustments

One bounded backend change after P4-A: versioned landed-cost allocation, supplier credits, returns and price adjustments. Apply stock value only through the existing cost/posting path; preserve immutable posted records and reverse corrections. Add exact-decimal RPC outputs and database tests covering partial deliveries, duplicate requests, mismatches, reversal and locked periods.

### GitHub frontend after each task

Build the procurement dashboard, requests, quotations, orders, pending deliveries, goods received, supplier invoice matching, approvals and purchase history directly from the new RPCs. Extend the existing Accounts Payable supplier experience instead of creating a second supplier ledger.

## 2. Corporate credit accounts

### Lovable task P4-C — account controls

One bounded backend change: corporate customer accounts, vehicles, drivers, per-account and per-vehicle limits, effective-dated fuel authorizations, station/product restrictions and checked balance/availability RPCs. The server must refuse expired, blocked or over-limit authorization and must resolve tenant/station scope itself.

### Lovable task P4-D — named credit sales and billing

One bounded backend change after P4-C: attach authorized credit sales to the existing customer ledger, consolidate invoice periods, issue statements, allocate collections and preserve the existing posting/reversal rules. Add concurrency and duplicate-authorization tests. Do not trust client-calculated available credit.

### GitHub frontend after each task

Build corporate customers, accounts, vehicles, drivers, authorizations, invoices, statements, collections and aging using the checked RPCs. Reuse Accounts Receivable and the existing party documents rather than duplicating balances.

## 3. Later V1 modules

1. **GoFuel Intelligence:** first define audited, permission-scoped read models and usage limits; then add Lovable gateway functions. AI suggestions never post, approve or alter records and must cite the underlying GoFuel records.
2. **People, assets and compliance:** employees/attendance before payroll; asset register before preventive maintenance; compliance records before reminders. Each requires separate tenant-scoped backend tasks and tests.
3. **Safe offline drafts:** local encrypted drafts only for explicitly supported forms, with expiry, user/station binding and clear unsynced status. Financial posting, approvals, stock movement and authorization checks stay online. Server idempotency must exist before any sync queue ships.
4. **Launch and security:** owner MFA, access review, security testing, accountant review, subscription enforcement, support runbooks, backups/recovery evidence, real-device accessibility checks and staged deployment. Main remains protected until these gates pass.

## Current blockers

- Phase 4 has no purchase-order, costing, corporate-account, vehicle, driver, limit or authorization RPCs in the generated client types.
- Tax, approval and mapping decisions listed in `docs/PHASE3_STAGE2.md` still require owner/accountant decisions.
- MFA, email delivery, full security review and production-like multi-session races remain open launch gates.
- The existing browser suites use isolated test organizations but require preserved test sessions and a local Playwright harness; they must not be pointed at production data.
