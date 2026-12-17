import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Pencil, Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { db, list, MOVEMENT_TYPE, rpc, type OverviewTank } from "@/lib/ops";
import { formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, Stat, StationChooser, useAct, useStation } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/inventory/tanks")({
  validateSearch: (s: Record<string, unknown>): { tank?: string } => (typeof s["tank"] === "string" ? { tank: s["tank"] } : {}),
  head: () => pageHead("Underground Tanks", "Tanks with capacity, safe working level, minimum reserve, product and the nozzles they supply."),
  component: Tanks,
});

interface Movement { id: string; movement_type: string; quantity: string; balance_after: string | null; occurred_at: string; reason: string | null }

function Tanks() {
  const ws = useWorkspace();
  const station = useStation();
  const fuel = useFuel();
  const { tank: tankId } = Route.useSearch();
  const [editing, setEditing] = useState<OverviewTank | "new" | null>(null);
  const products = useQuery({
    queryKey: ["ops", "products", ws.org.id],
    queryFn: () => list<{ id: string; code: string; name: string }>(db.from("fuel_products").select("id, code, name").eq("organization_id", ws.org.id).eq("is_active", true).order("code")),
  });
  const save = useAct((v: Record<string, string>) => rpc("save_tank", {
    _station: station!.id, _id: editing && editing !== "new" ? editing.id : null, _product: v["product"], _code: v["code"], _name: v["name"] ?? "",
    _capacity: v["capacity"], _safe_capacity: v["safe"], _min_reserve: v["reserve"] || "0", _method: v["method"], _status: v["status"],
  }), "Tank saved", () => setEditing(null));
  const canConfigure = !!station && ws.can("inventory.configure", { entityId: station.legal_entity_id, stationId: station.id });
  const selected = fuel.tanks.find((t) => t.id === tankId) ?? null;

  return (
    <div>
      <PageHeader section="Fuel Inventory" title="Underground Tanks" description={station ? `${station.code} – ${station.name}` : "Tanks of one station."}
        actions={canConfigure ? <Button onClick={() => setEditing("new")}><Plus /> Add tank</Button> : undefined} />
      {!station ? <StationChooser /> : (
        <div className="space-y-4">
          <Panel>
            <Loadable query={fuel.query}>
              {() => (
                <DataTable rows={fuel.tanks.filter((t) => t.station_id === station.id)} rowKey={(r) => r.id} empty="No tanks yet. Add the first tank, then its calibration chart and opening stock." minWidth={960}
                  columns={[
                    { header: "Tank", cell: (r) => <Link to="/inventory/tanks" search={{ tank: r.id }} className="font-semibold text-gold-deep hover:underline">{r.code}</Link> },
                    { header: "Product", cell: (r) => r.product_name },
                    { header: "Capacity L", align: "right", cell: (r) => formatQuantity(r.capacity_litres) },
                    { header: "Safe working L", align: "right", cell: (r) => formatQuantity(r.safe_capacity_litres) },
                    { header: "Minimum reserve L", align: "right", cell: (r) => formatQuantity(r.min_reserve_litres) },
                    { header: "Book stock L", align: "right", cell: (r) => (r.has_movements ? formatQuantity(r.book_litres) : "No opening stock") },
                    { header: "Measured by", cell: (r) => (r.measurement_method === "manual_dip" ? (r.chart ? `Dip, chart version ${r.chart.version}` : "Dip — no approved chart") : "Volume entry") },
                    { header: "Nozzles", cell: (r) => r.nozzles.join(", ") || "None" },
                    { header: "", align: "right", cell: (r) => <div className="flex justify-end gap-1">{r.status !== "active" && <StatusPill tone="neutral">Inactive</StatusPill>}{canConfigure && <Button size="sm" variant="ghost" aria-label={`Edit tank ${r.code}`} onClick={() => setEditing(r)}><Pencil /></Button>}</div> },
                  ]} />
              )}
            </Loadable>
          </Panel>
          {selected && <TankDetail tank={selected} />}
          <FormDialog wide open={editing !== null} onOpenChange={(o) => !o && setEditing(null)} title={editing === "new" ? "Add tank" : "Edit tank"} pending={save.isPending}
            description="The product of a tank cannot change once stock has moved through it."
            initial={editing && editing !== "new" ? { product: editing.product_id, code: editing.code, name: editing.name, capacity: editing.capacity_litres, safe: editing.safe_capacity_litres, reserve: editing.min_reserve_litres, method: editing.measurement_method, status: editing.status }
              : { method: "manual_dip", status: "active", product: products.data?.[0]?.id ?? "" }}
            onSubmit={(v) => save.mutate(v)}
            fields={[
              { name: "code", label: "Tank code", required: true, placeholder: "T1" },
              { name: "name", label: "Name" },
              { name: "product", label: "Product", type: "select", required: true, options: (products.data ?? []).map((p) => ({ value: p.id, label: `${p.code} — ${p.name}` })) },
              { name: "method", label: "Measured by", type: "select", required: true, options: [{ value: "manual_dip", label: "Dip stick and calibration chart" }, { value: "volume_entry", label: "Volume entered directly" }] },
              { name: "capacity", label: "Capacity", unit: "L", type: "decimal", required: true },
              { name: "safe", label: "Safe working capacity", unit: "L", type: "decimal", required: true },
              { name: "reserve", label: "Minimum reserve", unit: "L", type: "decimal" },
              { name: "status", label: "Status", type: "select", required: true, options: [{ value: "active", label: "Active" }, { value: "inactive", label: "Inactive" }] },
            ]} />
        </div>
      )}
    </div>
  );
}

function TankDetail({ tank }: { tank: OverviewTank }) {
  const ws = useWorkspace();
  const movements = useQuery({
    queryKey: ["ops", "tank-movements", tank.id],
    queryFn: () => list<Movement>(db.from("stock_movements").select("id, movement_type, quantity::text, balance_after::text, occurred_at, reason").eq("tank_id", tank.id).order("occurred_at", { ascending: false }).order("created_at", { ascending: false }).limit(25)),
  });
  return (
    <Panel title={`Tank ${tank.code} — ${tank.product_name}`} description="Tank details"
      action={<div className="flex gap-3 text-sm font-semibold text-gold-deep"><Link to="/inventory/calibration" search={{ tank: tank.id }} className="hover:underline">Calibration</Link><Link to="/inventory/movements" search={{ tank: tank.id }} className="hover:underline">All movements</Link></div>}>
      <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <Stat label="Book stock" value={`${formatQuantity(tank.book_litres)} L`} note={tank.below_reserve ? "Below minimum reserve" : undefined} {...(tank.below_reserve ? { tone: "danger" as const } : {})} />
        <Stat label="Last physical reading" value={tank.last_physical ? `${formatQuantity(tank.last_physical.volume_litres)} L` : "None"} note={tank.last_physical ? formatDateTime(tank.last_physical.taken_at, ws.org.timezone) : undefined} />
        <Stat label="Room to safe working level" value={`${formatQuantity(tank.ullage_litres)} L`} />
        <Stat label="Last shift variance" value={tank.last_variance ? `${formatQuantity(tank.last_variance.variance)} L` : "None"} note={tank.last_variance?.business_date} />
      </div>
      <h3 className="mb-2 mt-5 text-sm font-semibold">Latest stock movements</h3>
      <Loadable query={movements}>
        {(rows) => (
          <DataTable rows={rows} rowKey={(r) => r.id} empty="No stock movements. Enter the opening stock under Inventory Adjustments." minWidth={640}
            columns={[
              { header: "Time", cell: (r) => formatDateTime(r.occurred_at, ws.org.timezone) },
              { header: "Movement", cell: (r) => MOVEMENT_TYPE[r.movement_type] ?? r.movement_type },
              { header: "Litres", align: "right", cell: (r) => formatQuantity(r.quantity) },
              { header: "Book stock after L", align: "right", cell: (r) => formatQuantity(r.balance_after) },
              { header: "Note", cell: (r) => r.reason ?? "—" },
            ]} />
        )}
      </Loadable>
    </Panel>
  );
}
