import { createFileRoute, Link } from "@tanstack/react-router";

import { useWorkspace } from "@/lib/workspace";
import { formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, Loadable, Notice, ReconStatus } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";

export const Route = createFileRoute("/_authenticated/_app/inventory/")({
  head: () => pageHead("Inventory Overview", "Book stock by product and tank, last physical readings and fuel in transit."),
  component: InventoryOverview,
});

function InventoryOverview() {
  const ws = useWorkspace();
  const fuel = useFuel();
  return (
    <div>
      <PageHeader section="Fuel Inventory" title="Inventory Overview" description="Quantities only. Book stock comes from the stock movement record; physical readings are shown beside it." />
      <Loadable query={fuel.query} height="h-96">
        {(d) => (
          <div className="space-y-4">
            <Notice>{d.valuation}</Notice>
            <Panel title="By product">
              <DataTable rows={d.products} rowKey={(r) => r.product_id} empty="No tanks are configured in the stations you can see." minWidth={560}
                columns={[
                  { header: "Product", cell: (r) => <span className="font-medium">{r.product_code} <span className="text-muted-foreground">{r.product_name}</span></span> },
                  { header: "Tanks", align: "right", cell: (r) => r.tank_count },
                  { header: "Book stock L", align: "right", cell: (r) => formatQuantity(r.book_litres) },
                  { header: "Safe capacity L", align: "right", cell: (r) => formatQuantity(r.safe_capacity_litres) },
                  { header: "Capacity L", align: "right", cell: (r) => formatQuantity(r.capacity_litres) },
                ]} />
            </Panel>
            <Panel title="By tank" action={<Link to="/inventory/tanks" className="text-sm font-semibold text-gold-deep hover:underline">Tank details</Link>}>
              <DataTable rows={d.tanks} rowKey={(r) => r.id} empty="No tanks configured." minWidth={900}
                columns={[
                  { header: "Tank", cell: (r) => <span className="font-medium">{r.station_code} {r.code} <span className="text-muted-foreground">{r.product_code}</span></span> },
                  { header: "Book stock L", align: "right", cell: (r) => (r.has_movements ? formatQuantity(r.book_litres) : "No opening stock") },
                  { header: "Last physical L", align: "right", cell: (r) => (r.last_physical ? formatQuantity(r.last_physical.volume_litres) : "—") },
                  { header: "Read", cell: (r) => (r.last_physical ? formatDateTime(r.last_physical.taken_at, ws.org.timezone) : "No reading") },
                  { header: "Last shift variance L", align: "right", cell: (r) => (r.last_variance ? formatQuantity(r.last_variance.variance) : "—") },
                  { header: "Status", cell: (r) => <div className="flex flex-wrap gap-1">{r.last_variance && <ReconStatus status={r.last_variance.status} />}{r.below_reserve && <StatusPill tone="warning">Below minimum reserve</StatusPill>}{r.status !== "active" && <StatusPill tone="neutral">Inactive</StatusPill>}</div> },
                ]} />
            </Panel>
            <Panel title="In transit" description="Dispatched from one tank and not yet fully received at another." action={<Link to="/inventory/transfers" className="text-sm font-semibold text-gold-deep hover:underline">Transfers</Link>}>
              <DataTable rows={d.in_transit} rowKey={(r) => r.product_code} empty="Nothing is in transit." minWidth={420}
                columns={[
                  { header: "Product", cell: (r) => `${r.product_code} ${r.product_name}` },
                  { header: "Transfers", align: "right", cell: (r) => r.transfers },
                  { header: "Litres in transit", align: "right", cell: (r) => formatQuantity(r.litres) },
                ]} />
            </Panel>
          </div>
        )}
      </Loadable>
    </div>
  );
}
