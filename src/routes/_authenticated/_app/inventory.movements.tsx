import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { db, list, MOVEMENT_TYPE, resolveRange, validateRange } from "@/lib/ops";
import { formatDate, formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, Loadable, Notice, RangeInputs, stationScope } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

export const Route = createFileRoute("/_authenticated/_app/inventory/movements")({
  validateSearch: (s: Record<string, unknown>): { from?: string; to?: string; tank?: string } => ({ ...validateRange(s), ...(typeof s["tank"] === "string" ? { tank: s["tank"] } : {}) }),
  head: () => pageHead("Stock Movements", "The append-only record of every litre that entered or left a tank."),
  component: Movements,
});

interface Row { id: string; tank_id: string; movement_type: string; quantity: string; balance_after: string | null; occurred_at: string; business_date: string; source_type: string; reason: string | null; reverses_movement_id: string | null }

function Movements() {
  const ws = useWorkspace();
  const navigate = Route.useNavigate();
  const search = Route.useSearch();
  const { from, to } = resolveRange(search, 7);
  const ids = stationScope(ws);
  const fuel = useFuel();
  const query = useQuery({
    queryKey: ["ops", "movements", ids, from, to, search.tank ?? null], enabled: ids.length > 0,
    queryFn: () => {
      let q = db.from("stock_movements").select("id, tank_id, movement_type, quantity::text, balance_after::text, occurred_at, business_date, source_type, reason, reverses_movement_id").in("station_id", ids).gte("business_date", from).lte("business_date", to);
      if (search.tank) q = q.eq("tank_id", search.tank);
      return list<Row>(q.order("occurred_at", { ascending: false }).order("created_at", { ascending: false }).limit(500));
    },
  });
  return (
    <div>
      <PageHeader section="Fuel Inventory" title="Stock Movements" description="Movements are never edited or deleted. A correction is a reversal with its own line."
        actions={<>
          <Select value={search.tank ?? "all"} onValueChange={(v) => void navigate({ search: ({ tank: _t, ...p }) => (v === "all" ? p : { ...p, tank: v }) })}>
            <SelectTrigger className="h-9 w-[200px] bg-card" aria-label="Tank"><SelectValue /></SelectTrigger>
            <SelectContent><SelectItem value="all">All tanks</SelectItem>{fuel.tankOptions().map((o) => <SelectItem key={o.value} value={o.value}>{o.label}</SelectItem>)}</SelectContent>
          </Select>
          <RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: (p) => ({ ...p, from: f, to: t }) })} />
        </>} />
      <div className="space-y-3">
        <Notice>Dispensing is recorded as gross litres through the meters when a shift report is submitted. Test fuel returned to the tank is a separate inward line, so it is counted once.</Notice>
        <Panel>
          <Loadable query={query}>
            {(rows) => (
              <DataTable rows={rows} rowKey={(r) => r.id} empty="No stock movements in this period." minWidth={900}
                columns={[
                  { header: "Time", cell: (r) => <>{formatDateTime(r.occurred_at, ws.org.timezone)}<div className="text-xs text-muted-foreground">Business date {formatDate(r.business_date)}</div></> },
                  { header: "Tank", cell: (r) => <span className="font-medium">{fuel.tankName(r.tank_id)}</span> },
                  { header: "Movement", cell: (r) => MOVEMENT_TYPE[r.movement_type] ?? r.movement_type },
                  { header: "Litres", align: "right", cell: (r) => formatQuantity(r.quantity) },
                  { header: "Book stock after L", align: "right", cell: (r) => formatQuantity(r.balance_after) },
                  { header: "Source", cell: (r) => r.source_type.replace(/_/g, " ") },
                  { header: "Note", cell: (r) => r.reason ?? "—" },
                ]} />
            )}
          </Loadable>
        </Panel>
      </div>
    </div>
  );
}
