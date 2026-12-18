import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { type CashOverview } from "@/lib/money";
import { rpc } from "@/lib/ops";
import { formatCount, formatDate, formatMoney } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, Loadable, Notice, Stat } from "@/components/app/ops";
import { Amount, EntityChooser, NotAllowed, useEntity } from "@/components/app/finance";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/cash/")({
  head: () => pageHead("Cash Overview", "Money held in bank accounts, petty cash and at stations, from the ledger."),
  component: CashOverviewPage,
});

function CashOverviewPage() {
  const ws = useWorkspace();
  const entity = useEntity();
  const allowed = ws.canAnywhere("cash.view");
  const query = useQuery({
    queryKey: ["ops", "money", "overview", ws.org.id, entity?.id], enabled: allowed && !!entity,
    queryFn: () => rpc<CashOverview>("cash_overview", { _org: ws.org.id, _entity: entity?.id }),
  });
  const header = <PageHeader section="Cash and Bank" title="Cash Overview" description={entity ? `Money of ${entity.name} as the ledger holds it. Sales money appears here once the station reports are posted.` : "Money as the ledger holds it."}
    actions={<Button asChild variant="outline"><Link to="/cash/transfers">Movements of money</Link></Button>} />;
  if (!allowed) return <div>{header}<NotAllowed what="Cash and bank" /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  return (
    <div>
      {header}
      <Loadable query={query} height="h-96">
        {(d) => (
          <div className="space-y-4">
            <div className="grid gap-3 sm:grid-cols-3">
              <Stat label="Money in cash and bank accounts" value={formatMoney(d.total_money, d.currency)} note="Station cash, cash on the way, petty cash and bank accounts" />
              <Stat label="Bank accounts and petty cash boxes" value={formatCount(d.accounts.length)} note={<Link to="/cash/accounts" className="hover:underline">Manage accounts</Link>} />
              <Stat label="Movements waiting for a decision" value={formatCount(d.pending_transfers)} note={<Link to="/cash/transfers" className="hover:underline">Open the list</Link>} />
            </div>
            <Panel title="Bank accounts and petty cash" description="Balance of each account's own ledger account.">
              <DataTable rows={d.accounts} rowKey={(r) => r.id} empty="No bank account or petty cash box yet. Add one under Bank Accounts." minWidth={720}
                columns={[
                  { header: "Account", cell: (r) => <><div className="font-medium">{r.name}</div><div className="text-xs text-muted-foreground">{r.kind === "bank" ? [r.bank_name, r.account_number].filter(Boolean).join(" · ") : `Petty cash${r.station_name ? `, ${r.station_name}` : ""}`}</div></> },
                  { header: "Status", cell: (r) => <StatusPill tone={r.is_active ? "success" : "neutral"}>{r.is_active ? "In use" : "Switched off"}</StatusPill> },
                  { header: "Statement", cell: (r) => (r.kind !== "bank" ? "—" : r.last_statement_date
                    ? <><div>To {formatDate(r.last_statement_date)}</div>{r.unmatched_statement_lines > 0 && <Link to="/cash/reconciliation" className="text-xs font-semibold text-warning hover:underline">{formatCount(r.unmatched_statement_lines)} lines not matched</Link>}</>
                    : <span className="text-muted-foreground">No statement imported</span>) },
                  { header: "Balance in the ledger", align: "right", cell: (r) => <Amount value={r.balance} /> },
                ]} />
            </Panel>
            <Panel title="Station cash" description="By station, from posted station reports and movements of money.">
              <DataTable rows={d.stations} rowKey={(r) => r.station_id} empty="No station." minWidth={760}
                columns={[
                  { header: "Station", cell: (r) => <span className="font-medium">{r.station_name}</span> },
                  { header: "Cash at the station", align: "right", cell: (r) => <Amount value={r.cash} /> },
                  { header: "On the way to the bank", align: "right", cell: (r) => <Amount value={r.in_transit} /> },
                  { header: "Shortages and overs under review", align: "right", cell: (r) => <Amount value={r.under_review} /> },
                  { header: "Cash expenses awaiting classification", align: "right", cell: (r) => <Amount value={r.awaiting_classification} /> },
                ]} />
            </Panel>
            <Panel title="Receipts not yet in the bank" description="Deposits on the way and electronic sales awaiting settlement. Record a movement of money when they reach the bank.">
              <DataTable rows={d.clearing} rowKey={(r) => r.role} empty="Nothing mapped." minWidth={420}
                columns={[{ header: "Where", cell: (r) => r.label }, { header: "Balance", align: "right", cell: (r) => <Amount value={r.balance} /> }]} />
            </Panel>
            <Notice>No bank or mobile money service is connected. Bank balances here are what was recorded in the ledger; compare them with the bank on the Bank Reconciliation screen.</Notice>
          </div>
        )}
      </Loadable>
    </div>
  );
}
