import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { MAINTENANCE_EVENTS } from "@/lib/equipment-review";
import { db, EVENT_TYPE, list, newKey, nowLocal, rpc, toIso, VERIFICATION } from "@/lib/ops";
import { formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, DecideButtons, DecisionStatus, FormDialog, Loadable, Notice, stationScope, useAct, usePeople } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/pumps/meter-history")({
  validateSearch: (search: Record<string, unknown>): { view?: "maintenance"; nozzle?: string; pending?: true } => {
    if (search["view"] !== "maintenance") return {};
    const nozzle = search["nozzle"];
    return {
      view: "maintenance",
      ...(typeof nozzle === "string" && /^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$/i.test(nozzle) ? { nozzle } : {}),
      ...(search["pending"] === true ? { pending: true } : {}),
    };
  },
  head: () => pageHead("Meter History", "Opening readings, rollovers, resets, replacements and calibrations of nozzle meters."),
  component: MeterHistory,
});

interface Row { id: string; station_id: string; nozzle_id: string; event_type: string; occurred_at: string; previous_reading: string | null; new_reading: string; reason: string; reference: string | null; provenance: string; status: string; created_by: string | null; decided_by: string | null; decision_reason: string | null }

function MeterHistory() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const maintenance = search.view === "maintenance";
  const who = usePeople();
  const fuel = useFuel();
  const ids = stationScope(ws);
  const [open, setOpen] = useState(false);
  const [initial, setInitial] = useState<Record<string, string>>({});
  const [key, setKey] = useState(newKey);
  const query = useQuery({
    queryKey: ["ops", "meter-events", ws.org.id, ids, maintenance, search.nozzle, search.pending], enabled: ids.length > 0,
    queryFn: () => {
      let request = db.from("meter_events").select("id, station_id, nozzle_id, event_type, occurred_at, previous_reading::text, new_reading::text, reason, reference, provenance, status, created_by, decided_by, decision_reason")
        .eq("organization_id", ws.org.id).in("station_id", ids);
      if (maintenance) request = request.in("event_type", MAINTENANCE_EVENTS);
      if (search.nozzle) request = request.eq("nozzle_id", search.nozzle);
      if (search.pending) request = request.eq("status", "pending");
      return list<Row>(request.order("occurred_at", { ascending: false }).order("id").limit(300));
    },
  });
  const record = useAct((v: Record<string, string>) => rpc("record_meter_event", { _nozzle: v["nozzle"], _type: v["type"], _occurred_at: toIso(v["at"] ?? ""), _previous: v["previous"] || null, _new: v["new"], _reason: v["reason"], _idempotency_key: key, _reference: v["reference"] || null }),
    "Meter event recorded for approval", () => { setOpen(false); setKey(newKey()); });
  const decide = useAct((a: { id: string; approve: boolean; reason: string }) => rpc("decide_meter_event", { _event: a.id, _approve: a.approve, _reason: a.reason || null }), "Decision recorded");
  const scopeOf = (stationId: string) => { const s = ws.stations.find((x) => x.id === stationId); return { entityId: s?.legal_entity_id, stationId }; };
  const canRecord = ws.canAnywhere("pumps.create") || ws.canAnywhere("pumps.configure");

  function openEventForm() {
    const nozzle = fuel.nozzles.find((item) => item.id === search.nozzle) ?? fuel.nozzles[0];
    setInitial({ type: maintenance ? "calibration" : "opening", at: nowLocal(), nozzle: nozzle?.id ?? "" });
    setOpen(true);
  }

  return (
    <div>
      <PageHeader section={maintenance ? "Assets and Maintenance" : "Pumps & Nozzles"} title={maintenance ? "Maintenance Review" : "Meter History"}
        description={maintenance ? "Review recorded meter calibrations, replacements and resets. Up to 300 recent records in the selected scope." : "A meter reading may only go down through an approved event recorded here. Calibration records and meter replacements are kept in the same history."}
        actions={<>
          <Button asChild variant="outline"><Link to="/pumps/meter-history" search={maintenance ? {} : { view: "maintenance" }}>
            {maintenance ? "Full meter history" : "Maintenance review"}
          </Link></Button>
          {maintenance && <Button asChild variant="outline"><Link to="/pumps" search={{ view: "register" }}>Asset register</Link></Button>}
          {canRecord && <Button onClick={openEventForm}><Plus /> Record meter event</Button>}
        </>} />
      <div className="space-y-3">
        <Notice><b>Opening reading</b> sets the first reading of a new nozzle. <b>Rollover</b> needs the rollover value configured on the nozzle. <b>Reset</b> and <b>replacement</b> record the last reading of the old state and the first of the new, so litres stay continuous. An event counts only after a second person approves it.</Notice>
        {maintenance && <div className="flex flex-wrap items-center gap-3">
          <label className="flex min-h-10 items-center gap-2 text-sm">
            <input type="checkbox" checked={!!search.pending}
              onChange={(event) => {
                const checked = event.target.checked;
                void navigate({ search: ({ pending: _pending, ...prev }) => checked ? { ...prev, pending: true } : prev });
              }} />
            Awaiting approval only
          </label>
          {search.nozzle && <Link to="/pumps/meter-history" search={{ view: "maintenance", ...(search.pending ? { pending: true } : {}) }}
            className="text-sm font-semibold text-gold-deep hover:underline">Show all nozzles</Link>}
        </div>}
        <Panel>
          {ids.length === 0 ? <p className="text-sm text-muted-foreground">No stations in the selected scope.</p> : <Loadable query={query}>
            {(rows) => (
              <DataTable rows={rows} rowKey={(r) => r.id} empty={maintenance ? "No maintenance records match these filters." : "No meter events recorded."} minWidth={1000}
                columns={[
                  { header: "Time", cell: (r) => formatDateTime(r.occurred_at, ws.org.timezone) },
                  { header: "Nozzle", cell: (r) => <span className="font-medium">{fuel.nozzleName(r.nozzle_id)}</span> },
                  { header: "Event", cell: (r) => EVENT_TYPE[r.event_type] ?? r.event_type },
                  { header: "Previous", align: "right", cell: (r) => (r.previous_reading ? formatQuantity(r.previous_reading) : "—") },
                  { header: "New", align: "right", cell: (r) => formatQuantity(r.new_reading) },
                  { header: "Reason", cell: (r) => <>{r.reason}<div className="text-xs text-muted-foreground">{r.reference ? `${r.reference} · ` : ""}{VERIFICATION[r.provenance] ?? r.provenance}</div></> },
                  { header: "Status", cell: (r) => <><DecisionStatus status={r.status} /><div className="text-xs text-muted-foreground">by {who(r.created_by)}{r.decided_by ? `, decided by ${who(r.decided_by)}` : ""}{r.decision_reason ? ` · ${r.decision_reason}` : ""}</div></> },
                  { header: "", align: "right", cell: (r) => (r.status === "pending" && ws.can("pumps.approve", scopeOf(r.station_id)) && r.created_by !== ws.user.id
                    ? <DecideButtons pending={decide.isPending} onDecide={(approve, reason) => decide.mutate({ id: r.id, approve, reason })} /> : null) },
                ]} />
            )}
          </Loadable>}
        </Panel>
      </div>
      <FormDialog open={open} onOpenChange={setOpen} title="Record a meter event" description="Recorded as manager reported and held until approved." pending={record.isPending} submitLabel="Record"
        initial={initial} onSubmit={(v) => record.mutate(v)}
        fields={[
          { name: "nozzle", label: "Nozzle", type: "select", required: true, options: fuel.nozzleOptions() },
          { name: "type", label: "Event", type: "select", required: true, options: Object.entries(EVENT_TYPE).map(([value, label]) => ({ value, label })) },
          { name: "at", label: "When", type: "datetime", required: true },
          { name: "previous", label: "Last reading before the event", type: "decimal", required: true, show: (v) => v["type"] !== "opening" },
          { name: "new", label: "Reading after the event", type: "decimal", required: true },
          { name: "reason", label: "Reason", type: "textarea", required: true },
          { name: "reference", label: "Certificate or job reference" },
        ]} />
    </div>
  );
}
