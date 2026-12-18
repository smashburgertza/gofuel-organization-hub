import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { RefreshCw } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { rpc, type GapTotals } from "@/lib/ops";
import { businessToday, isIsoDate } from "@/lib/dates";
import { formatDate, formatDateTime, formatMoney, formatQuantity, isNegative } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, Loadable, Notice, Stat, StationChooser, useAct, usePeople, useStation } from "@/components/app/ops";
import { ShiftTable, useShifts } from "@/components/app/shift-table";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";

export const Route = createFileRoute("/_authenticated/_app/operations/daily-closing")({
  validateSearch: (s: Record<string, unknown>): { date?: string } => (isIsoDate(s["date"]) ? { date: s["date"] } : {}),
  head: () => pageHead("Daily Closing", "The daily station report: every handed-in shift of a business date counted once."),
  component: DailyClosing,
});

interface Report {
  id: string; business_date: string; status: string; shift_count: number; approved_shift_count: number; late_shift_count: number;
  missing: { kind: string; name: string; status?: string }[]; totals: Record<string, string | null> & { stock_gap?: GapTotals }; generated_at: string; approved_by: string | null; approved_at: string | null;
  version: number; source_runs: { shift_id: string; name: string; report_version: number; run_version: number }[]; redacted: { sales: boolean; cash: boolean };
}
const MISSING: Record<string, (name: string) => string> = {
  no_report: (n) => `${n} shift has no report`,
  not_submitted: (n) => `${n} shift is not submitted`,
  needs_rereconciliation: (n) => `${n} shift must be reconciled again`,
};

function DailyClosing() {
  const ws = useWorkspace();
  const station = useStation();
  const who = usePeople();
  const navigate = Route.useNavigate();
  const date = Route.useSearch().date ?? businessToday(new Date(), ws.org.timezone);
  const shifts = useShifts({ from: date, to: date });
  const report = useQuery({
    queryKey: ["ops", "daily-report", station?.id, date], enabled: !!station,
    queryFn: async () => (await rpc<Report[]>("daily_report_list", { _station: station!.id, _date: date, _limit: 1 }))[0] ?? null,
  });
  const recent = useQuery({
    queryKey: ["ops", "daily-reports", station?.id], enabled: !!station,
    queryFn: () => rpc<Report[]>("daily_report_list", { _station: station!.id, _date: null, _limit: 14 }),
  });
  const refresh = useAct(() => rpc("daily_report_refresh", { _station: station!.id, _date: date }), "Daily report brought up to date");
  const approve = useAct(() => rpc("daily_report_approve", { _station: station!.id, _date: date }), "Daily report approved and its shifts locked");
  const scope = station ? { entityId: station.legal_entity_id, stationId: station.id } : {};
  const cur = ws.org.currency;

  return (
    <div>
      <PageHeader section="Fuel Operations" title="Daily Closing" description={station ? `${station.code} – ${station.name}` : "The daily report of one station."}
        actions={<Input type="date" value={date} max={businessToday(new Date(), ws.org.timezone)} aria-label="Business date" className="h-9 w-[160px] bg-card"
          onChange={(e) => e.target.value && void navigate({ search: { date: e.target.value } })} />} />
      {!station ? <StationChooser /> : (
        <div className="space-y-4">
          <Panel title={`Daily report for ${formatDate(date)}`} description="Totals come from the current reconciliation of each handed-in shift, so a corrected shift is never counted twice."
            action={<div className="flex gap-2">
              {(ws.can("operations.submit", scope) || ws.can("operations.approve", scope)) && report.data?.status !== "approved" && <Button variant="outline" size="sm" disabled={refresh.isPending} onClick={() => refresh.mutate(undefined)}><RefreshCw /> Bring up to date</Button>}
              {ws.can("operations.approve", scope) && report.data && report.data.status !== "approved" && <Button size="sm" disabled={approve.isPending} onClick={() => approve.mutate(undefined)}>Approve day</Button>}
            </div>}>
            <Loadable query={report}>
              {(r) => (!r ? <p className="py-6 text-center text-sm text-muted-foreground">No daily report has been prepared for this date. It is prepared from the shifts below.</p> : (
                <div className="space-y-3">
                  <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
                    <StatusPill tone={r.status === "approved" ? "success" : "warning"}>{r.status === "approved" ? "Approved and locked" : "Open"}</StatusPill>
                    <span>{r.approved_shift_count} of {r.shift_count} shifts approved{r.late_shift_count > 0 ? ` · ${r.late_shift_count} late` : ""}</span>
                    <span>Version {r.version}, data as of {formatDateTime(r.generated_at, ws.org.timezone)}</span>
                    {r.approved_at && <span>Approved {formatDateTime(r.approved_at, ws.org.timezone)} by {who(r.approved_by)}</span>}
                  </div>
                  {r.missing.length > 0 && <Notice tone="warning"><b>Missing:</b> {r.missing.map((m) => (MISSING[m.kind] ?? MISSING["not_submitted"]!)(m.name)).join("; ")}.</Notice>}
                  {r.status === "approved" && <Notice>This day is closed. No shift can be opened, changed or reconciled again in it, and nothing can be dated in it. A late correction needs a separately authorised correction with a reason, a new version and a new approval; that controlled correction is not available yet, so late changes are refused.</Notice>}
                  {(r.redacted.sales || r.redacted.cash) && <Notice>{r.redacted.sales && r.redacted.cash ? "Sales and cash figures" : r.redacted.sales ? "Sales figures" : "Cash figures"} of this report are not part of your role and are left out.</Notice>}
                  <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
                    <Stat label="Saleable litres" value={`${formatQuantity(r.totals["saleable_litres"])} L`} note={`Gross ${formatQuantity(r.totals["gross_litres"])} L`} />
                    {!r.redacted.sales && <Stat label="Expected sales" value={formatMoney(r.totals["expected_sales"], cur)} note={`Declared ${formatMoney(r.totals["declared_sales"], cur)}`} />}
                    {!r.redacted.sales && <Stat label="Sales allocation gap" value={formatMoney(r.totals["sales_gap"], cur)} {...(isNegative(r.totals["sales_gap"]) ? { tone: "danger" as const } : {})} />}
                    {!r.redacted.cash && <Stat label="Cash variance" value={formatMoney(r.totals["cash_variance"], cur)} {...(isNegative(r.totals["cash_variance"]) ? { tone: "danger" as const } : {})} />}
                    {!(r.redacted.sales && r.redacted.cash) && <Stat label="Cash sales" value={formatMoney(r.totals["cash_sales"], cur)} />}
                    {!r.redacted.sales && <Stat label="Electronic sales" value={formatMoney(r.totals["electronic_sales"], cur)} note="Awaiting independent verification" />}
                    {!r.redacted.sales && <Stat label="Credit sales" value={formatMoney(r.totals["credit_sales"], cur)} />}
                    {!r.redacted.cash && <Stat label="Cash deposited" value={formatMoney(r.totals["cash_deposits"], cur)} note={`Cash expenses ${formatMoney(r.totals["cash_expenses"], cur)}`} />}
                    {r.totals.stock_gap && <Stat label="Stock short at end of day" value={`${formatQuantity(r.totals.stock_gap.outstanding_shortage_litres)} L`} {...(isNegative(r.totals.stock_gap.outstanding_shortage_litres) ? { tone: "danger" as const } : {})}
                      note={`Over ${formatQuantity(r.totals.stock_gap.outstanding_surplus_litres)} L. A balance per tank at its last usable reading, not a sum of the shifts`} />}
                  </div>
                  {r.source_runs.length > 0 && <p className="text-xs text-muted-foreground">Built from: {r.source_runs.map((x) => `${x.name} (report version ${x.report_version}, reconciliation ${x.run_version})`).join("; ")}.</p>}
                  <Notice>Operational figures. Approval here locks the day's shift reports; nothing is posted to the financial ledger until accounting is built in Phase 3.</Notice>
                </div>
              ))}
            </Loadable>
          </Panel>
          <Panel title="Shifts of this business date"><ShiftTable query={shifts} empty="No shifts were opened for this business date." /></Panel>
          <Panel title="Recent daily reports">
            <Loadable query={recent}>
              {(rows) => (
                <DataTable rows={rows} rowKey={(r) => r.id} empty="No daily reports yet." minWidth={640}
                  columns={[
                    { header: "Business date", cell: (r) => <Link to="/operations/daily-closing" search={{ date: r.business_date }} className="font-medium text-gold-deep hover:underline">{formatDate(r.business_date)}</Link> },
                    { header: "Status", cell: (r) => <StatusPill tone={r.status === "approved" ? "success" : "warning"}>{r.status === "approved" ? "Approved" : "Open"}</StatusPill> },
                    { header: "Shifts", align: "right", cell: (r) => `${r.approved_shift_count}/${r.shift_count}` },
                    { header: "Missing", align: "right", cell: (r) => r.missing.length },
                    { header: "Saleable L", align: "right", cell: (r) => formatQuantity(r.totals["saleable_litres"]) },
                    { header: "Expected sales", align: "right", cell: (r) => (r.redacted.sales ? <span className="text-xs text-muted-foreground">Not part of your role</span> : formatMoney(r.totals["expected_sales"], cur)) },
                    { header: "Cash variance", align: "right", cell: (r) => (r.redacted.cash ? <span className="text-xs text-muted-foreground">Not part of your role</span> : formatMoney(r.totals["cash_variance"], cur)) },
                  ]} />
              )}
            </Loadable>
          </Panel>
        </div>
      )}
    </div>
  );
}
