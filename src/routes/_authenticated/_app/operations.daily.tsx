import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { AlertTriangle, ArrowLeftRight, Droplets, PlayCircle, ScrollText, Truck } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { addDays, db, fuelOverviewQuery, list, newKey, rpc, toIso, nowLocal } from "@/lib/ops";
import { businessToday } from "@/lib/dates";
import { formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { Connectivity, DataTable, FormDialog, Loadable, Notice, StationChooser, useAct, useStation } from "@/components/app/ops";
import { ShiftTable, useShifts } from "@/components/app/shift-table";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/operations/daily")({
  head: () => pageHead("Daily Operations", "Today's shifts, tanks and tasks for one station."),
  component: DailyOperations,
});

interface Incident { id: string; kind: string; severity: string; description: string; occurred_at: string }

function DailyOperations() {
  const ws = useWorkspace();
  const station = useStation();
  const today = businessToday(new Date(), ws.org.timezone);
  const shifts = useShifts({ from: addDays(today, -2), to: today });
  const fuel = useQuery({ ...fuelOverviewQuery(ws.org.id, null, station?.id ?? null), enabled: !!station && (ws.canAnywhere("inventory.view") || ws.canAnywhere("operations.view")) });
  const incidents = useQuery({
    queryKey: ["ops", "incidents", station?.id], enabled: !!station,
    queryFn: () => list<Incident>(db.from("operational_incidents").select("id, kind, severity, description, occurred_at").eq("station_id", station!.id).order("occurred_at", { ascending: false }).limit(10)),
  });
  const [incidentOpen, setIncidentOpen] = useState(false);
  const [key, setKey] = useState(newKey);
  const record = useAct((v: Record<string, string>) => rpc("record_incident", {
    _station: station!.id, _shift: null, _kind: v["kind"], _severity: v["severity"], _description: v["description"], _occurred_at: toIso(v["occurred_at"] ?? ""), _idempotency_key: key,
  }), "Incident recorded", () => { setIncidentOpen(false); setKey(newKey()); });
  const scope = station ? { entityId: station.legal_entity_id, stationId: station.id } : {};

  return (
    <div>
      <PageHeader section="Fuel Operations" title="Daily Operations" description={station ? `${station.code} – ${station.name}. Business date ${today}.` : "Guided daily work for one station."} actions={<Connectivity />} />
      {!station ? <StationChooser /> : (
        <div className="space-y-4">
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-6">
            {ws.can("operations.create", scope) && <Button asChild className="h-14"><Link to="/operations/open-shift"><PlayCircle /> Open shift</Link></Button>}
            <Button asChild variant="outline" className="h-14"><Link to="/operations/close-shift"><ScrollText /> Close shift</Link></Button>
            <Button asChild variant="outline" className="h-14"><Link to="/inventory/deliveries"><Truck /> Deliveries</Link></Button>
            <Button asChild variant="outline" className="h-14"><Link to="/inventory/transfers"><ArrowLeftRight /> Transfers</Link></Button>
            <Button asChild variant="outline" className="h-14"><Link to="/operations/daily-closing"><Droplets /> Daily closing</Link></Button>
            {ws.can("operations.update", scope) && <Button variant="outline" className="h-14" onClick={() => setIncidentOpen(true)}><AlertTriangle /> Report incident</Button>}
          </div>
          <Panel title="Shifts of the last three business dates"><ShiftTable query={shifts} empty="No shifts yet. Open the first shift once the station is configured." action="Open" /></Panel>
          <Panel title="Tanks" description="Book stock is what the records say should be in the tank. The last physical reading is shown beside it and never replaces it.">
            <Loadable query={fuel}>
              {(d) => (
                <DataTable rows={d.tanks} rowKey={(r) => r.id} empty="No tanks are configured for this station." minWidth={640}
                  columns={[
                    { header: "Tank", cell: (r) => <span className="font-medium">{r.code} <span className="text-muted-foreground">{r.product_name}</span></span> },
                    { header: "Book stock L", align: "right", cell: (r) => formatQuantity(r.book_litres) },
                    { header: "Last physical L", align: "right", cell: (r) => (r.last_physical ? formatQuantity(r.last_physical.volume_litres) : "—") },
                    { header: "Read", cell: (r) => (r.last_physical ? formatDateTime(r.last_physical.taken_at, ws.org.timezone) : "No reading") },
                    { header: "Room to safe level L", align: "right", cell: (r) => formatQuantity(r.ullage_litres) },
                    { header: "", cell: (r) => (r.below_reserve ? <StatusPill tone="warning">Below minimum reserve</StatusPill> : null) },
                  ]} />
              )}
            </Loadable>
          </Panel>
          <Panel title="Recent incidents">
            <Loadable query={incidents}>
              {(rows) => (
                <DataTable rows={rows} rowKey={(r) => r.id} empty="No incidents recorded." minWidth={520}
                  columns={[
                    { header: "When", cell: (r) => formatDateTime(r.occurred_at, ws.org.timezone) },
                    { header: "Type", cell: (r) => r.kind.replace(/_/g, " ") },
                    { header: "Severity", cell: (r) => <StatusPill tone={r.severity === "critical" ? "danger" : r.severity === "high" ? "warning" : "neutral"}>{r.severity}</StatusPill> },
                    { header: "Description", cell: (r) => r.description },
                  ]} />
              )}
            </Loadable>
          </Panel>
          <Notice tone="warning">Do not use an ordinary phone on the forecourt or near fill points. Take readings on paper where required and enter them from a safe place.</Notice>
          <FormDialog open={incidentOpen} onOpenChange={setIncidentOpen} title="Report an incident" pending={record.isPending}
            description="A suspected leak immediately opens a critical safety case. Follow the site emergency procedure first."
            initial={{ kind: "equipment", severity: "medium", occurred_at: nowLocal() }} submitLabel="Record incident"
            fields={[
              { name: "kind", label: "Type", type: "select", required: true, options: [{ value: "equipment", label: "Equipment" }, { value: "safety", label: "Safety" }, { value: "suspected_leak", label: "Suspected leak" }, { value: "security", label: "Security" }, { value: "other", label: "Other" }] },
              { name: "severity", label: "Severity", type: "select", required: true, options: [{ value: "low", label: "Low" }, { value: "medium", label: "Medium" }, { value: "high", label: "High" }, { value: "critical", label: "Critical" }] },
              { name: "occurred_at", label: "When it happened", type: "datetime", required: true },
              { name: "description", label: "What happened", type: "textarea", required: true },
            ]} onSubmit={(v) => record.mutate(v)} />
        </div>
      )}
    </div>
  );
}
