import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { addDays, dayStartIso, db, list, resolveRange, validateRange, VERIFICATION } from "@/lib/ops";
import { formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, Loadable, RangeInputs, stationScope } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";

export const Route = createFileRoute("/_authenticated/_app/operations/pump-readings")({
  validateSearch: validateRange,
  head: () => pageHead("Pump Readings", "Opening, checkpoint and closing meter readings by nozzle."),
  component: PumpReadings,
});

interface Row { id: string; shift_id: string; nozzle_id: string; kind: string; reading: string; taken_at: string; carried_from: string | null; provenance: string; fuel_price_id: string | null }

function PumpReadings() {
  const ws = useWorkspace();
  const navigate = Route.useNavigate();
  const { from, to } = resolveRange(Route.useSearch(), 7);
  const ids = stationScope(ws);
  const fuel = useFuel();
  const query = useQuery({
    queryKey: ["ops", "pump-readings", ids, from, to], enabled: ids.length > 0,
    queryFn: () => list<Row>(db.from("pump_readings").select("id, shift_id, nozzle_id, kind, reading::text, taken_at, carried_from, provenance, fuel_price_id").in("station_id", ids)
      .gte("taken_at", dayStartIso(from, ws.org.timezone)).lt("taken_at", dayStartIso(addDays(to, 1), ws.org.timezone)).order("taken_at", { ascending: false }).order("id").limit(500)),
  });
  return (
    <div>
      <PageHeader section="Fuel Operations" title="Pump Readings" description="Every meter reading recorded in a shift. Opening readings are carried forward; closing and checkpoint readings are entered by the station."
        actions={<RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />} />
      <Panel>
        <Loadable query={query}>
          {(rows) => (
            <DataTable rows={rows} rowKey={(r) => r.id} empty="No meter readings in this period." minWidth={820}
              columns={[
                { header: "Time", cell: (r) => formatDateTime(r.taken_at, ws.org.timezone) },
                { header: "Nozzle", cell: (r) => <span className="font-medium">{fuel.nozzleName(r.nozzle_id)}</span> },
                { header: "Reading", cell: (r) => r.kind.replace(/^./, (c) => c.toUpperCase()) + (r.fuel_price_id ? " at a price change" : "") },
                { header: "Meter", align: "right", cell: (r) => formatQuantity(r.reading) },
                { header: "Source", cell: (r) => r.carried_from ?? VERIFICATION[r.provenance] ?? r.provenance },
                { header: "", align: "right", cell: (r) => <Link to="/operations/shifts/$shiftId" params={{ shiftId: r.shift_id }} className="text-sm font-semibold text-gold-deep hover:underline">Shift</Link> },
              ]} />
          )}
        </Loadable>
        {query.data?.length === 500 && <p className="mt-6 text-xs text-muted-foreground">Showing the latest 500 readings. Narrow the dates to see earlier ones.</p>}
      </Panel>
    </div>
  );
}
