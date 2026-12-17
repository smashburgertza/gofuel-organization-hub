import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { db, DECIMAL, list, parsePoints, rpc } from "@/lib/ops";
import { formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, PageHeader, Panel } from "@/components/app/page";
import { DataTable, DecideButtons, DecisionStatus, Loadable, Notice, useAct, usePeople } from "@/components/app/ops";
import { useFuel } from "@/components/app/ops-data";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Textarea } from "@/components/ui/textarea";

export const Route = createFileRoute("/_authenticated/_app/inventory/calibration")({
  validateSearch: (s: Record<string, unknown>): { tank?: string } => (typeof s["tank"] === "string" ? { tank: s["tank"] } : {}),
  head: () => pageHead("Tank Calibration", "Versioned calibration charts that convert a dip height to litres."),
  component: Calibration,
});

interface Chart { id: string; version: number; status: string; source_reference: string; notes: string | null; created_by: string | null; created_at: string; decided_by: string | null; decision_reason: string | null }
interface Point { id: string; chart_id: string; height_mm: string; volume_litres: string }

function Calibration() {
  const ws = useWorkspace();
  const who = usePeople();
  const fuel = useFuel();
  const navigate = Route.useNavigate();
  const tankId = Route.useSearch().tank;
  const tank = fuel.tanks.find((t) => t.id === tankId) ?? null;
  const [open, setOpen] = useState(false);
  const [text, setText] = useState("");
  const [source, setSource] = useState("");
  const [notes, setNotes] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [viewing, setViewing] = useState<string | null>(null);
  const [height, setHeight] = useState("");
  const charts = useQuery({
    queryKey: ["ops", "charts", tank?.id], enabled: !!tank,
    queryFn: () => list<Chart>(db.from("tank_calibration_charts").select("id, version, status, source_reference, notes, created_by, created_at, decided_by, decision_reason").eq("tank_id", tank!.id).order("version", { ascending: false })),
  });
  const shown = viewing ?? charts.data?.find((c) => c.status === "approved")?.id ?? charts.data?.[0]?.id ?? null;
  const points = useQuery({
    queryKey: ["ops", "chart-points", shown], enabled: !!shown,
    queryFn: () => list<Point>(db.from("tank_calibration_points").select("id, chart_id, height_mm::text, volume_litres::text").eq("chart_id", shown!).order("height_mm").limit(1000)),
  });
  const approvedId = charts.data?.find((c) => c.status === "approved")?.id ?? null;
  const test = useQuery({
    queryKey: ["ops", "chart-test", tank?.id, approvedId, height], enabled: !!tank && !!approvedId && DECIMAL.test(height.trim()), retry: false,
    queryFn: () => rpc<string>("tank_dip_volume", { _tank: tank!.id, _height_mm: height.trim() }),
  });
  const save = useAct((p: { height_mm: string; volume_litres: string }[]) => rpc("save_calibration_chart", { _tank: tank!.id, _points: p, _source_reference: source, _notes: notes || null }),
    "Chart saved as a draft for approval", () => { setOpen(false); setText(""); setSource(""); setNotes(""); });
  const decide = useAct((a: { id: string; approve: boolean; reason: string }) => rpc("decide_calibration_chart", { _chart: a.id, _approve: a.approve, _reason: a.reason || null }), "Decision recorded");
  const scope = tank ? { entityId: ws.stations.find((s) => s.id === tank.station_id)?.legal_entity_id, stationId: tank.station_id } : {};
  const canEdit = !!tank && (ws.can("inventory.update", scope) || ws.can("inventory.configure", scope));

  function submit() {
    const parsed = parsePoints(text);
    if (parsed.error) { setError(parsed.error); return; }
    if (!source.trim()) { setError("Enter the source of the chart"); return; }
    setError(null);
    save.mutate(parsed.points);
  }

  return (
    <div>
      <PageHeader section="Fuel Inventory" title="Tank Calibration" description="A dip height is converted to litres through the approved chart of the tank, by straight-line interpolation between two points. A height outside the chart is refused."
        actions={<>
          <Select value={tank?.id ?? ""} onValueChange={(v) => { setViewing(null); void navigate({ search: { tank: v } }); }}>
            <SelectTrigger className="h-9 w-[240px] bg-card" aria-label="Tank"><SelectValue placeholder="Choose a tank" /></SelectTrigger>
            <SelectContent>{fuel.tankOptions().map((o) => <SelectItem key={o.value} value={o.value}>{o.label}</SelectItem>)}</SelectContent>
          </Select>
          {canEdit && <Button onClick={() => setOpen(true)}><Plus /> New chart version</Button>}
        </>} />
      {!tank ? <EmptyState title="Choose a tank" description="Calibration charts are kept per tank, one version after another." /> : (
        <div className="space-y-4">
          <Panel title="Versions" description="Only one version is approved at a time. Earlier versions are kept, and each reading remembers the version that converted it.">
            <Loadable query={charts}>
              {(rows) => (
                <DataTable rows={rows} rowKey={(r) => r.id} empty="This tank has no calibration chart. Dip readings cannot be converted until one is approved." minWidth={760}
                  columns={[
                    { header: "Version", cell: (r) => <button type="button" className="font-semibold text-gold-deep hover:underline" onClick={() => setViewing(r.id)}>Version {r.version}</button> },
                    { header: "Status", cell: (r) => <DecisionStatus status={r.status} /> },
                    { header: "Source", cell: (r) => <>{r.source_reference}{r.notes && <div className="text-xs text-muted-foreground">{r.notes}</div>}</> },
                    { header: "Entered", cell: (r) => `${formatDateTime(r.created_at, ws.org.timezone)} by ${who(r.created_by)}` },
                    { header: "Decision", cell: (r) => (r.decided_by ? `${who(r.decided_by)}${r.decision_reason ? ` · ${r.decision_reason}` : ""}` : "—") },
                    { header: "", align: "right", cell: (r) => (r.status === "draft" && ws.can("inventory.approve", scope) && r.created_by !== ws.user.id
                      ? <DecideButtons pending={decide.isPending} onDecide={(approve, reason) => decide.mutate({ id: r.id, approve, reason })} /> : null) },
                  ]} />
              )}
            </Loadable>
          </Panel>
          {shown && (
            <Panel title={`Points of version ${charts.data?.find((c) => c.id === shown)?.version ?? ""}`} description="Heights in mm, volumes in litres.">
              {shown === approvedId && (
                <div className="mb-4 flex flex-wrap items-end gap-3">
                  <div className="space-y-1">
                    <Label htmlFor="test-h">Check a height (mm)</Label>
                    <Input id="test-h" className="h-10 w-40 tabular-nums" inputMode="decimal" value={height} onChange={(e) => setHeight(e.target.value)} />
                  </div>
                  <p className="pb-2 text-sm">{test.isSuccess && <>= <b>{formatQuantity(test.data)} L</b></>}{test.isError && <span className="font-medium text-destructive">{test.error.message}</span>}</p>
                </div>
              )}
              <Loadable query={points}>
                {(rows) => (
                  <DataTable rows={rows} rowKey={(r) => r.id} empty="No points." minWidth={320}
                    columns={[{ header: "Height mm", align: "right", cell: (r) => formatQuantity(r.height_mm) }, { header: "Volume L", align: "right", cell: (r) => formatQuantity(r.volume_litres) }]} />
                )}
              </Loadable>
            </Panel>
          )}
        </div>
      )}
      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent className="max-h-[92vh] overflow-y-auto sm:max-w-xl">
          <DialogHeader>
            <DialogTitle>New chart version</DialogTitle>
            <DialogDescription>Type or paste one point per line as height in mm, then volume in litres, separated by a comma, tab or space. Volumes must rise with height. The chart is a draft until someone else approves it.</DialogDescription>
          </DialogHeader>
          <div className="space-y-3">
            <div className="space-y-1"><Label htmlFor="pts">Points</Label><Textarea id="pts" rows={10} className="font-mono text-sm" value={text} onChange={(e) => setText(e.target.value)} placeholder={"0, 0\n100, 1000\n200, 2500"} /></div>
            <div className="space-y-1"><Label htmlFor="src">Source: certificate or document reference</Label><Input id="src" value={source} onChange={(e) => setSource(e.target.value)} /></div>
            <div className="space-y-1"><Label htmlFor="nts">Notes — optional</Label><Input id="nts" value={notes} onChange={(e) => setNotes(e.target.value)} /></div>
            {error && <p role="alert" className="text-sm font-medium text-destructive">{error}</p>}
            <Notice>No temperature or water correction is applied. If the tank's certificate requires one, record it in the notes for the accountant and engineer to review.</Notice>
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setOpen(false)}>Cancel</Button>
            <Button disabled={save.isPending} onClick={submit}>{save.isPending ? "Saving…" : "Save draft"}</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
}
