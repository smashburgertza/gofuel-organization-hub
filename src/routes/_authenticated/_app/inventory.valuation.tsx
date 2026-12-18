import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { COST_KIND, scopeArgs, type CostMovement, type Valuation } from "@/lib/finance";
import { rpc } from "@/lib/ops";
import { formatAmount, formatDate, formatMoney, formatQuantity, isNegative } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, Loadable, Notice, Stat } from "@/components/app/ops";
import { Amount, JournalDialog, NotAllowed } from "@/components/app/finance";
import { scopeName } from "@/components/app/overview-meta";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";

export const Route = createFileRoute("/_authenticated/_app/inventory/valuation")({
  head: () => pageHead("Inventory Valuation", "Fuel stock value by station and product at moving weighted-average cost."),
  component: ValuationPage,
});

type Row = Valuation["rows"][number];

function ValuationPage() {
  const ws = useWorkspace();
  const allowed = ws.canAnywhere("finance.view");
  const [open, setOpen] = useState<Row | null>(null);
  const [journal, setJournal] = useState<string | null>(null);
  const query = useQuery({ queryKey: ["ops", "fin", "valuation", ws.org.id, ws.entityId, ws.stationId], enabled: allowed,
    queryFn: () => rpc<Valuation>("inventory_valuation", { _org: ws.org.id, ...scopeArgs(ws.entityId, ws.stationId) }) });
  const history = useQuery({ queryKey: ["ops", "fin", "cost-history", open?.station_id, open?.product_id], enabled: !!open,
    queryFn: () => rpc<CostMovement[]>("inventory_cost_history", { _org: ws.org.id, _station: open?.station_id, _product: open?.product_id }) });
  const header = <PageHeader section="Fuel Inventory" title="Inventory Valuation" description={`Stock value of ${scopeName(ws)} at moving weighted-average cost, from postings to the ledger.`} />;
  if (!allowed) return <div>{header}<NotAllowed what="Stock value" /></div>;
  return (
    <div>
      {header}
      <Loadable query={query} height="h-72">
        {(v) => (
          <div className="space-y-3">
            <div className="grid gap-3 sm:grid-cols-2">
              <Stat label="Stock value with cost records" value={formatMoney(v.total_value, v.currency)} note="Quantity and value moved together by each posting" />
              <Stat label="Fuel stock accounts in the ledger" value={formatMoney(v.ledger_inventory, v.currency)}
                note={v.total_value === v.ledger_inventory ? "Agrees with the cost records" : "Differs from the cost records: the ledger holds stock value posted without cost records, for example before operational posting started or by manual journal"} />
            </div>
            <Panel>
              <DataTable rows={v.rows} rowKey={(r) => `${r.station_id}:${r.product_id}`} empty="No tanks or stock value in this selection." minWidth={900}
                columns={[
                  { header: "Station", cell: (r) => r.station_name },
                  { header: "Product", cell: (r) => r.product_name },
                  { header: "Litres valued", align: "right", cell: (r) => (r.quantity === null ? <span className="text-muted-foreground">No value on record</span> : formatQuantity(r.quantity)) },
                  { header: `Value (${v.currency})`, align: "right", cell: (r) => <Amount value={r.value} /> },
                  { header: "Average cost per litre", align: "right", cell: (r) => (r.average_cost ? formatAmount(r.average_cost) : "—") },
                  { header: "Book stock, litres", align: "right", cell: (r) => (r.book_litres ? formatQuantity(r.book_litres) : "—") },
                  { header: "Valued minus book", align: "right", cell: (r) => (r.difference_litres === null ? "—"
                    : <span className={isNegative(r.difference_litres) || /[1-9]/.test(r.difference_litres) ? "font-semibold text-warning" : ""}>{formatQuantity(r.difference_litres)}</span>) },
                  { header: "Unposted records", align: "right", cell: (r) => (r.unposted > 0 ? <Link to="/finance/postings" className="font-semibold text-warning hover:underline">{r.unposted}</Link> : "0") },
                  { header: "", align: "right", cell: (r) => (r.quantity === null ? null : <Button size="sm" variant="ghost" onClick={() => setOpen(r)}>History</Button>) },
                ]} />
            </Panel>
            <Notice>Litres valued follow the ledger; book stock follows operations. They differ while approved records are still unposted. This is an accounting value, not a replacement cost, and it has not been reviewed by an accountant.</Notice>
          </div>
        )}
      </Loadable>
      <Dialog open={!!open} onOpenChange={(o) => { if (!o) setOpen(null); }}>
        <DialogContent className="max-h-[92vh] overflow-y-auto sm:max-w-3xl">
          <DialogHeader>
            <DialogTitle>{open?.product_name} at {open?.station_name}</DialogTitle>
            <DialogDescription>Every change of stock value, newest first. Stock leaves at the average cost held at that moment.</DialogDescription>
          </DialogHeader>
          <Loadable query={history}>
            {(rows) => (
              <div className="overflow-x-auto rounded-lg border">
                <table className="w-full min-w-[680px] text-sm">
                  <thead><tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
                    <th scope="col" className="px-3 py-2">Date</th><th scope="col" className="px-3 py-2">Change</th><th scope="col" className="px-3 py-2 text-right">Litres</th>
                    <th scope="col" className="px-3 py-2 text-right">Value</th><th scope="col" className="px-3 py-2 text-right">Litres after</th><th scope="col" className="px-3 py-2 text-right">Average after</th><th scope="col" className="px-3 py-2">Journal</th>
                  </tr></thead>
                  <tbody>
                    {rows.map((m) => (
                      <tr key={m.id} className="border-b last:border-0">
                        <td className="whitespace-nowrap px-3 py-1.5 tabular-nums">{formatDate(m.movement_date)}</td>
                        <td className="px-3 py-1.5">{COST_KIND[m.kind] ?? m.kind}</td>
                        <td className="px-3 py-1.5 text-right tabular-nums">{formatQuantity(m.quantity)}</td>
                        <td className="px-3 py-1.5 text-right"><Amount value={m.value} /></td>
                        <td className="px-3 py-1.5 text-right tabular-nums">{formatQuantity(m.quantity_after)}</td>
                        <td className="px-3 py-1.5 text-right tabular-nums">{m.average_after ? formatAmount(m.average_after) : "—"}</td>
                        <td className="px-3 py-1.5"><button type="button" className="font-semibold tabular-nums text-gold-deep hover:underline" onClick={() => setJournal(m.journal_entry_id)}>#{m.entry_number}</button></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </Loadable>
        </DialogContent>
      </Dialog>
      <JournalDialog id={journal} onClose={() => setJournal(null)} />
    </div>
  );
}
