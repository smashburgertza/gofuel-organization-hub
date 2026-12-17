import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { rpc } from "@/lib/ops";
import { businessToday, isIsoDate } from "@/lib/dates";
import { formatDate, formatPct, formatQuantity, isNegative } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { cn } from "@/lib/utils";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, Loadable, Notice } from "@/components/app/ops";
import { Input } from "@/components/ui/input";

export const Route = createFileRoute("/_authenticated/_app/inventory/variance")({
  validateSearch: (s: Record<string, unknown>): { date?: string } => (isIsoDate(s["date"]) ? { date: s["date"] } : {}),
  head: () => pageHead("Variance Analysis", "Tank variance now and its change over one, seven and thirty days against throughput."),
  component: Variance,
});

interface Window { days: number; change_litres: string | null; baseline: string; throughput_litres: string; pct_of_throughput: string | null }
interface Row { tank_id: string; code: string; station_code: string; product_code: string; gap_now: string | null; gap_date: string | null; windows: Window[] }

function Variance() {
  const ws = useWorkspace();
  const navigate = Route.useNavigate();
  const date = Route.useSearch().date ?? businessToday(new Date(), ws.org.timezone);
  const query = useQuery({
    queryKey: ["ops", "variance", ws.org.id, date, ws.entityId, ws.stationId],
    queryFn: () => rpc<Row[]>("tank_variance_analysis", { _org: ws.org.id, _as_of: date, ...(ws.entityId && !ws.stationId ? { _entity: ws.entityId } : {}), ...(ws.stationId ? { _station: ws.stationId } : {}) }),
  });
  const win = (r: Row, days: number) => r.windows.find((w) => w.days === days);
  const cell = (r: Row, days: number) => { const w = win(r, days); return <span className={cn(isNegative(w?.change_litres) && "text-destructive")}>{w?.change_litres != null ? formatQuantity(w.change_litres) : "—"}</span>; };
  const pct = (r: Row, days: number) => { const w = win(r, days); return w?.pct_of_throughput != null ? formatPct(w.pct_of_throughput) : "—"; };
  return (
    <div>
      <PageHeader section="Fuel Inventory" title="Variance Analysis" description="Physical closing stock minus book stock. A negative figure is a shortage, a positive figure an excess."
        actions={<Input type="date" value={date} aria-label="As of date" className="h-9 w-[160px] bg-card" onChange={(e) => e.target.value && void navigate({ search: { date: e.target.value } })} />} />
      <div className="space-y-3">
        <Notice>The gap is the difference at the latest reconciled closing reading on or before the date. The change over a period is that gap minus the gap the same number of days earlier, or the whole gap when there is no earlier reading. The percentage divides the change by the gross litres dispensed from the tank in the same period. A variance is a difference to explain, not a conclusion about its cause; a suspected leak must be reported as an incident so the site's emergency procedure and a qualified inspection follow.</Notice>
        <Panel>
          <Loadable query={query}>
            {(rows) => (
              <DataTable rows={rows} rowKey={(r) => r.tank_id} empty="No tanks in the stations you can see." minWidth={1040}
                columns={[
                  { header: "Tank", cell: (r) => <span className="font-medium">{r.station_code} {r.code} <span className="text-muted-foreground">{r.product_code}</span></span> },
                  { header: "Gap now L", align: "right", cell: (r) => <span className={cn(isNegative(r.gap_now) && "text-destructive")}>{r.gap_now != null ? formatQuantity(r.gap_now) : "No reconciliation"}</span> },
                  { header: "As at", cell: (r) => (r.gap_date ? formatDate(r.gap_date) : "—") },
                  { header: "1-day change L", align: "right", cell: (r) => cell(r, 1) },
                  { header: "7-day change L", align: "right", cell: (r) => cell(r, 7) },
                  { header: "7-day throughput L", align: "right", cell: (r) => formatQuantity(win(r, 7)?.throughput_litres) },
                  { header: "7-day %", align: "right", cell: (r) => pct(r, 7) },
                  { header: "30-day change L", align: "right", cell: (r) => cell(r, 30) },
                  { header: "30-day throughput L", align: "right", cell: (r) => formatQuantity(win(r, 30)?.throughput_litres) },
                  { header: "30-day %", align: "right", cell: (r) => pct(r, 30) },
                ]} />
            )}
          </Loadable>
        </Panel>
      </div>
    </div>
  );
}
