import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { opsDashboardQuery, resolveRange, validateRange } from "@/lib/ops";
import { formatDateTime, formatMoney, formatQuantity, isNegative } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { cn } from "@/lib/utils";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, Loadable, Notice, RangeInputs } from "@/components/app/ops";

export const Route = createFileRoute("/_authenticated/_app/stations/performance")({
  validateSearch: validateRange,
  head: () => pageHead("Station Performance", "Operational results by station: litres, expected sales, gaps, reporting and open cases."),
  component: StationPerformance,
});

function StationPerformance() {
  const ws = useWorkspace();
  const navigate = Route.useNavigate();
  const { from, to } = resolveRange(Route.useSearch());
  const query = useQuery(opsDashboardQuery(ws.org.id, from, to, ws.entityId, ws.stationId));
  const cur = ws.org.currency;
  const red = (v: string | null | undefined) => cn(isNegative(v) && "text-destructive");
  const na = <span className="text-xs text-muted-foreground">Not part of your role</span>;
  return (
    <div>
      <PageHeader section="Stations" title="Station Performance" description="Operational figures from handed-in shift reports. Profit by station from the financial ledger is on the Executive and Finance dashboards."
        actions={<RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />} />
      <Loadable query={query} height="h-96">
        {(d) => (
          <div className="space-y-4">
            <Notice>{d.basis}</Notice>
            <Panel title="By station" description="Choose a station to see its shifts. Stock figures are balances per tank at the latest usable reading: short and over are shown apart, and the change in the period is worse / better.">
              <DataTable rows={d.stations} rowKey={(r) => r.station_id} empty="No stations in scope." minWidth={1420}
                columns={[
                  { header: "Station", cell: (r) => <button type="button" className="text-left font-semibold text-gold-deep hover:underline" onClick={() => { ws.setStationId(r.station_id); void navigate({ to: "/operations/shifts", search: { from, to } }); }}>{r.code} – {r.name}</button> },
                  { header: "Reports", align: "right", cell: (r) => r.reports },
                  { header: "Saleable L", align: "right", cell: (r) => (r.can.operations ? formatQuantity(r.saleable_litres) : na) },
                  { header: "Expected sales", align: "right", cell: (r) => (r.can.sales ? formatMoney(r.expected_sales, cur) : na) },
                  { header: "Sales gap", align: "right", cell: (r) => (r.can.sales ? <span className={red(r.sales_gap)}>{formatMoney(r.sales_gap, cur)}</span> : na) },
                  { header: "Cash variance", align: "right", cell: (r) => (r.can.cash ? <span className={red(r.cash_variance)}>{formatMoney(r.cash_variance, cur)}</span> : na) },
                  { header: "Stock short now L", align: "right", cell: (r) => (r.stock_gap ? <span className={red(r.stock_gap.outstanding_shortage_litres)}>{formatQuantity(r.stock_gap.outstanding_shortage_litres)}</span> : na) },
                  { header: "Stock over now L", align: "right", cell: (r) => (r.stock_gap ? formatQuantity(r.stock_gap.outstanding_surplus_litres) : na) },
                  { header: "Stock change in period L", align: "right", cell: (r) => (r.stock_gap ? <><span className={red(r.stock_gap.net_change_worse_litres)}>{formatQuantity(r.stock_gap.net_change_worse_litres)}</span> / {formatQuantity(r.stock_gap.net_change_better_litres)}{r.stock_gap.tanks_change_unknown > 0 ? <div className="text-xs text-muted-foreground">not known for {r.stock_gap.tanks_change_unknown} tanks</div> : null}</> : na) },
                  { header: "Open shifts", align: "right", cell: (r) => r.open_shifts },
                  { header: "Awaiting review", align: "right", cell: (r) => r.awaiting_review },
                  { header: "Open cases", align: "right", cell: (r) => (r.open_cases > 0 ? <Link to="/assurance/cases" className="font-semibold text-gold-deep hover:underline">{r.open_cases}</Link> : 0) },
                  { header: "Last report", cell: (r) => (r.last_submitted_at ? formatDateTime(r.last_submitted_at, ws.org.timezone) : "None in this period") },
                ]} />
            </Panel>
            <Panel title="By nozzle">
              <DataTable rows={d.nozzles} rowKey={(r) => r.nozzle_id} empty="No handed-in shift reports in this period." minWidth={640}
                columns={[
                  { header: "Nozzle", cell: (r) => <span className="font-medium">{r.station_code} {r.pump_code}/{r.code} <span className="text-muted-foreground">{r.product_code}</span></span> },
                  { header: "Reports", align: "right", cell: (r) => r.reports },
                  { header: "Gross L", align: "right", cell: (r) => formatQuantity(r.gross_litres) },
                  { header: "Saleable L", align: "right", cell: (r) => formatQuantity(r.saleable_litres) },
                  { header: "Expected sales", align: "right", cell: (r) => (r.expected_sales != null ? formatMoney(r.expected_sales, cur) : na) },
                ]} />
            </Panel>
          </div>
        )}
      </Loadable>
    </div>
  );
}
