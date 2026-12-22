import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ChevronRight } from "lucide-react";

import { rpc } from "@/lib/ops";
import { formatDate, formatDateTime, formatMoney, formatQuantity } from "@/lib/format";
import { useWorkspace } from "@/lib/workspace";
import { useLanguage } from "@/lib/language-context";
import { DataTable, Loadable, ReconStatus, ShiftStatus } from "@/components/app/ops";
import { StatusPill } from "@/components/app/page";

export interface ShiftListRow {
  id: string; station_id: string; business_date: string; name: string; status: string; opened_at: string; submitted_at: string | null;
  is_late: boolean; needs_rereconciliation: boolean; report_version: number; run_version: number | null;
  /** Status and totals of the current reconciliation, with sales and cash figures left out for people who may not see them. */
  overall_status: string | null; totals: Record<string, string> | null; redacted: { sales: boolean; cash: boolean } | null;
}

export function useShifts(opts: { from?: string; to?: string; statuses?: string[]; limit?: number }) {
  const ws = useWorkspace();
  return useQuery({
    queryKey: ["ops", "shifts", ws.org.id, ws.entityId, ws.stationId, opts.from ?? null, opts.to ?? null, opts.statuses ?? null, opts.limit ?? null],
    queryFn: () => rpc<ShiftListRow[]>("shift_list", {
      _org: ws.org.id, _from: opts.from ?? null, _to: opts.to ?? null, _statuses: opts.statuses ?? null,
      ...(ws.entityId && !ws.stationId ? { _entity: ws.entityId } : {}), ...(ws.stationId ? { _station: ws.stationId } : {}), _limit: opts.limit ?? 200,
    }),
  });
}

export function ShiftTable({ query, empty, action = "Open" }: { query: ReturnType<typeof useShifts>; empty: string; action?: string }) {
  const ws = useWorkspace();
  const { t } = useLanguage();
  const actionText = action === "Continue" ? t("continueShift") : action === "Open" ? t("open") : action;
  const station = (id: string) => ws.stations.find((s) => s.id === id)?.code ?? "—";
  const cur = ws.org.currency;
  return (
    <Loadable query={query}>
      {(rows) => (
        <>
          <div className="space-y-3 md:hidden">
            {rows.length === 0 ? <p className="py-6 text-center text-sm text-muted-foreground">{empty}</p> : rows.map((r) => (
              <article key={r.id} className="space-y-3 rounded-lg border bg-card p-3">
                <div className="flex items-start justify-between gap-2">
                  <div className="min-w-0">
                    <p className="text-xs text-muted-foreground">{station(r.station_id)} · {formatDate(r.business_date)}</p>
                    <h3 className="break-words font-semibold">{r.name}</h3>
                    <p className="text-xs text-muted-foreground">{formatDateTime(r.opened_at, ws.org.timezone)}{r.report_version > 1 ? ` · v${r.report_version}` : ""}</p>
                  </div>
                  <ShiftStatus status={r.status} />
                </div>
                <div className="flex flex-wrap items-center gap-1">
                  <ReconStatus status={r.overall_status} />
                  {r.is_late && <StatusPill tone="warning">{t("late")}</StatusPill>}
                  {r.needs_rereconciliation && <StatusPill tone="danger">{t("reconcile")}</StatusPill>}
                </div>
                <dl className="grid grid-cols-2 gap-2 text-sm">
                  {r.totals?.["saleable_litres"] != null && <div><dt className="text-xs text-muted-foreground">{t("litres")}</dt><dd className="font-medium tabular-nums">{formatQuantity(r.totals["saleable_litres"])} L</dd></div>}
                  {r.totals?.["expected_sales"] != null && <div><dt className="text-xs text-muted-foreground">{t("sales")}</dt><dd className="break-words font-medium tabular-nums">{formatMoney(r.totals["expected_sales"], cur)}</dd></div>}
                </dl>
                <Link to="/operations/shifts/$shiftId" params={{ shiftId: r.id }} className="flex min-h-12 items-center justify-center gap-1 rounded-md bg-primary px-3 text-sm font-semibold text-primary-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring">{actionText}<ChevronRight className="size-4" /></Link>
              </article>
            ))}
          </div>
          <div className="hidden md:block">
        <DataTable rows={rows} rowKey={(r) => r.id} empty={empty} minWidth={900}
          columns={[
            { header: "Business date", cell: (r) => <span className="font-medium">{formatDate(r.business_date)}</span> },
            { header: "Station", cell: (r) => station(r.station_id) },
            { header: "Shift", cell: (r) => <>{r.name}<div className="text-xs text-muted-foreground">Opened {formatDateTime(r.opened_at, ws.org.timezone)}{r.report_version > 1 ? ` · version ${r.report_version}` : ""}</div></> },
            { header: "Report", cell: (r) => <div className="flex flex-wrap gap-1"><ShiftStatus status={r.status} />{r.is_late && <StatusPill tone="warning">Late</StatusPill>}{r.needs_rereconciliation && <StatusPill tone="danger">Reconcile again</StatusPill>}</div> },
            { header: "Reconciliation", cell: (r) => <><ReconStatus status={r.overall_status} />{r.redacted && (r.redacted.sales || r.redacted.cash) && <div className="mt-0.5 text-xs text-muted-foreground">Fuel stock only</div>}</> },
            { header: "Saleable L", align: "right", cell: (r) => (r.totals ? formatQuantity(r.totals["saleable_litres"]) : "—") },
            { header: "Expected sales", align: "right", cell: (r) => (r.totals?.["expected_sales"] != null ? formatMoney(r.totals["expected_sales"], cur) : r.redacted?.sales ? <span className="text-xs text-muted-foreground">Not part of your role</span> : "—") },
            { header: "", align: "right", cell: (r) => <Link to="/operations/shifts/$shiftId" params={{ shiftId: r.id }} className="inline-flex items-center gap-0.5 text-sm font-semibold text-gold-deep hover:underline">{actionText} <ChevronRight className="size-4" /></Link> },
          ]} />
          </div>
        </>
      )}
    </Loadable>
  );
}
