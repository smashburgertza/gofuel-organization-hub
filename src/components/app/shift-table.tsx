import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ChevronRight } from "lucide-react";

import { db, list } from "@/lib/ops";
import { formatDate, formatDateTime, formatMoney, formatQuantity } from "@/lib/format";
import { useWorkspace } from "@/lib/workspace";
import { DataTable, Loadable, ReconStatus, ShiftStatus, stationScope } from "@/components/app/ops";
import { StatusPill } from "@/components/app/page";

export interface ShiftListRow {
  id: string; station_id: string; business_date: string; name: string; status: string; opened_at: string; submitted_at: string | null;
  is_late: boolean; needs_rereconciliation: boolean; report_version: number;
  reconciliation_runs: { overall_status: string; is_current: boolean; run_version: number; totals: Record<string, string> | null }[];
}

export function useShifts(opts: { from?: string; to?: string; statuses?: string[]; limit?: number }) {
  const ws = useWorkspace();
  const ids = stationScope(ws);
  return useQuery({
    queryKey: ["ops", "shifts", ids, opts.from ?? null, opts.to ?? null, opts.statuses ?? null],
    enabled: ids.length > 0,
    queryFn: () => {
      let q = db.from("shifts")
        .select("id, station_id, business_date, name, status, opened_at, submitted_at, is_late, needs_rereconciliation, report_version, reconciliation_runs(overall_status, is_current, run_version, totals:result->totals)")
        .in("station_id", ids);
      if (opts.from) q = q.gte("business_date", opts.from);
      if (opts.to) q = q.lte("business_date", opts.to);
      if (opts.statuses) q = q.in("status", opts.statuses);
      return list<ShiftListRow>(q.order("business_date", { ascending: false }).order("opened_at", { ascending: false }).limit(opts.limit ?? 200));
    },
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
            { header: "Reconciliation", cell: (r) => <ReconStatus status={r.reconciliation_runs.find((x) => x.is_current)?.overall_status} /> },
            { header: "Saleable L", align: "right", cell: (r) => { const t = r.reconciliation_runs.find((x) => x.is_current)?.totals; return t ? formatQuantity(t["saleable_litres"]) : "—"; } },
            { header: "Expected sales", align: "right", cell: (r) => { const t = r.reconciliation_runs.find((x) => x.is_current)?.totals; return t ? formatMoney(t["expected_sales"], cur) : "—"; } },
            { header: "", align: "right", cell: (r) => <Link to="/operations/shifts/$shiftId" params={{ shiftId: r.id }} className="inline-flex items-center gap-0.5 text-sm font-semibold text-gold-deep hover:underline">{action} <ChevronRight className="size-4" /></Link> },
          ]} />
      )}
    </Loadable>
  );
}
