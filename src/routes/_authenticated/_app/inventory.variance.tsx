import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { gapAnalysisQuery, resolveRange, validateRange, type GapTank } from "@/lib/ops";
import { formatDate, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, Loadable, Notice, RangeInputs } from "@/components/app/ops";
import { GapSeries, GapStats, GapTankTable } from "@/components/app/stock-gap";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";

export const Route = createFileRoute("/_authenticated/_app/inventory/variance")({
  validateSearch: validateRange,
  head: () => pageHead("Variance Analysis", "Fuel stock gap per tank: outstanding gap, gap at the start, net change and the readings behind them."),
  component: Variance,
});

function Variance() {
  const ws = useWorkspace();
  const navigate = Route.useNavigate();
  const { from, to } = resolveRange(Route.useSearch());
  const query = useQuery(gapAnalysisQuery(ws.org.id, from, to, ws.entityId, ws.stationId));
  const [open, setOpen] = useState<GapTank | null>(null);
  return (
    <div>
      <PageHeader section="Fuel Inventory" title="Variance Analysis" description="Physical stock minus book stock, per tank, in litres. A negative figure is a shortage, a positive figure a surplus."
        actions={<RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />} />
      <Loadable query={query} height="h-96">
        {(g) => (
          <div className="space-y-4">
            <Notice>{g.basis}</Notice>
            <GapStats g={g.totals} timeZone={ws.org.timezone} />
            <Panel title="By tank" description={`${formatDate(g.scope.from)} to ${formatDate(g.scope.to)}. Choose a tank to see every reading behind its figures.`}>
              <GapTankTable tanks={g.tanks} onOpen={setOpen} />
            </Panel>
            <div className="grid gap-4 lg:grid-cols-2">
              <Panel title="By product" description="Tanks are worked out one by one first, then added. Shortages and surpluses are never netted.">
                <DataTable rows={g.by_product} rowKey={(r) => r.product_id ?? ""} empty="No tanks." minWidth={520}
                  columns={[
                    { header: "Product", cell: (r) => <span className="font-medium">{r.product_name}</span> },
                    { header: "Short now L", align: "right", cell: (r) => formatQuantity(r.outstanding_shortage_litres) },
                    { header: "Over now L", align: "right", cell: (r) => formatQuantity(r.outstanding_surplus_litres) },
                    { header: "Worse / better L", align: "right", cell: (r) => `${formatQuantity(r.net_change_worse_litres)} / ${formatQuantity(r.net_change_better_litres)}` },
                    { header: "Dispensed L", align: "right", cell: (r) => formatQuantity(r.throughput_litres) },
                  ]} />
              </Panel>
              <Panel title="By station">
                <DataTable rows={g.by_station} rowKey={(r) => r.station_id ?? ""} empty="No tanks." minWidth={520}
                  columns={[
                    { header: "Station", cell: (r) => <span className="font-medium">{r.station_code}</span> },
                    { header: "Short now L", align: "right", cell: (r) => formatQuantity(r.outstanding_shortage_litres) },
                    { header: "Over now L", align: "right", cell: (r) => formatQuantity(r.outstanding_surplus_litres) },
                    { header: "Worse / better L", align: "right", cell: (r) => `${formatQuantity(r.net_change_worse_litres)} / ${formatQuantity(r.net_change_better_litres)}` },
                    { header: "Tanks not compared", align: "right", cell: (r) => r.tanks_unknown },
                  ]} />
              </Panel>
            </div>
          </div>
        )}
      </Loadable>
      <Dialog open={open !== null} onOpenChange={(o) => !o && setOpen(null)}>
        <DialogContent className="max-h-[92vh] overflow-y-auto sm:max-w-4xl">
          <DialogHeader>
            <DialogTitle>{open ? `${open.station_code} ${open.code} — ${open.product_name}` : ""}</DialogTitle>
            <DialogDescription>Every comparison of physical and book stock in the period, oldest first. A reading that is not comparable is shown struck through with the reason and is left out of the figures.</DialogDescription>
          </DialogHeader>
          {open && <div className="p-4"><GapSeries t={open} timeZone={ws.org.timezone} /></div>}
        </DialogContent>
      </Dialog>
    </div>
  );
}
