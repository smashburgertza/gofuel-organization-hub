import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Link2, Pencil, Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { db, list, rpc, type OverviewNozzle } from "@/lib/ops";
import { formatAmount, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, Notice, StationChooser, useAct, useStation } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/pumps/nozzles")({
  head: () => pageHead("Nozzle Configuration", "Nozzles, their product, meter and the tank that supplies each."),
  component: Nozzles,
});

function Nozzles() {
  const ws = useWorkspace();
  const station = useStation();
  const fuel = useFuel();
  const [editing, setEditing] = useState<OverviewNozzle | "new" | null>(null);
  const [linking, setLinking] = useState<OverviewNozzle | null>(null);
  const lookups = useQuery({
    queryKey: ["ops", "nozzle-lookups", station?.id], enabled: !!station,
    queryFn: async () => ({
      pumps: await list<{ id: string; code: string }>(db.from("pumps").select("id, code").eq("station_id", station!.id).eq("status", "active").order("code")),
      products: await list<{ id: string; code: string; name: string }>(db.from("fuel_products").select("id, code, name").eq("organization_id", ws.org.id).eq("is_active", true).order("code")),
    }),
  });
  const save = useAct((v: Record<string, string>) => rpc("save_nozzle", {
    _station: station!.id, _id: editing && editing !== "new" ? editing.id : null, _pump: v["pump"], _product: v["product"], _code: v["code"], _meter_identifier: v["meter"] || null,
    _meter_decimals: Number(v["decimals"] || "3"), _rollover_modulus: v["rollover"] || null, _status: v["status"],
  }), "Nozzle saved", () => setEditing(null));
  const link = useAct((v: Record<string, string>) => rpc("set_nozzle_tanks", {
    _nozzle: linking!.id, _allocations: v["tank2"] && v["tank2"] !== "none" ? [{ tank_id: v["tank1"], allocation_pct: v["pct1"] }, { tank_id: v["tank2"], allocation_pct: v["pct2"] }] : [{ tank_id: v["tank1"], allocation_pct: "100" }],
  }), "Supplying tank saved", () => setLinking(null));
  const canConfigure = !!station && ws.can("pumps.configure", { entityId: station.legal_entity_id, stationId: station.id });
  const rows = fuel.nozzles.filter((n) => n.station_id === station?.id);
  const tankOptions = (n: OverviewNozzle | null) => fuel.tanks.filter((t) => t.station_id === station?.id && t.product_id === n?.product_id).map((t) => ({ value: t.id, label: `${t.code} — ${t.product_name}` }));

  return (
    <div>
      <PageHeader section="Pumps & Nozzles" title="Nozzle Configuration" description={station ? `${station.code} – ${station.name}` : "Nozzles of one station."}
        actions={canConfigure ? <Button onClick={() => setEditing("new")}><Plus /> Add nozzle</Button> : undefined} />
      {!station ? <StationChooser /> : (
        <div className="space-y-3">
          <Notice>A nozzle is normally supplied by one tank. Where two tanks feed it through a manifold, enter the share of each; the shares must total 100% and every litre dispensed is then split between the tanks in that proportion. Without a stated share the configuration is refused.</Notice>
          <Panel>
            <Loadable query={fuel.query}>
              {() => (
                <DataTable rows={rows} rowKey={(r) => r.id} empty="No nozzles yet. Add pumps first, then nozzles." minWidth={980}
                  columns={[
                    { header: "Nozzle", cell: (r) => <span className="font-semibold">{r.pump_code} / {r.code}</span> },
                    { header: "Product", cell: (r) => r.product_name },
                    { header: "Meter", cell: (r) => <>{r.meter_identifier ?? "—"}<div className="text-xs text-muted-foreground">{r.meter_decimals} decimals{r.rollover_modulus ? ` · rolls over at ${formatQuantity(r.rollover_modulus)}` : " · no rollover configured"}</div></> },
                    { header: "Supplied by", cell: (r) => (r.tanks.length ? r.tanks.map((t) => `${t.code} ${formatQuantity(t.allocation_pct)}%`).join(" + ") : <StatusPill tone="danger">No tank</StatusPill>) },
                    { header: "Current reading", align: "right", cell: (r) => (r.current_reading === null ? "No opening reading" : formatQuantity(r.current_reading)) },
                    { header: "Price", align: "right", cell: (r) => (r.price ? formatAmount(r.price.price_per_litre) : "No price") },
                    { header: "Status", cell: (r) => <StatusPill tone={r.status === "active" ? "success" : "neutral"}>{r.status === "active" ? (r.open_shift_id ? "In an open shift" : "Active") : "Inactive"}</StatusPill> },
                    { header: "", align: "right", cell: (r) => (canConfigure ? <div className="flex justify-end gap-1"><Button size="sm" variant="ghost" aria-label={`Set the tank of nozzle ${r.code}`} onClick={() => setLinking(r)}><Link2 /></Button><Button size="sm" variant="ghost" aria-label={`Edit nozzle ${r.code}`} onClick={() => setEditing(r)}><Pencil /></Button></div> : null) },
                  ]} />
              )}
            </Loadable>
          </Panel>
        </div>
      )}
      <FormDialog wide open={editing !== null} onOpenChange={(o) => !o && setEditing(null)} title={editing === "new" ? "Add nozzle" : "Edit nozzle"} pending={save.isPending}
        description="Set the rollover value only if the meter really returns to zero at that number. A falling reading without an approved meter event is refused."
        initial={editing && editing !== "new" ? { pump: editing.pump_id, product: editing.product_id, code: editing.code, meter: editing.meter_identifier ?? "", decimals: String(editing.meter_decimals), rollover: editing.rollover_modulus ?? "", status: editing.status }
          : { decimals: "3", status: "active", pump: lookups.data?.pumps[0]?.id ?? "", product: lookups.data?.products[0]?.id ?? "" }}
        onSubmit={(v) => save.mutate(v)}
        fields={[
          { name: "pump", label: "Pump", type: "select", required: true, options: (lookups.data?.pumps ?? []).map((p) => ({ value: p.id, label: p.code })) },
          { name: "code", label: "Nozzle code", required: true, placeholder: "N1" },
          { name: "product", label: "Product", type: "select", required: true, options: (lookups.data?.products ?? []).map((p) => ({ value: p.id, label: `${p.code} — ${p.name}` })) },
          { name: "meter", label: "Meter identifier" },
          { name: "decimals", label: "Decimals shown on the meter", type: "integer", required: true },
          { name: "rollover", label: "Meter rolls over at", type: "decimal", hint: "For example 1000000 for a six-digit meter." },
          { name: "status", label: "Status", type: "select", required: true, options: [{ value: "active", label: "Active" }, { value: "inactive", label: "Inactive" }] },
        ]} />
      <FormDialog open={linking !== null} onOpenChange={(o) => !o && setLinking(null)} title="Supplying tank" pending={link.isPending}
        description="Takes effect now. Earlier supply is kept in history. Only tanks holding the nozzle's product are offered."
        initial={{ tank1: linking?.tanks[0]?.tank_id ?? "", tank2: linking?.tanks[1]?.tank_id ?? "none", pct1: linking?.tanks[0]?.allocation_pct ?? "100", pct2: linking?.tanks[1]?.allocation_pct ?? "" }}
        onSubmit={(v) => link.mutate(v)}
        fields={[
          { name: "tank1", label: "Tank", type: "select", required: true, options: tankOptions(linking) },
          { name: "tank2", label: "Second tank", type: "select", options: [{ value: "none", label: "None — one tank supplies this nozzle" }, ...tankOptions(linking)] },
          { name: "pct1", label: "Share of the first tank", unit: "%", type: "decimal", required: true, show: (v) => !!v["tank2"] && v["tank2"] !== "none" },
          { name: "pct2", label: "Share of the second tank", unit: "%", type: "decimal", required: true, show: (v) => !!v["tank2"] && v["tank2"] !== "none" },
        ]} />
    </div>
  );
}
