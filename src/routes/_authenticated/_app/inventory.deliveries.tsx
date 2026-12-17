import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { db, list, newKey, nowLocal, rpc, toIso } from "@/lib/ops";
import { formatDateTime, formatQuantity, isNegative } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { cn } from "@/lib/utils";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, DecideButtons, DecisionStatus, FormDialog, Loadable, Notice, stationScope, useAct, usePeople, useStation } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/inventory/deliveries")({
  head: () => pageHead("Fuel Deliveries", "Deliveries measured in the tank and compared with the delivery note."),
  component: Deliveries,
});

interface Row {
  id: string; station_id: string; tank_id: string; delivery_note_number: string; supplier_name: string; declared_litres: string; measured_litres: string; variance_litres: string | null;
  before_volume: string | null; after_volume: string | null; dispensed_during_litres: string; measurement_status: string; unverified_reason: string | null; safety_exception: boolean;
  status: string; started_at: string | null; finished_at: string | null; recorded_by: string | null; recorded_at: string; decision_reason: string | null;
}

function Deliveries() {
  const ws = useWorkspace();
  const station = useStation();
  const who = usePeople();
  const fuel = useFuel();
  const ids = stationScope(ws);
  const [open, setOpen] = useState(false);
  const [key, setKey] = useState(newKey);
  const query = useQuery({
    queryKey: ["ops", "deliveries", ids], enabled: ids.length > 0,
    queryFn: () => list<Row>(db.from("fuel_deliveries").select("id, station_id, tank_id, delivery_note_number, supplier_name, declared_litres::text, measured_litres::text, variance_litres::text, before_volume::text, after_volume::text, dispensed_during_litres::text, measurement_status, unverified_reason, safety_exception, status, started_at, finished_at, recorded_by, recorded_at, decision_reason")
      .in("station_id", ids).order("recorded_at", { ascending: false }).limit(200)),
  });
  const record = useAct((v: Record<string, string>) => {
    const tank = fuel.tanks.find((t) => t.id === v["tank"]);
    const reading = (value: string | undefined, at: string | undefined) => ({ ...(tank?.measurement_method === "manual_dip" ? { dip_mm: value } : { volume_litres: value }), ...(toIso(at ?? "") ? { taken_at: toIso(at ?? "") } : {}) });
    return rpc("record_delivery", { _tank: v["tank"], _idempotency_key: key, _d: {
      delivery_note_number: v["note"], supplier_name: v["supplier"], supplier_reference: v["supplier_reference"] || null, tanker_registration: v["tanker"] || null, driver_name: v["driver"] || null,
      ordered_litres: v["ordered"] || null, declared_litres: v["declared"], started_at: toIso(v["started_at"] ?? ""), finished_at: toIso(v["finished_at"] ?? ""),
      before: reading(v["before"], v["before_at"]), after: reading(v["after"], v["after_at"]),
      dispensed_during_litres: v["dispensed"] || "0", outbound_during_litres: v["outbound"] || "0", other_inbound_litres: v["inbound"] || "0", returns_during_litres: v["returns"] || "0",
      adjustment_litres: v["adjustment"] || "0", adjustment_reason: v["adjustment_reason"] || null,
    } });
  }, "Delivery recorded", () => { setOpen(false); setKey(newKey()); });
  const decide = useAct((a: { id: string; approve: boolean; reason: string }) => rpc("decide_delivery", { _delivery: a.id, _approve: a.approve, _reason: a.reason || null }), "Decision recorded");
  const scopeOf = (stationId: string) => { const s = ws.stations.find((x) => x.id === stationId); return { entityId: s?.legal_entity_id, stationId }; };
  const canRecord = !!station && ws.can("inventory.create", { entityId: station.legal_entity_id, stationId: station.id });

  return (
    <div>
      <PageHeader section="Fuel Inventory" title="Fuel Deliveries" description="What entered the tank is measured from readings before and after. The delivery note is compared with it and never replaces it."
        actions={canRecord ? <Button onClick={() => setOpen(true)}><Plus /> Record delivery</Button> : undefined} />
      <div className="space-y-3">
        <Notice>Measured receipt = reading after − reading before + litres dispensed during the delivery + other litres out − other litres in − returns ± explained adjustment. Book stock rises only when a second person approves the delivery. Purchase orders, supplier invoices and payment matching arrive in Phase 4.</Notice>
        {!station && <Notice>Choose one station in the top bar to record a delivery.</Notice>}
        <Panel>
          <Loadable query={query}>
            {(rows) => (
              <DataTable rows={rows} rowKey={(r) => r.id} empty="No deliveries recorded." minWidth={1080}
                columns={[
                  { header: "Delivery note", cell: (r) => <><span className="font-medium">{r.delivery_note_number}</span><div className="text-xs text-muted-foreground">{r.supplier_name}</div></> },
                  { header: "Tank", cell: (r) => fuel.tankName(r.tank_id) },
                  { header: "Finished", cell: (r) => (r.finished_at ? formatDateTime(r.finished_at, ws.org.timezone) : "Time not recorded") },
                  { header: "Declared L", align: "right", cell: (r) => formatQuantity(r.declared_litres) },
                  { header: "Measured L", align: "right", cell: (r) => formatQuantity(r.measured_litres) },
                  { header: "Variance L", align: "right", cell: (r) => <span className={cn(isNegative(r.variance_litres) && "text-destructive")}>{formatQuantity(r.variance_litres)}</span> },
                  { header: "Measurement", cell: (r) => <div className="flex flex-wrap gap-1">{r.measurement_status === "measured" ? <StatusPill tone="neutral">Measured, manager reported</StatusPill> : <StatusPill tone="warning">Not verified: {r.unverified_reason}</StatusPill>}{r.safety_exception && <StatusPill tone="danger">Above safe capacity</StatusPill>}</div> },
                  { header: "Status", cell: (r) => <><DecisionStatus status={r.status} /><div className="text-xs text-muted-foreground">by {who(r.recorded_by)}{r.decision_reason ? ` · ${r.decision_reason}` : ""}</div></> },
                  { header: "", align: "right", cell: (r) => (r.status === "recorded" && ws.can("inventory.approve", scopeOf(r.station_id)) && r.recorded_by !== ws.user.id
                    ? <DecideButtons pending={decide.isPending} reasonRequiredToApprove={r.measurement_status === "unverified"} onDecide={(approve, reason) => decide.mutate({ id: r.id, approve, reason })} /> : null) },
                ]} />
            )}
          </Loadable>
        </Panel>
      </div>
      <FormDialog wide open={open} onOpenChange={setOpen} title="Record a delivery" pending={record.isPending} submitLabel="Record delivery"
        description="Enter the readings as measured. For a dip tank enter heights in mm. Leave a time empty only if it was not noted; the delivery is then marked not verified."
        initial={{ tank: fuel.tanks.find((t) => t.station_id === station?.id)?.id ?? "", started_at: nowLocal(), finished_at: nowLocal(), before_at: nowLocal(), after_at: nowLocal() }}
        onSubmit={(v) => record.mutate(v)}
        fields={[
          { name: "tank", label: "Receiving tank", type: "select", required: true, options: fuel.tankOptions(station?.id) },
          { name: "note", label: "Delivery note number", required: true },
          { name: "supplier", label: "Supplier name", required: true },
          { name: "supplier_reference", label: "Supplier reference" },
          { name: "tanker", label: "Tanker registration" },
          { name: "driver", label: "Driver name" },
          { name: "ordered", label: "Quantity ordered", unit: "L", type: "decimal" },
          { name: "declared", label: "Quantity on the delivery note", unit: "L", type: "decimal", required: true },
          { name: "started_at", label: "Offloading started", type: "datetime" },
          { name: "finished_at", label: "Offloading finished", type: "datetime" },
          { name: "before", label: "Tank reading before", type: "decimal", required: true },
          { name: "before_at", label: "Time of reading before", type: "datetime" },
          { name: "after", label: "Tank reading after", type: "decimal", required: true },
          { name: "after_at", label: "Time of reading after", type: "datetime" },
          { name: "dispensed", label: "Dispensed from this tank between the readings", unit: "L", type: "decimal" },
          { name: "outbound", label: "Other litres out between the readings", unit: "L", type: "decimal" },
          { name: "inbound", label: "Other litres in between the readings", unit: "L", type: "decimal" },
          { name: "returns", label: "Test fuel returned between the readings", unit: "L", type: "decimal" },
          { name: "adjustment", label: "Explained adjustment", unit: "L", type: "signed" },
          { name: "adjustment_reason", label: "Reason for the adjustment", show: (v) => !!v["adjustment"] && v["adjustment"] !== "0" },
        ]} />
    </div>
  );
}
