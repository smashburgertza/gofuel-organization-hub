import { createFileRoute, Link } from "@tanstack/react-router";

import { useWorkspace } from "@/lib/workspace";
import { formatAmount, formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, Loadable, Notice, Stat, StationChooser, useStation } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";

export const Route = createFileRoute("/_authenticated/_app/stations/overview")({
  head: () => pageHead("Station Overview", "Fuel infrastructure of one station: tanks, pumps, nozzles, prices and what is still to set up."),
  component: StationOverview,
});

function StationOverview() {
  const ws = useWorkspace();
  const station = useStation();
  const fuel = useFuel();
  return (
    <div>
      <PageHeader section="Stations" title="Station Overview" description={station ? `${station.code} – ${station.name}${station.region ? `, ${station.region}` : ""}` : "Fuel infrastructure of one station."} />
      {!station ? <StationChooser /> : (
        <Loadable query={fuel.query} height="h-96">
          {() => {
            const tanks = fuel.tanks.filter((t) => t.station_id === station.id);
            const nozzles = fuel.nozzles.filter((n) => n.station_id === station.id);
            const todo = [
              ...tanks.filter((t) => t.measurement_method === "manual_dip" && !t.chart).map((t) => `Tank ${t.code} has no approved calibration chart`),
              ...tanks.filter((t) => !t.has_movements).map((t) => `Tank ${t.code} has no opening stock`),
              ...nozzles.filter((n) => n.tanks.length === 0).map((n) => `Nozzle ${n.pump_code}/${n.code} is not connected to a tank`),
              ...nozzles.filter((n) => n.current_reading === null).map((n) => `Nozzle ${n.pump_code}/${n.code} has no approved opening meter reading`),
              ...nozzles.filter((n) => !n.price).map((n) => `No selling price for ${n.product_code} (nozzle ${n.pump_code}/${n.code})`),
            ];
            return (
              <div className="space-y-4">
                <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
                  <Stat label="Tanks" value={String(tanks.length)} />
                  <Stat label="Nozzles" value={String(nozzles.length)} note={`${new Set(nozzles.map((n) => n.pump_id)).size} pump(s)`} />
                  <Stat label="Nozzles in an open shift" value={String(nozzles.filter((n) => n.open_shift_id).length)} />
                  <Stat label="Setup items outstanding" value={String(todo.length)} {...(todo.length > 0 ? { tone: "danger" as const } : { tone: "success" as const })} />
                </div>
                {tanks.length === 0 && nozzles.length === 0
                  ? <Notice>Nothing is set up yet. Start with <Link to="/inventory/tanks" className="font-semibold underline">tanks</Link>, then <Link to="/pumps" className="font-semibold underline">pumps</Link> and <Link to="/pumps/nozzles" className="font-semibold underline">nozzles</Link>, <Link to="/sales/prices" className="font-semibold underline">prices</Link> and the <Link to="/stations/configuration" className="font-semibold underline">station configuration</Link>.</Notice>
                  : todo.length > 0 && <Notice tone="warning"><b>Before the first shift:</b><ul className="mt-1 list-disc pl-5">{todo.map((t) => <li key={t}>{t}</li>)}</ul></Notice>}
                <Notice>No tank gauge, pump controller or fiscal device is connected to GoFuel AI. Every reading on this screen was entered by a person.</Notice>
                <Panel title="Tanks" action={<Link to="/inventory/tanks" className="text-sm font-semibold text-gold-deep hover:underline">Manage</Link>}>
                  <DataTable rows={tanks} rowKey={(r) => r.id} empty="No tanks." minWidth={760}
                    columns={[
                      { header: "Tank", cell: (r) => <span className="font-semibold">{r.code} <span className="font-normal text-muted-foreground">{r.product_name}</span></span> },
                      { header: "Book stock L", align: "right", cell: (r) => formatQuantity(r.book_litres) },
                      { header: "Safe working L", align: "right", cell: (r) => formatQuantity(r.safe_capacity_litres) },
                      { header: "Last physical", cell: (r) => (r.last_physical ? `${formatQuantity(r.last_physical.volume_litres)} L, ${formatDateTime(r.last_physical.taken_at, ws.org.timezone)}, manager reported` : "No reading") },
                      { header: "Supplies", cell: (r) => r.nozzles.join(", ") || "No nozzle" },
                      { header: "", cell: (r) => (r.below_reserve ? <StatusPill tone="warning">Below minimum reserve</StatusPill> : null) },
                    ]} />
                </Panel>
                <Panel title="Pumps and nozzles" action={<Link to="/pumps/nozzles" className="text-sm font-semibold text-gold-deep hover:underline">Manage</Link>}>
                  <DataTable rows={nozzles} rowKey={(r) => r.id} empty="No nozzles." minWidth={760}
                    columns={[
                      { header: "Nozzle", cell: (r) => <span className="font-semibold">{r.pump_code} / {r.code}</span> },
                      { header: "Product", cell: (r) => r.product_name },
                      { header: "Tank", cell: (r) => r.tanks.map((t) => t.code).join(" + ") || "—" },
                      { header: "Current meter reading", align: "right", cell: (r) => (r.current_reading === null ? "—" : formatQuantity(r.current_reading)) },
                      { header: `Price (${ws.org.currency})`, align: "right", cell: (r) => (r.price ? formatAmount(r.price.price_per_litre) : "—") },
                      { header: "", cell: (r) => (r.open_shift_id ? <Link to="/operations/shifts/$shiftId" params={{ shiftId: r.open_shift_id }} className="text-sm font-semibold text-gold-deep hover:underline">Open shift</Link> : null) },
                    ]} />
                </Panel>
              </div>
            );
          }}
        </Loadable>
      )}
    </div>
  );
}
