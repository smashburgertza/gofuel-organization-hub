import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ChevronRight } from "lucide-react";

import { rpc } from "@/lib/ops";
import { formatDate, formatDateTime, formatMoney, formatQuantity } from "@/lib/format";
import { useWorkspace } from "@/lib/workspace";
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
  const station = (id: string) => ws.stations.find((s) => s.id === id)?.code ?? "—";
  const cur = ws.org.currency;
  return (
    <Loadable query={query}>
      {(rows) => (
        <DataTable rows={rows} rowKey={(r) => r.id} empty={empty} minWidth={900}
          columns={[
            { header: "Business date", cell: (r) => <span className="font-medium">{formatDate(r.business_date)}</span> },
            { header: "Station", cell: (r) => station(r.station_id) },
            { header: "Shift", cell: (r) => <>{r.name}<div className="text-xs text-muted-foreground">Opened {formatDateTime(r.opened_at, ws.org.timezone)}{r.report_version > 1 ? ` · version ${r.report_version}` : ""}</div></> },
            { header: "Report", cell: (r) => <div className="flex flex-wrap gap-1"><ShiftStatus status={r.status} />{r.is_late && <StatusPill tone="warning">Late</StatusPill>}{r.needs_rereconciliation && <StatusPill tone="danger">Reconcile again</StatusPill>}</div> },
            { header: "Reconciliation", cell: (r) => <><ReconStatus status={r.overall_status} />{r.redacted && (r.redacted.sales || r.redacted.cash) && <div className="mt-0.5 text-xs text-muted-foreground">Fuel stock only</div>}</> },
            { header: "Saleable L", align: "right", cell: (r) => (r.totals ? formatQuantity(r.totals["saleable_litres"]) : "—") },
            { header: "Expected sales", align: "right", cell: (r) => (r.totals?.["expected_sales"] != null ? formatMoney(r.totals["expected_sales"], cur) : r.redacted?.sales ? <span className="text-xs text-muted-foreground">Not part of your role</span> : "—") },
            { header: "", align: "right", cell: (r) => <Link to="/operations/shifts/$shiftId" params={{ shiftId: r.id }} className="inline-flex items-center gap-0.5 text-sm font-semibold text-gold-deep hover:underline">{action} <ChevronRight className="size-4" /></Link> },
          ]} />
      )}
    </Loadable>
  );
}
