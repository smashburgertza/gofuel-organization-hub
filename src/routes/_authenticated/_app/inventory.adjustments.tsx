import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { db, list, newKey, nowLocal, rpc, toIso } from "@/lib/ops";
import { formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, DecideButtons, DecisionStatus, FormDialog, Loadable, Notice, stationScope, useAct, usePeople } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/inventory/adjustments")({
  head: () => pageHead("Inventory Adjustments", "Opening stock and approved corrections to book stock."),
  component: Adjustments,
});

interface Row { id: string; station_id: string; tank_id: string; adjustment_type: string; quantity: string; occurred_at: string; reason: string; status: string; requested_by: string | null; decided_by: string | null; decision_reason: string | null }
const TYPE: Record<string, string> = { opening_balance: "Opening stock", approved_loss: "Approved loss", approved_gain: "Approved gain", correction: "Correction" };

function Adjustments() {
  const ws = useWorkspace();
  const who = usePeople();
  const fuel = useFuel();
  const ids = stationScope(ws);
  const [open, setOpen] = useState(false);
  const [key, setKey] = useState(newKey);
  const query = useQuery({
    queryKey: ["ops", "adjustments", ids], enabled: ids.length > 0,
    queryFn: () => list<Row>(db.from("stock_adjustments").select("id, station_id, tank_id, adjustment_type, quantity::text, occurred_at, reason, status, requested_by, decided_by, decision_reason").in("station_id", ids).order("requested_at", { ascending: false }).limit(200)),
  });
  const request = useAct((v: Record<string, string>) => rpc("request_stock_adjustment", { _tank: v["tank"], _type: v["type"], _quantity: v["quantity"], _reason: v["reason"], _occurred_at: toIso(v["at"] ?? ""), _idempotency_key: key }),
    "Adjustment requested", () => { setOpen(false); setKey(newKey()); });
  const decide = useAct((a: { id: string; approve: boolean; reason: string }) => rpc("decide_stock_adjustment", { _adjustment: a.id, _approve: a.approve, _reason: a.reason || null }), "Decision recorded");
  const scopeOf = (stationId: string) => { const s = ws.stations.find((x) => x.id === stationId); return { entityId: s?.legal_entity_id, stationId }; };
  const canRequest = ws.canAnywhere("inventory.create") || ws.canAnywhere("inventory.configure");

  return (
    <div>
      <PageHeader section="Fuel Inventory" title="Inventory Adjustments" description="Book stock changes only through an adjustment that a second person approves. A physical reading never overwrites it."
        actions={canRequest ? <Button onClick={() => setOpen(true)}><Plus /> Request adjustment</Button> : undefined} />
      <div className="space-y-3">
        <Notice>Use <b>Opening stock</b> once per tank when a station starts on GoFuel. Losses and gains must be explained; the stock movement and an accounting event awaiting Phase 3 are created on approval.</Notice>
        <Panel>
          <Loadable query={query}>
            {(rows) => (
              <DataTable rows={rows} rowKey={(r) => r.id} empty="No adjustments requested." minWidth={900}
                columns={[
                  { header: "Effective", cell: (r) => formatDateTime(r.occurred_at, ws.org.timezone) },
                  { header: "Tank", cell: (r) => fuel.tankName(r.tank_id) },
                  { header: "Type", cell: (r) => TYPE[r.adjustment_type] ?? r.adjustment_type },
                  { header: "Litres", align: "right", cell: (r) => formatQuantity(r.quantity) },
                  { header: "Reason", cell: (r) => r.reason },
                  { header: "Status", cell: (r) => <><DecisionStatus status={r.status} /><div className="text-xs text-muted-foreground">requested by {who(r.requested_by)}{r.decided_by ? `, decided by ${who(r.decided_by)}` : ""}{r.decision_reason ? ` · ${r.decision_reason}` : ""}</div></> },
                  { header: "", align: "right", cell: (r) => (r.status === "pending" && ws.can("inventory.approve", scopeOf(r.station_id)) && r.requested_by !== ws.user.id
                    ? <DecideButtons pending={decide.isPending} onDecide={(approve, reason) => decide.mutate({ id: r.id, approve, reason })} /> : null) },
                ]} />
            )}
          </Loadable>
        </Panel>
      </div>
      <FormDialog open={open} onOpenChange={setOpen} title="Request an adjustment" description="Enter a loss as a negative number and a gain as a positive number. Opening stock is positive."
        pending={request.isPending} submitLabel="Request" initial={{ type: "opening_balance", at: nowLocal(), tank: fuel.tanks[0]?.id ?? "" }} onSubmit={(v) => request.mutate(v)}
        fields={[
          { name: "tank", label: "Tank", type: "select", required: true, options: fuel.tankOptions() },
          { name: "type", label: "Type", type: "select", required: true, options: Object.entries(TYPE).map(([value, label]) => ({ value, label })) },
          { name: "quantity", label: "Litres", type: "signed", required: true },
          { name: "at", label: "Effective at", type: "datetime", required: true },
          { name: "reason", label: "Reason", type: "textarea", required: true },
        ]} />
    </div>
  );
}
