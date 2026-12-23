import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Pencil, Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { db, list, rpc } from "@/lib/ops";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, Notice, StationChooser, useAct, useStation } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";
import { Button } from "@/components/ui/button";
import { EquipmentRegister } from "@/components/app/equipment-register";

export const Route = createFileRoute("/_authenticated/_app/pumps/")({
  validateSearch: (search: Record<string, unknown>): { view?: "register" } =>
    search["view"] === "register" ? { view: "register" } : {},
  head: () => pageHead("All Pumps", "Pumps of a station and the nozzles on each."),
  component: EquipmentPage,
});

function EquipmentPage() {
  if (Route.useSearch().view !== "register") return <Pumps />;
  return (
    <div>
      <PageHeader section="Assets and Maintenance" title="Asset Register" description="Review station equipment and its recorded calibration and meter history."
        actions={<>
          <Button asChild variant="outline"><Link to="/pumps">All pumps</Link></Button>
          <Button asChild variant="outline"><Link to="/pumps/meter-history" search={{ view: "maintenance" }}>Maintenance review</Link></Button>
        </>} />
      <EquipmentRegister />
    </div>
  );
}

interface Pump { id: string; code: string; name: string; make_model: string | null; serial_number: string | null; status: string }

function Pumps() {
  const ws = useWorkspace();
  const station = useStation();
  const fuel = useFuel();
  const [editing, setEditing] = useState<Pump | "new" | null>(null);
  const query = useQuery({
    queryKey: ["ops", "pumps", station?.id], enabled: !!station,
    queryFn: () => list<Pump>(db.from("pumps").select("id, code, name, make_model, serial_number, status").eq("station_id", station!.id).order("code")),
  });
  const save = useAct((v: Record<string, string>) => rpc("save_pump", { _station: station!.id, _id: editing && editing !== "new" ? editing.id : null, _code: v["code"], _name: v["name"] ?? "", _make_model: v["make_model"] || null, _serial: v["serial"] || null, _status: v["status"] }),
    "Pump saved", () => setEditing(null));
  const canConfigure = !!station && ws.can("pumps.configure", { entityId: station.legal_entity_id, stationId: station.id });
  return (
    <div>
      <PageHeader section="Pumps & Nozzles" title="All Pumps" description={station ? `${station.code} – ${station.name}` : "Pumps of one station."}
        actions={<>
          <Button asChild variant="outline"><Link to="/pumps" search={{ view: "register" }}>Asset register</Link></Button>
          {canConfigure && <Button onClick={() => setEditing("new")}><Plus /> Add pump</Button>}
        </>} />
      {!station ? <StationChooser /> : (
        <div className="space-y-3">
          <Notice>No pump controller or automation is connected. Meter readings are entered by people and are shown as manager reported.</Notice>
          <Panel>
            <Loadable query={query}>
              {(rows) => (
                <DataTable rows={rows} rowKey={(r) => r.id} empty="No pumps yet. Add a pump, then its nozzles." minWidth={720}
                  columns={[
                    { header: "Pump", cell: (r) => <span className="font-semibold">{r.code}</span> },
                    { header: "Name", cell: (r) => r.name || "—" },
                    { header: "Make and model", cell: (r) => r.make_model ?? "—" },
                    { header: "Serial number", cell: (r) => r.serial_number ?? "—" },
                    { header: "Nozzles", cell: (r) => fuel.nozzles.filter((n) => n.pump_id === r.id).map((n) => `${n.code} (${n.product_code})`).join(", ") || "None" },
                    { header: "Status", cell: (r) => <StatusPill tone={r.status === "active" ? "success" : "neutral"}>{r.status === "active" ? "Active" : "Inactive"}</StatusPill> },
                    { header: "", align: "right", cell: (r) => (canConfigure ? <Button size="sm" variant="ghost" aria-label={`Edit pump ${r.code}`} onClick={() => setEditing(r)}><Pencil /></Button> : null) },
                  ]} />
              )}
            </Loadable>
          </Panel>
        </div>
      )}
      <FormDialog open={editing !== null} onOpenChange={(o) => !o && setEditing(null)} title={editing === "new" ? "Add pump" : "Edit pump"} description="A pump holds one or more nozzles." pending={save.isPending}
        initial={editing && editing !== "new" ? { code: editing.code, name: editing.name, make_model: editing.make_model ?? "", serial: editing.serial_number ?? "", status: editing.status } : { status: "active" }}
        onSubmit={(v) => save.mutate(v)}
        fields={[
          { name: "code", label: "Pump code", required: true, placeholder: "P1" },
          { name: "name", label: "Name" },
          { name: "make_model", label: "Make and model" },
          { name: "serial", label: "Serial number" },
          { name: "status", label: "Status", type: "select", required: true, options: [{ value: "active", label: "Active" }, { value: "inactive", label: "Inactive" }] },
        ]} />
    </div>
  );
}
