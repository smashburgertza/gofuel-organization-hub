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

- Authoritative money and quantity calculations live in Postgres functions using NUMERIC; client code only formats. Why: the specification forbids frontend calculations as the financial engine.
- Posted ledger rows are created only by `post_journal` and never updated or deleted; corrections are reversals. Why: financial integrity and auditability.
- Authorization is enforced by row-level security and checked RPCs; `src/lib/access.ts` only hides controls. Why: hidden buttons are not a control.
- Every tenant table carries `organization_id` with composite foreign keys to its parent. Why: prevents cross-tenant references.
- Every screen of the specification is registered in `src/lib/nav.ts` with its phase; an unbuilt screen routes to the planned page, never to simulated functionality. Why: no dead buttons or fake modules.
- Seed and demo data exist only in the demo organization and are posted through `post_journal`. Why: dashboard totals must come from the ledger.
- Update `docs/IMPLEMENTATION_STATUS.md` at the end of each phase and do not start the next phase before its gate passes. Why: phases are gated by the owner.
