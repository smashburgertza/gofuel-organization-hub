import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { addDays, dayStartIso, db, list, resolveRange, rpc, validateRange, VERIFICATION } from "@/lib/ops";
import { formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, RangeInputs, stationScope, useAct } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/operations/tank-readings")({
  validateSearch: validateRange,
  head: () => pageHead("Tank Readings", "Physical tank readings: opening, closing, delivery and spot checks."),
  component: TankReadings,
});

interface Row { id: string; tank_id: string; kind: string; method: string; dip_mm: string | null; water_mm: string | null; volume_litres: string; above_safe_capacity: boolean; taken_at: string; provenance: string }
const KIND: Record<string, string> = { opening: "Shift opening", closing: "Shift closing", delivery_before: "Before delivery", delivery_after: "After delivery", spot: "Spot check" };

function TankReadings() {
  const ws = useWorkspace();
  const navigate = Route.useNavigate();
  const { from, to } = resolveRange(Route.useSearch(), 7);
  const ids = stationScope(ws);
  const fuel = useFuel();
  const [open, setOpen] = useState(false);
  const query = useQuery({
    queryKey: ["ops", "tank-readings", ids, from, to], enabled: ids.length > 0,
    queryFn: () => list<Row>(db.from("tank_readings").select("id, tank_id, kind, method, dip_mm::text, water_mm::text, volume_litres::text, above_safe_capacity, taken_at, provenance").in("station_id", ids)
      .gte("taken_at", dayStartIso(from, ws.org.timezone)).lt("taken_at", dayStartIso(addDays(to, 1), ws.org.timezone)).order("taken_at", { ascending: false }).order("id").limit(500)),
  });
  const spot = useAct((v: Record<string, string>) => {
    const tank = fuel.tanks.find((t) => t.id === v["tank"]);
    return rpc("record_spot_tank_reading", { _tank: v["tank"], _reading: { ...(tank?.measurement_method === "manual_dip" ? { dip_mm: v["value"] } : { volume_litres: v["value"] }), ...(v["water_mm"] ? { water_mm: v["water_mm"] } : {}) } });
  }, "Spot reading recorded", () => setOpen(false));
  const canRecord = ws.canAnywhere("inventory.create") || ws.canAnywhere("operations.update");
  return (
    <div>
      <PageHeader section="Fuel Operations" title="Tank Readings" description="Physical readings are compared with book stock. They never change it."
        actions={<><RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />{canRecord && <Button onClick={() => setOpen(true)}><Plus /> Spot reading</Button>}</>} />
      <Panel>
        <Loadable query={query}>
          {(rows) => (
            <DataTable rows={rows} rowKey={(r) => r.id} empty="No tank readings in this period." minWidth={820}
              columns={[
                { header: "Time", cell: (r) => formatDateTime(r.taken_at, ws.org.timezone) },
                { header: "Tank", cell: (r) => <span className="font-medium">{fuel.tankName(r.tank_id)}</span> },
                { header: "Reading", cell: (r) => KIND[r.kind] ?? r.kind },
                { header: "Dip mm", align: "right", cell: (r) => (r.dip_mm ? formatQuantity(r.dip_mm) : "—") },
                { header: "Water mm", align: "right", cell: (r) => (r.water_mm ? formatQuantity(r.water_mm) : "—") },
                { header: "Volume L", align: "right", cell: (r) => formatQuantity(r.volume_litres) },
                { header: "Source", cell: (r) => <>{r.method === "dip" ? "Dip through chart" : "Volume entered"} · {VERIFICATION[r.provenance] ?? r.provenance} {r.above_safe_capacity && <StatusPill tone="danger">Above safe capacity</StatusPill>}</> },
              ]} />
          )}
        </Loadable>
      </Panel>
      <FormDialog open={open} onOpenChange={setOpen} title="Spot tank reading" description="A check outside a shift. For a dip tank enter the height in mm; the database converts it through the approved chart and refuses a height outside it."
        pending={spot.isPending} submitLabel="Record" initial={{ tank: fuel.tanks[0]?.id ?? "" }} onSubmit={(v) => spot.mutate(v)}
        fields={[
          { name: "tank", label: "Tank", type: "select", required: true, options: fuel.tankOptions() },
          { name: "value", label: "Dip height in mm, or litres for a volume-entry tank", type: "decimal", required: true },
          { name: "water_mm", label: "Water height in mm", type: "decimal", hint: "Recorded as measured. No correction is applied." },
        ]} />
    </div>
  );
}
