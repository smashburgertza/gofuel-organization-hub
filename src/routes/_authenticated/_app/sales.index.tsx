import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { opsDashboardQuery, resolveRange, validateRange } from "@/lib/ops";
import { formatCount, formatDate, formatMoney, formatQuantity, isNegative } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, PageHeader, Panel } from "@/components/app/page";
import { DataTable, Loadable, Notice, RangeInputs, Stat } from "@/components/app/ops";

export const Route = createFileRoute("/_authenticated/_app/sales/")({
  validateSearch: validateRange,
  head: () => pageHead("Sales Dashboard", "Operational fuel sales from meters and prices, by product, nozzle, station and day."),
  component: SalesDashboard,
});

function SalesDashboard() {
  const ws = useWorkspace();
  const navigate = Route.useNavigate();
  const { from, to } = resolveRange(Route.useSearch());
  const query = useQuery(opsDashboardQuery(ws.org.id, from, to, ws.entityId, ws.stationId));
  const cur = ws.org.currency;
  return (
    <div>
      <PageHeader section="Sales" title="Sales Dashboard" description="Fuel sales expected from meter readings: saleable litres multiplied by the price in effect when they were dispensed."
        actions={<RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />} />
      <Loadable query={query} height="h-96">
        {(d) => (!d.can.sales ? <EmptyState title="Sales figures are not part of your role" description="Your role shows readings and fuel stock. Sales, payment types and cash are shown to cashiers, managers, accountants and auditors." /> : (
          <div className="space-y-4">
            <Notice>These are operational figures from {formatCount(d.totals.reports_in_figures)} handed-in shift report(s). They are not revenue in the financial ledger: accounting entries for fuel sales are created in Phase 3. A fiscal total is compared with them and never added to them.</Notice>
            <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
              <Stat label="Saleable litres" value={`${formatQuantity(d.totals.saleable_litres)} L`} note={`Gross ${formatQuantity(d.totals.gross_litres)} L`} />
              <Stat label="Non-sale litres" value={`${formatQuantity(d.totals.non_sale_litres)} L`} note="Tests, internal use, other authorized" />
              <Stat label="Expected sales" value={formatMoney(d.totals.expected_sales, cur)} />
              <Stat label="Declared by payment type" value={formatMoney(d.totals.declared_sales, cur)} note={`Gap ${formatMoney(d.totals.sales_gap, cur)}`} {...(isNegative(d.totals.sales_gap) ? { tone: "danger" as const } : {})} />
            </div>
            <Panel title="Fuel sales by product">
              <DataTable rows={d.products} rowKey={(r) => r.product_id} empty="No handed-in shift reports in this period." minWidth={640}
                columns={[
                  { header: "Product", cell: (r) => <span className="font-medium">{r.code} <span className="text-muted-foreground">{r.name}</span></span> },
                  { header: "Gross L", align: "right", cell: (r) => formatQuantity(r.gross_litres) },
                  { header: "Non-sale L", align: "right", cell: (r) => formatQuantity(r.non_sale_litres) },
                  { header: "Saleable L", align: "right", cell: (r) => formatQuantity(r.saleable_litres) },
                  { header: "Expected sales", align: "right", cell: (r) => formatMoney(r.expected_sales, cur) },
                ]} />
            </Panel>
            <Panel title="By nozzle">
              <DataTable rows={d.nozzles} rowKey={(r) => r.nozzle_id} empty="No handed-in shift reports in this period." minWidth={640}
                columns={[
                  { header: "Nozzle", cell: (r) => <span className="font-medium">{r.station_code} {r.pump_code}/{r.code} <span className="text-muted-foreground">{r.product_code}</span></span> },
                  { header: "Reports", align: "right", cell: (r) => r.reports },
                  { header: "Gross L", align: "right", cell: (r) => formatQuantity(r.gross_litres) },
                  { header: "Saleable L", align: "right", cell: (r) => formatQuantity(r.saleable_litres) },
                  { header: "Expected sales", align: "right", cell: (r) => formatMoney(r.expected_sales, cur) },
                ]} />
            </Panel>
            <Panel title="By business date">
              <DataTable rows={d.daily} rowKey={(r) => r.date} empty="No handed-in shift reports in this period." minWidth={480}
                columns={[
                  { header: "Business date", cell: (r) => formatDate(r.date) },
                  { header: "Reports", align: "right", cell: (r) => r.reports },
                  { header: "Saleable L", align: "right", cell: (r) => formatQuantity(r.saleable_litres) },
                  { header: "Expected sales", align: "right", cell: (r) => formatMoney(r.expected_sales, cur) },
                ]} />
            </Panel>
          </div>
        ))}
      </Loadable>
    </div>
  );
}
