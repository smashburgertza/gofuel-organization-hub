# Implementation status

Last updated: 17 December 2026 (Phase 1 hardening sprint)

**Gate: Phase 1 is hardened and awaits independent review and the owner's go-ahead. It is not approved, not published and not production ready. Phase 2 has not been started.**

## Hardening sprint — the seven review findings

| # | Finding | Before | After | Evidence |
| --- | --- | --- | --- | --- |
| 1 | Access scope | Journal count, last posting time and period status in `dashboard_overview` covered the whole organization even for a station- or entity-restricted person. `has_permission` trusted the entity and station ids the caller supplied. Application roles held broad table privileges: the first harness run recorded 168 table privileges for anonymous visitors and showed a signed-in person could mark their own email as verified. | One scope rule (`finance_scope`) is applied to every figure, chart, total, metadata field and ledger drill-down. `has_permission` and `assert_scope` refuse an entity or station that does not belong to the organization or to each other. All table privileges were revoked and re-granted per table and column. | Harness groups `scope` 29, `rls` 16, `perm` 7, `escalate` 11, `catalog` 7; browser check 8 (journal count 654 for the organization, 131 for one station) |
| 2 | Finance calculations | `derive()` in `src/lib/overview.ts` and both dashboards calculated gross, operating and net profit, margins, percentage changes and station totals with JavaScript numbers. "Net profit" was shown although no income tax is recorded. | Every figure, ratio, percentage change and station total is calculated in Postgres `NUMERIC` and sent as exact decimal text. The browser formats text and uses approximate numbers only for bar heights and pie angles. Profit and loss is split into gross profit, operating profit, other income, other expenses, financing expenses, profit before tax, income tax expense and net profit after tax. | Harness groups `fin` 29, `currency` 4, `chart` 1; browser checks 2, 4, 5, 6 against an independent SQL sum |
| 3 | Multi-company tests | Checks ran against one demo organization and accepted any error as a pass. | Isolated fixtures (2 organizations, 2 legal entities in one of them, 4 stations, people with distinct grants) run as the real `authenticated` role; each refusal is matched to its expected message; everything is rolled back. | `docs/test-results/phase1_hardening_db.json`: 225 passed, 0 failed |
| 4 | Date comparisons | A month was compared with the preceding period of the same number of days. | Full month against the previous calendar month; month to date against the same days of the previous month, clamped to its last day; any other range against the immediately preceding range of equal length. The dashboards print the exact comparison dates and basis. | Harness group `dates` 16; browser checks 3 and 9 |
| 5 | Sign-in and email | Marked done without evidence of delivery. | Code and fixture checks pass (see below). Email delivery is reported separately as not observed. Invitation links are labelled as shared manually. | Harness groups `invite` 19, `session` 3 |
| 6 | Platform administrator | Provisioning by email, not tested with fixtures. | Requires the exact address `ag@gofuel.africa`, a confirmed email and an account that is not suspended; granted only by the server when the sign-in system confirms the email; no application call can grant it. | Harness group `admin` 19 |
| 7 | Design and quality | — | Black sidebar, gold #FFC107, white content and Inter kept. Dashboards and ledger drill-down checked at 1280 px and 390 px. Demo banner kept. | Screenshots listed below; build OK; 19 of 19 unit tests |

## What was changed
- Migrations: `0004_phase1_hardening_scope_finance_integrity`, `0005_app_tests_phase1_hardening_harness`, `0006_phase1_hardening_least_privilege_table_grants`.
- App: `src/lib/overview.ts` (no arithmetic; exact decimal text), `src/lib/format.ts` (text and BigInt formatting), Executive and Finance dashboards, General Ledger (server functions `ledger_lines` and `ledger_totals`, profit-and-loss section filter), legal-entity selector in the top bar (shown when an organization has more than one legal entity), comparison dates and basis on both dashboards, manual-sharing note on invitations.
- Baseline preserved: 4,223 balanced journals, 5 demo stations, 23 tables with row-level security, November 2026 demo revenue TZS 2,438,382,710.00.

## Test results (17 December 2026)
| Suite | Command | Result |
| --- | --- | --- |
| Database harness, isolated fixtures, rolled back | `select app_tests.phase1_hardening();` | 225 passed, 0 failed (run twice after the last migration) |
| Catalogue checks | `db/tests/phase1_catalog_checks.sql` | 0 tables without row-level security; 0 definer functions without a fixed search path; anonymous visitors can call only `get_invitation`; 0 internal functions callable by users; the only table-wide write privilege is insert and delete on `station_assignments` (restricted by policy) |
| Unit tests | `bunx vitest run` | 19 passed, 0 failed |
| Type check and build | platform check after the last change | build OK |
| Browser walk-through, temporary read-only test account in the demo | `/tmp/browser/hardening/check.py` (output in `docs/test-results/phase1_hardening_browser.txt`) | 11 passed, 0 failed |

November 2026 demo figures shown in the app and equal to an independent SQL sum of ledger lines: revenue 2,438,382,710; cost of sales 2,298,267,085; gross profit 140,115,625; operating expenses 56,886,709; operating profit 83,228,916; financing expenses 10,000,000; profit before tax 73,228,916; station ST01 operating profit 18,775,822; cash and bank 1,257,787,731; total assets 5,294,282,713; total liabilities 1,112,878,145.

The first harness run in this sprint failed 11 checks; they exposed the table-privilege gap fixed by migration `0006`.

## Skipped or not verified
- Concurrency: two sessions posting the same source reference at the same moment was not run (the harness is one session). The advisory lock and the unique constraint on the source reference are present and the sequential duplicate is refused.
- Live owner sign-in to the Platform Super Admin screens: not exercised. The database shows `ag@gofuel.africa` exists, is confirmed and passes the administrator check; nobody was impersonated.
- Email: no inbox receipt was observed for confirmation, password reset or invitations. The owner's account is confirmed, which shows one confirmation link was received and used. No sender domain is configured, so sign-in emails use the default sender and invitation emails are not sent at all.
- Password reset was not exercised end to end (it needs a real inbox).
- Exports: none exist in Phase 1.

## Owner actions
1. Sign in as `ag@gofuel.africa` and open the Platform area to confirm live administrator access.
2. Request a password reset for that account and confirm the email arrives and works.
3. Decide on a sender domain; invitation emails can only be sent after it is connected and verified.
4. Have an accountant review the profit-and-loss section assigned to each account (`docs/ACCOUNTING_RULES.md`).

## Left behind by testing
- Two temporary test sign-ins (`agent-test+…@example.com`) remain in the sign-in system without a profile or any access; they cannot be removed from here.
- The demo organization's audit trail keeps the entries for the temporary test account joining and being removed. Audit safeguards were not switched off in this sprint.

## Pending against the master specification
Swahili, multi-factor sign-in, custom roles, approval workflows, automatic invitation email, exports, multi-currency translation (totals across currencies are refused rather than combined), remembering the station filter across a page reload, and the Phase 2–9 modules. No integration is simulated.

## Phases 2–9
Not started. Scope and gates are in the approved plan (`.lovable/plan/`).
