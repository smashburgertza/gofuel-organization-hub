import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { db, fuelOverviewQuery, list, newKey, nowLocal, rpc, toIso } from "@/lib/ops";
import { formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, DecisionStatus, FormDialog, Loadable, Notice, useAct } from "@/components/app/ops";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/inventory/transfers")({
  head: () => pageHead("Stock Transfers", "Fuel moved between tanks: dispatched, in transit and received."),
  component: Transfers,
});

interface Row { id: string; station_id: string; tank_id: string; to_station_id: string; to_tank_id: string; dispatched_litres: string; received_litres: string; dispatched_at: string; closed_at: string | null; reference: string | null; status: string }

function Transfers() {
  const ws = useWorkspace();
  const all = useQuery(fuelOverviewQuery(ws.org.id, null, null));
  const tanks = all.data?.tanks ?? [];
  const tankName = (id: string) => { const t = tanks.find((x) => x.id === id); return t ? `${t.station_code} ${t.code}` : "A tank you cannot see"; };
  const [open, setOpen] = useState(false);
  const [receiving, setReceiving] = useState<Row | null>(null);
  const [key, setKey] = useState(newKey);
  const done = () => { setOpen(false); setReceiving(null); setKey(newKey()); };
  const query = useQuery({
    queryKey: ["ops", "transfers", ws.org.id],
    queryFn: () => list<Row>(db.from("stock_transfers").select("id, station_id, tank_id, to_station_id, to_tank_id, dispatched_litres::text, received_litres::text, dispatched_at, closed_at, reference, status").eq("organization_id", ws.org.id).order("dispatched_at", { ascending: false }).limit(200)),
  });
  const dispatch = useAct((v: Record<string, string>) => rpc("dispatch_transfer", { _from_tank: v["from"], _to_tank: v["to"], _litres: v["litres"], _dispatched_at: toIso(v["at"] ?? ""), _reference: v["reference"] ?? "", _idempotency_key: key }), "Transfer dispatched", done);
  const receive = useAct((v: Record<string, string>) => rpc("receive_transfer", { _transfer: receiving!.id, _litres: v["litres"], _received_at: toIso(v["at"] ?? ""), _final: v["final"] === "yes", _idempotency_key: key }), "Receipt recorded", done);
  const options = tanks.map((t) => ({ value: t.id, label: `${t.station_code} ${t.code} — ${t.product_name}` }));
  const canAt = (stationId: string) => { const s = ws.stations.find((x) => x.id === stationId); return !!s && ws.can("inventory.create", { entityId: s.legal_entity_id, stationId }); };

  return (
    <div>
      <PageHeader section="Fuel Inventory" title="Stock Transfers" description="Dispatch takes fuel out of the sending tank at once. It stays in transit until the receiving station records what arrived."
        actions={ws.canAnywhere("inventory.create") ? <Button onClick={() => setOpen(true)}><Plus /> Dispatch transfer</Button> : undefined} />
      <div className="space-y-3">
        <Notice>Transfers are between tanks of the same product inside one legal entity. Transfers between legal entities need an agreed financial treatment and are not available yet. A final receipt that differs from the dispatched quantity opens a case.</Notice>
        <Panel>
          <Loadable query={query}>
            {(rows) => (
              <DataTable rows={rows} rowKey={(r) => r.id} empty="No transfers recorded." minWidth={900}
                columns={[
                  { header: "Dispatched", cell: (r) => formatDateTime(r.dispatched_at, ws.org.timezone) },
                  { header: "From", cell: (r) => tankName(r.tank_id) },
                  { header: "To", cell: (r) => tankName(r.to_tank_id) },
                  { header: "Dispatched L", align: "right", cell: (r) => formatQuantity(r.dispatched_litres) },
                  { header: "Received L", align: "right", cell: (r) => formatQuantity(r.received_litres) },
                  { header: "Reference", cell: (r) => r.reference ?? "—" },
                  { header: "Status", cell: (r) => <DecisionStatus status={r.status} /> },
                  { header: "", align: "right", cell: (r) => (r.status === "in_transit" && canAt(r.to_station_id) ? <Button size="sm" onClick={() => setReceiving(r)}>Receive</Button> : null) },
                ]} />
            )}
          </Loadable>
        </Panel>
      </div>
      <FormDialog open={open} onOpenChange={setOpen} title="Dispatch a transfer" description="The quantity leaves the sending tank's book stock when you save." pending={dispatch.isPending} submitLabel="Dispatch"
        initial={{ at: nowLocal() }} onSubmit={(v) => dispatch.mutate(v)}
        fields={[
          { name: "from", label: "From tank", type: "select", required: true, options: options.filter((o) => { const t = tanks.find((x) => x.id === o.value); return !!t && canAt(t.station_id); }) },
          { name: "to", label: "To tank", type: "select", required: true, options },
          { name: "litres", label: "Litres dispatched", type: "decimal", required: true },
          { name: "at", label: "Dispatched at", type: "datetime", required: true },
          { name: "reference", label: "Transfer note or vehicle reference", required: true },
        ]} />
      <FormDialog open={receiving !== null} onOpenChange={(o) => !o && setReceiving(null)} title="Receive transfer" pending={receive.isPending} submitLabel="Record receipt"
        description={receiving ? `${formatQuantity(receiving.dispatched_litres)} L dispatched, ${formatQuantity(receiving.received_litres)} L received so far.` : ""}
        initial={{ at: nowLocal(), final: "yes" }} onSubmit={(v) => receive.mutate(v)}
        fields={[
          { name: "litres", label: "Litres received now", type: "decimal", required: true },
          { name: "at", label: "Received at", type: "datetime", required: true },
          { name: "final", label: "Is this the last receipt?", type: "select", required: true, options: [{ value: "yes", label: "Yes — close the transfer" }, { value: "no", label: "No — more is still in transit" }] },
        ]} />
    </div>
  );
}
