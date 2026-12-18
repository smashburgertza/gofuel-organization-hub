import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ClipboardCheck, PlayCircle } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { opsDashboardQuery, resolveRange, validateRange } from "@/lib/ops";
import { formatCount, formatDate, formatDateTime, formatMoney, formatQuantity, isNegative } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, PageHeader, Panel } from "@/components/app/page";
import { Connectivity, DataTable, Loadable, Notice, RangeInputs, Stat } from "@/components/app/ops";
import { GapStats } from "@/components/app/stock-gap";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/operations/")({
  validateSearch: validateRange,
  head: () => pageHead("Operations Dashboard", "Litres, expected sales, discrepancies and reporting status from submitted shift reports."),
  component: OperationsDashboard,
});

function OperationsDashboard() {
  const ws = useWorkspace();
  const navigate = Route.useNavigate();
  const { from, to } = resolveRange(Route.useSearch());
  const allowed = ["operations.view", "inventory.view", "sales.view", "cash.view", "assurance.view"].some((p) => ws.canAnywhere(p));
  const query = useQuery({ ...opsDashboardQuery(ws.org.id, from, to, ws.entityId, ws.stationId), enabled: allowed });
  const cur = ws.org.currency;
  const canOpen = ws.canAnywhere("operations.create");

  return (
    <div>
      <PageHeader section="Fuel Operations" title="Operations Dashboard"
        description="Calculated in the database from submitted and approved shift reports for the stations you can see."
        actions={<><Connectivity /><RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />
          {canOpen && <Button asChild><Link to="/operations/open-shift"><PlayCircle /> Open shift</Link></Button>}</>} />
      {!allowed ? <EmptyState title="Operations are not part of your role" description="Ask an organization owner for a role that includes viewing station operations." /> : (
        <Loadable query={query} height="h-96">
          {(d) => (
            <div className="space-y-4">
              <Notice>{d.basis}{ws.org.isDemo ? " The demonstration scenario is fictional." : ""}</Notice>
              {(!d.can.sales || !d.can.cash || !d.can.operations) && (
                <Notice>Your role shows {[d.can.operations ? "litres and fuel stock" : null, d.can.sales ? "sales" : null, d.can.cash ? "cash" : null].filter(Boolean).join(", ") || "reporting status only"}. {[!d.can.operations ? "Litres and fuel stock" : null, !d.can.sales ? "Sales and payment types" : null, !d.can.cash ? "Cash counts and deposits" : null].filter(Boolean).join(", ")} are not part of your role and are left out.</Notice>
              )}
              <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
                {d.can.operations && <Stat label="Saleable litres" value={`${formatQuantity(d.totals.saleable_litres)} L`} note={`Gross ${formatQuantity(d.totals.gross_litres)} L, non-sale ${formatQuantity(d.totals.non_sale_litres)} L`} />}
                {d.can.sales && <Stat label="Expected operational sales" value={formatMoney(d.totals.expected_sales, cur)} note={`Declared ${formatMoney(d.totals.declared_sales, cur)}`} />}
                {d.can.sales && <Stat label="Sales allocation gap" value={formatMoney(d.totals.sales_gap, cur)} {...(isNegative(d.totals.sales_gap) ? { tone: "danger" as const } : {})} note={`Declared minus expected. Under ${formatMoney(d.totals.sales_gap_under, cur)}, over ${formatMoney(d.totals.sales_gap_over, cur)}`} />}
                {d.can.cash && <Stat label="Cash variance" value={formatMoney(d.totals.cash_variance, cur)} {...(isNegative(d.totals.cash_variance) ? { tone: "danger" as const } : {})} note={`Counted minus expected. Short ${formatMoney(d.totals.cash_shortage, cur)}, over ${formatMoney(d.totals.cash_surplus, cur)}`} />}
                <Stat label="Reports in these figures" value={formatCount(d.totals.reports_in_figures)} note={d.totals.last_submitted_at ? `Latest submitted ${formatDateTime(d.totals.last_submitted_at, ws.org.timezone)}` : "No report submitted in this period"} />
                <Stat label="Discrepancy cases not closed" value={formatCount(d.cases.open)} note={`${d.cases.critical} critical, ${d.cases.overdue} past their response time, ${d.cases.awaiting_closure} corrected and awaiting independent closure, ${d.cases.reopened} reopened`} {...(d.cases.critical > 0 ? { tone: "danger" as const } : {})} />
                <Stat label="Approved, awaiting accounting" value={formatCount(d.awaiting_accounting)} note="Not posted to the ledger" />
              </div>

              {d.stock_gap && (
                <Panel title="Fuel stock gap" description="Physical stock minus book stock, per tank. A gap is a balance carried from reading to reading, so the same gap is counted once however many shifts report it."
                  action={<Link to="/inventory/variance" search={{ from, to }} className="text-sm font-semibold text-gold-deep hover:underline">Tank by tank</Link>}>
                  <GapStats g={d.stock_gap} timeZone={ws.org.timezone} />
                  <p className="mt-3 text-xs text-muted-foreground">Readings are entered by station staff. A gap is a difference to explain (readings, calibration, deliveries, timing, temperature); it is not a finding of loss or theft.</p>
                </Panel>
              )}

              <div className="grid gap-4 lg:grid-cols-3">
                <Panel title="Work to do" className="lg:col-span-1">
                  <ul className="space-y-2 text-sm">
                    <Task n={d.shifts.open} label="shifts open or closing" to="/operations/close-shift" />
                    <Task n={d.shifts.correction_requested} label="reports sent back for correction" to="/operations/close-shift" />
                    <Task n={d.shifts.submitted} label="reports waiting for review" to="/operations/shifts" />
                    <Task n={d.shifts.needs_rereconciliation} label="reports to reconcile again" to="/operations/reconciliation" />
                    <Task n={d.cases.open} label="discrepancy cases not closed" to="/assurance/cases" />
                    <li className="flex justify-between text-muted-foreground"><span>Late reports in this period</span><span className="tabular-nums">{d.shifts.late}</span></li>
                  </ul>
                </Panel>
                <Panel title="By product" className="lg:col-span-2">
                  <DataTable rows={d.products} rowKey={(r) => r.product_id} empty="No submitted reports in this period." minWidth={520}
                    columns={[
                      { header: "Product", cell: (r) => <span className="font-medium">{r.name}</span> },
                      { header: "Gross L", align: "right", cell: (r) => formatQuantity(r.gross_litres) },
                      { header: "Non-sale L", align: "right", cell: (r) => formatQuantity(r.non_sale_litres) },
                      { header: "Saleable L", align: "right", cell: (r) => formatQuantity(r.saleable_litres) },
                      ...(d.can.sales ? [{ header: "Expected sales", align: "right" as const, cell: (r: { expected_sales: string | null }) => formatMoney(r.expected_sales, cur) }] : []),
                    ]} />
                </Panel>
              </div>

              <Panel title="By station" description="Open a station's reports from Shift History.">
                <DataTable rows={d.stations} rowKey={(r) => r.station_id} empty="No stations in this view." minWidth={1040}
                  columns={[
                    { header: "Station", cell: (r) => <span className="font-medium">{r.code} – {r.name}</span> },
                    { header: "Reports", align: "right", cell: (r) => r.reports },
                    { header: "Saleable L", align: "right", cell: (r) => (r.can.operations ? formatQuantity(r.saleable_litres) : NA) },
                    { header: "Expected sales", align: "right", cell: (r) => (r.can.sales ? formatMoney(r.expected_sales, cur) : NA) },
                    { header: "Sales gap", align: "right", cell: (r) => (r.can.sales ? formatMoney(r.sales_gap, cur) : NA) },
                    { header: "Cash variance", align: "right", cell: (r) => (r.can.cash ? formatMoney(r.cash_variance, cur) : NA) },
                    { header: "Stock short now L", align: "right", cell: (r) => (r.stock_gap ? <span className={isNegative(r.stock_gap.outstanding_shortage_litres) ? "font-semibold text-destructive" : ""}>{formatQuantity(r.stock_gap.outstanding_shortage_litres)}</span> : NA) },
                    { header: "Stock over now L", align: "right", cell: (r) => (r.stock_gap ? formatQuantity(r.stock_gap.outstanding_surplus_litres) : NA) },
                    { header: "Open / review / cases", align: "right", cell: (r) => `${r.open_shifts} / ${r.awaiting_review} / ${r.open_cases}` },
                    { header: "Last report", cell: (r) => (r.last_submitted_at ? formatDateTime(r.last_submitted_at, ws.org.timezone) : "None in period") },
                  ]} />
              </Panel>

              <Panel title="By business date">
                <DataTable rows={d.daily} rowKey={(r) => r.date} empty="No submitted reports in this period." minWidth={420}
                  columns={[
                    { header: "Business date", cell: (r) => formatDate(r.date) },
                    { header: "Reports", align: "right", cell: (r) => r.reports },
                    { header: "Saleable L", align: "right", cell: (r) => (d.can.operations ? formatQuantity(r.saleable_litres) : NA) },
                    ...(d.can.sales ? [{ header: "Expected sales", align: "right" as const, cell: (r: { expected_sales: string | null }) => formatMoney(r.expected_sales, cur) }] : []),
                  ]} />
              </Panel>
            </div>
          )}
        </Loadable>
      )}
    </div>
  );
}

const NA = <span className="text-xs font-normal text-muted-foreground">Not part of your role</span>;

function Task({ n, label, to }: { n: number; label: string; to: "/operations/close-shift" | "/operations/shifts" | "/operations/reconciliation" | "/assurance/cases" }) {
  return (
    <li>
      <Link to={to} className="flex items-center justify-between gap-2 rounded-md border px-3 py-2 hover:border-gold">
        <span className="flex items-center gap-2"><ClipboardCheck className="size-4 text-gold-deep" /> {label}</span>
        <span className={n > 0 ? "font-bold tabular-nums" : "tabular-nums text-muted-foreground"}>{n}</span>
      </Link>
    </li>
  );
}
