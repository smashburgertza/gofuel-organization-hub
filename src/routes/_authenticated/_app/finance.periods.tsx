import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { type PeriodRow } from "@/lib/finance";
import { rpc } from "@/lib/ops";
import { formatCount, formatDate, formatDateTime } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, Loadable, Notice, useAct } from "@/components/app/ops";
import { EntityChooser, NotAllowed, useEntity } from "@/components/app/finance";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/finance/periods")({
  head: () => pageHead("Financial Periods", "Monthly accounting periods of a legal entity: open, closed or locked."),
  component: Periods,
});

function Periods() {
  const ws = useWorkspace();
  const entity = useEntity();
  const allowed = ws.canAnywhere("ledger.view");
  const query = useQuery({
    queryKey: ["ops", "fin", "periods", ws.org.id, entity?.id], enabled: allowed && !!entity,
    queryFn: () => rpc<{ can_configure: boolean; rows: PeriodRow[] }>("period_list", { _org: ws.org.id, _entity: entity?.id }),
  });
  const setStatus = useAct((a: { id: string; status: string }) => rpc("set_period_status", { _period: a.id, _status: a.status }), "Period updated");
  const header = <PageHeader section="Finance and Accounting" title="Financial Periods" description={entity ? `Accounting periods of ${entity.name}. Nothing can be posted into a closed period.` : "Nothing can be posted into a closed period."} />;
  if (!allowed) return <div>{header}<NotAllowed what="The ledger" /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  return (
    <div>
      {header}
      <div className="space-y-3">
        <Notice>A period cannot be closed while records dated in it are still open. The checklist, the final lock and the year-end entry are under <Link to="/finance/closing" className="font-medium underline">Financial Closing</Link>.</Notice>
        <Panel>
          <Loadable query={query}>
            {(d) => (
              <DataTable rows={d.rows} rowKey={(r) => r.id} empty="No accounting periods." minWidth={760}
                columns={[
                  { header: "Period", cell: (r) => <><div className="font-medium">{r.name}</div><div className="text-xs text-muted-foreground">{formatDate(r.start_date)} – {formatDate(r.end_date)}</div></> },
                  { header: "Status", cell: (r) => <><StatusPill tone={r.status === "open" ? "warning" : "success"}>{r.status === "open" ? "Open" : r.status === "closed" ? "Closed" : "Locked"}</StatusPill>
                    {r.closed_at && <div className="mt-1 text-xs text-muted-foreground">{r.closed_by || "—"}, {formatDateTime(r.closed_at, ws.org.timezone)}</div>}</> },
                  { header: "Journals", align: "right", cell: (r) => formatCount(r.journal_count) },
                  { header: "Unposted records", align: "right", cell: (r) => (r.unposted > 0
                    ? <Link to="/finance/postings" className="font-semibold text-warning hover:underline">{formatCount(r.unposted)}</Link> : "0") },
                  { header: "", align: "right", cell: (r) => (!d.can_configure || r.status === "locked" ? null : r.status === "open"
                    ? <Button size="sm" variant="outline" disabled={setStatus.isPending} onClick={() => setStatus.mutate({ id: r.id, status: "closed" })}>Close period</Button>
                    : <Button size="sm" variant="ghost" disabled={setStatus.isPending} onClick={() => setStatus.mutate({ id: r.id, status: "open" })}>Reopen</Button>) },
                ]} />
            )}
          </Loadable>
        </Panel>
      </div>
    </div>
  );
}
