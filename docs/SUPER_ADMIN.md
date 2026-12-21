# Super Admin suite

Built 21 December 2026 at the owner's request, outside the phase order. Not published. Migrations 0041 (features), 0042 (tests), 0043 (one earlier table count).

## What a Super Admin can do
| Part | Built | Honest limits |
| --- | --- | --- |
| 1. Organizations and stations | Create a customer organization with its first legal entity, chart of accounts, fuel products, plan, trial and station limit; one-time owner invitation link; add stations; invite further owners; cancel invitations; change plan, subscription status, trial end and paid-up-to date; suspend and reactivate with a reason | No email is sent: the link is handed over. The Super Admin does not become a member and cannot open the customer's records. No "view as customer" |
| 2. Billing | Recurring revenue per month and year from active organizations × active stations × plan price; invoices per organization and period; part payments by bank transfer, cheque, mobile money or cash; cancel an unpaid invoice with a reason | Recorded by hand. No online payment, no automatic charge, no tax on the invoice, no PDF. A payment does not change the subscription. GoFuel's own books are not kept here |
| 3. Usage | Per organization: stations, people, shifts, journals, evidence files and their size, changes in 30 days, last activity | No AI usage and no AI allowance per plan: no AI feature exists yet (Phase 5) |
| 4. Support | Requests sent by customers from "Contact support" in the account menu; requests logged by the team; priority, status, assignee; internal notes and replies shown to the customer; search of every account by name, email or phone; suspend and restore an account with a reason | Replies appear in the app only; no email or message. Passwords cannot be seen or set |
| 5. Prices and connections | Published maximum fuel prices per region and product with dates and source; withdraw a wrong entry; list of outside services | Prices are typed in, not checked against EWURA, and stations do not read this list yet. Every outside service is shown as not connected, which is the truth |
| 6. System | Database size, table count, evidence storage, accounts, sign-ups, invitations, journals, recorded changes, posting queue, shifts and cases by status, suspended accounts | Counts read on page load. No failed sign-in attempts, response times, backups or offline queues |
| 7. Team and audit | Add and remove Super Admins by email; audit log of every platform change | One level of access for everyone on the team |

## Rules enforced in the database
- Every `platform_*` function refuses anyone who is not a Super Admin with "Not allowed"; anonymous callers have no permission at all.
- A suspended organization is read-only: its people keep permissions ending in `.view` and `.export` only.
- A station limit refuses a further station for customers and Super Admins alike.
- The demonstration organization cannot be changed from the Platform area.
- Invoice amount = stations × price; periods of one organization cannot overlap; a payment cannot exceed what is owed, cannot be dated in the future and cannot repeat a reference; an invoice with a payment cannot be cancelled.
- Nobody can remove themselves from the team or suspend their own account; a team member cannot be suspended.
- Customers cannot read GoFuel's invoice, payment, support-note or price tables, nor their audit entries.

## Tests
| Suite | Result | Note |
| --- | --- | --- |
| `select app_tests.platform_admin();` | 126 passed, 0 failed | First run. Two expectations were corrected before the first run by reading (invitation return value, order of two audit entries) |
| Phase 3 stage 2, stage 1 | 156, 109 passed | One table-count expectation updated (77 to 82) |
| Phase 2, Phase 1 | 400, 225 passed | Unchanged |
| On screen, desktop | 16 passed | The first run stopped at check 2 on an ambiguous locator in the script; corrected and continued |
| On screen, phone 390 px | 7 passed | Found a real fault: the invoice controls hid the panel heading. Fixed |
| Unit tests | 30 passed | Unchanged suites |

Not verified: two Super Admins acting at the same instant; suspension on screen from the customer's side (covered by 10 database checks); the Plans and Feature switches tabs were not re-exercised (unchanged code); the real owner account `ag@gofuel.africa` was not used.

## Left behind by testing
One organization, "ZZ Screen Check 1221-220413", with one station, suspended with the reason "Test organization created by the on-screen check". Its test invoice, payment, support request and price were removed. The temporary test user's Super Admin access was removed. Audit entries of the check remain, as audit entries always do.

## Decisions for the owner
1. Is read-only the right effect of suspension, or should a suspended organization lose access completely?
2. Should recording full payment activate or extend the subscription automatically?
3. Should GoFuel invoices carry VAT, and at what rate?
4. Should there be a support role that cannot change plans, prices or the team?
5. Should stations compare their prices with the published caps entered here instead of their own?

## Layout and dashboard (21 December 2026)

The sections are a side menu (black, collapsible to icons, a slide-in menu on phones) grouped as Overview, Customers, Platform and Control. `/platform` opens on **Dashboard**: the eight business figures from `platform_overview`, a "Needs attention" list (overdue invoices, high and urgent open requests, suspended customers, trials ending within 7 days or already ended, grace or expired subscriptions, customers with no owner or no active station), customers, most active customers, invoices waiting for payment, open requests, and counts of station records across all customers from `platform_health`. It adds no database function and shows no customer's sales, stock or money. The attention rules are tested in `src/test/platform-dashboard.test.ts`; the screen was checked at desktop and phone width.

### Charts (21 December 2026)

The dashboard now opens with a dark headline band (recurring revenue, with customers and stations over 12 months), six tiles and charts: activity in the last 30 days, invoiced and received per month, new customers per month, customers by subscription, stations by plan and by region. All of it comes from one read function, `platform_trends()` (`db/platform/02_trends.sql`): counts and GoFuel's own invoice money only, Tanzania business days and months, demonstration organization left out, Super Admin team only. `app_tests.platform_admin()` gained 10 checks for it (136 in total, all passing).
