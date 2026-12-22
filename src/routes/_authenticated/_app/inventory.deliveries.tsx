import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { db, list, newKey, nowLocal, rpc, toIso } from "@/lib/ops";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DecideButtons, FormDialog, Loadable, Notice, stationScope, useAct, usePeople, useStation } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";
import { DeliveryReview, type DeliveryReviewRow } from "@/components/app/delivery-review";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/inventory/deliveries")({
  head: () => pageHead("Fuel Deliveries", "Deliveries measured in the tank and compared with the delivery note."),
  component: Deliveries,
});

const DELIVERY_LIMIT = 200;

function Deliveries() {
  const ws = useWorkspace();
  const station = useStation();
  const who = usePeople();
  const fuel = useFuel();
  const ids = stationScope(ws);
  const [open, setOpen] = useState(false);
  const [initial, setInitial] = useState<Record<string, string>>({});
  const [key, setKey] = useState(newKey);
  const query = useQuery({
    queryKey: ["ops", "deliveries", ws.org.id, ids], enabled: ids.length > 0,
    queryFn: () => list<DeliveryReviewRow>(db.from("fuel_deliveries")
      .select("id, station_id, tank_id, delivery_note_number, supplier_name, supplier_reference, ordered_litres::text, declared_litres::text, measured_litres::text, variance_litres::text, measurement_status, unverified_reason, safety_exception, status, finished_at, recorded_by, decision_reason")
      .in("station_id", ids).order("recorded_at", { ascending: false }).order("id", { ascending: false }).limit(DELIVERY_LIMIT)),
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

  function openDeliveryForm() {
    const now = nowLocal();
    setInitial({
      tank: fuel.tanks.find((tank) => tank.station_id === station?.id)?.id ?? "",
      started_at: now, finished_at: now, before_at: now, after_at: now,
    });
    setOpen(true);
  }

  return (
    <div>
      <PageHeader section="Fuel Inventory" title="Fuel Deliveries" description="What entered the tank is measured from readings before and after. The delivery note is compared with it and never replaces it."
        actions={canRecord ? <Button onClick={openDeliveryForm}><Plus /> Record delivery</Button> : undefined} />
      <div className="space-y-3">
        <Notice>Use the supplier reference and ordered quantity to compare a delivery with your purchase paperwork. These entries are manually recorded. The variance shown compares measured litres with the delivery note.</Notice>
        <Notice>Measured receipt = reading after − reading before + litres dispensed during the delivery + other litres out − other litres in − returns ± explained adjustment. Book stock rises only when a second person approves the delivery.</Notice>
        {!station && <Notice>Choose one station in the top bar to record a delivery.</Notice>}
        <Panel>
          {ids.length === 0 ? <p className="text-sm text-muted-foreground">No stations are available in this scope.</p> : <Loadable query={query}>
            {(rows) => (
              <DeliveryReview rows={rows} tankName={fuel.tankName} recordedBy={who} timeZone={ws.org.timezone} limit={DELIVERY_LIMIT}
                actions={(row) => row.status === "recorded" && ws.can("inventory.approve", scopeOf(row.station_id)) && row.recorded_by !== ws.user.id
                  ? <DecideButtons pending={decide.isPending} approveDisabled={row.safety_exception} reasonRequiredToApprove={row.measurement_status === "unverified"}
                      onDecide={(approve, reason) => decide.mutate({ id: row.id, approve, reason })} />
                  : null} />
            )}
          </Loadable>}
        </Panel>
      </div>
      <FormDialog wide open={open} onOpenChange={setOpen} title="Record a delivery" pending={record.isPending} submitLabel="Record delivery"
        smartScan={{ kind: "delivery" }}
        description="Enter the readings as measured. For a dip tank enter heights in mm. Leave a time empty only if it was not noted; the delivery is then marked not verified."
        initial={initial}
        onSubmit={(v) => record.mutate(v)}
        fields={[
          { name: "tank", label: "Receiving tank", type: "select", required: true, options: fuel.tankOptions(station?.id) },
          { name: "note", label: "Delivery note number", required: true },
          { name: "supplier", label: "Supplier name", required: true },
          { name: "supplier_reference", label: "Supplier reference", hint: "Enter the purchase-order number here if it's the reference on your paperwork." },
          { name: "tanker", label: "Tanker registration" },
          { name: "driver", label: "Driver name" },
          { name: "ordered", label: "Quantity ordered", unit: "L", type: "decimal", hint: "Use the ordered quantity from your paperwork if available." },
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
