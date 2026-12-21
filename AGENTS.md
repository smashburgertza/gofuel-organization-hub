<!-- LOVABLE:BEGIN -->
> [!IMPORTANT]
> This project is connected to [Lovable](https://lovable.dev). Avoid rewriting
> published git history — force pushing, or rebasing/amending/squashing commits
> that are already pushed — as it rewrites history on Lovable's side and the
> user will likely lose their project history.
>
> Commits you push to the connected branch sync back to Lovable and show up in
> the editor, so keep the branch in a working state.

## What Lovable manages

Rules outside this block are the project's own. Change the pieces below in
Lovable, not by hand. With the [Lovable MCP](https://mcp.lovable.dev)
connected, `send_message` asks Lovable to do it; otherwise ask the user to
use the editor.

- **Database.** Do not add or edit `supabase/migrations/` or `drizzle/`.
  Ask Lovable to change the schema.
- **Generated files.** Do not edit a file whose header says it is automatically
  generated.
- **AI gateway.** Keep model calls on Lovable's gateway, and keep
  `LOVABLE_API_KEY` out of browser code.
- **Connectors.** Lovable provides native connectors. `list_connectors` shows
  which are enabled; `get_connector_setup_url` only returns the dashboard link. When a
  connector is enabled, calls go through the connector gateway and need
  `LOVABLE_API_KEY`. When Lovable does not provide one, users can bring their
  own key and store it in Secrets.
- **Secrets.** Lovable manages them. Do not put secret values in the repo.
<!-- LOVABLE:END -->

## Project rules

- Authoritative money and quantity calculations, ratios, percentage changes and totals live in Postgres functions using NUMERIC and reach the client as exact decimal strings; client code only formats them and may convert to a number solely for chart geometry. Why: the specification forbids frontend calculations as the financial engine.
- Every aggregate, drill-down and metadata RPC resolves the caller's scope through `finance_scope`; never trust entity or station ids from the caller. Why: one scope rule prevents leaks between stations and legal entities.
- New tables get explicit per-table and per-column grants in their migration; default privileges are revoked. Why: least privilege behind row-level security.
- Database behaviour is tested in `app_tests` with isolated fixtures that roll back and assert the exact refusal message. Why: tests must not touch real or demo records or pass on any error.
- Posted ledger rows are created only by `post_journal` and never updated or deleted; corrections are reversals. Why: financial integrity and auditability.
- Authorization is enforced by row-level security and checked RPCs; `src/lib/access.ts` only hides controls. Why: hidden buttons are not a control.
- Every tenant table carries `organization_id` with composite foreign keys to its parent. Why: prevents cross-tenant references.
- Every screen of the specification is registered in `src/lib/nav.ts` with its phase; an unbuilt screen routes to the planned page, never to simulated functionality. Why: no dead buttons or fake modules.
- Seed and demo data exist only in the demo organization and are posted through `post_journal`. Why: dashboard totals must come from the ledger.
- Update `docs/IMPLEMENTATION_STATUS.md` and write a phase report at the end of each phase; the next phase starts once the phase's tests pass, without waiting for a go-ahead, and work pauses only for business decisions. Why: the owner chose autopilot between phases.
- Operations RPCs resolve the station from the record and check it with `ops_station` / `ops_scope`; application users only read operations tables. Why: one write path with separation of duties.
- Operational approval never posts to the ledger; it writes `pending_posting_events` with a stable versioned reference for the accounting phase to consume once. Why: no revenue or cost is recognised from unvalidated operations.
- Book stock changes only through `ops_move` (append-only movements, reversals for corrections); physical readings never overwrite it. Why: variance must stay visible.
- Records that mix operations with money (`shifts`, `reconciliation_runs`, `daily_station_reports`) are read through the redacting RPCs (`shift_view`, `shift_list`, `daily_report_list`, `ops_dashboard`), never by direct select of their money columns or JSON. Why: least privilege must hold inside embedded results.
- A stock gap is a balance per tank: aggregate with `ops_tank_gaps` (outstanding, baseline, net change), never by summing shift variances; a missing baseline is unknown. Why: summing repeats the same shortage.
- An approved report is never recalculated in place and an approved day is never changed: reopen with a new version, supersede events, reapprove. Why: approval, run and accounting events must describe the same figures.
- Evidence is linked to one record under `<org>/<station>/<uploader>/` and raises only that record's source. Why: a generic attachment must not upgrade unrelated sources.
- Operational records reach the ledger only through `post_operational_event` (source `operational_event`, id `<event>:<attempt>`), in date order per station; corrections go through `reverse_operational_posting`, never `reverse_journal`. Why: journal and stock value must move together, once.
- Stock value changes only through `cost_apply` inside a posting or reversal (moving weighted average per station and product). Why: quantity and value must never diverge from the ledger.
- A posted record is never superseded and its report never leaves the approved state until the posting is reversed. Why: operations must not replace figures accounting has recognised.
- Financial statements are Postgres functions over posted journal lines scoped by `finance_scope`; screens only format their decimal text. Why: statements must reconcile to the ledger.
- Financial documents (movements of money, expenses, customer and supplier documents, write-offs) post once through `post_journal` with their own source type and are reversed only by their own reversal function; `reverse_journal` refuses them. Why: a document and its journal must never diverge.
- Money leaving the business and write-offs post only after `fin_approve` records an approval by someone other than the recorder (two approvers from the amount in `approval_rules`). Why: separation of duties is enforced in the database, not by hidden buttons.
- Performance reports (profit and loss, dashboards) read `finance_perf_lines`; position reports (trial balance, balance sheet) read `finance_lines`. Why: the year-end closing entry must not erase a closed year's result.
- Every read function added to the database is called by a database test. Why: a statement function shipped untested failed on every call.
- Super Admin data (`platform_invoices`, `platform_payments`, `support_tickets`, `support_ticket_notes`, `platform_price_caps`) has no grants for application users; it is read and written only through `platform_*` functions that call `platform_guard()` first. Why: one checked path, and a Super Admin still has no policy on customer business tables.
- A suspended organization is read-only, enforced inside `perm_org_ids`, `perm_entity_ids`, `perm_station_ids` and `perm_any_station_ids` (only `.view` and `.export` permissions survive). Why: every write check already passes through these helpers, so no screen or function can forget it.
