import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ChevronLeft, FileUp } from "lucide-react";
import { toast } from "sonner";

import { useWorkspace } from "@/lib/workspace";
import { attachEvidence, CASE_STATE, CASE_STATUS, CASE_TYPE, db, evidenceUrl, list, rpc, toIso, VERIFICATION } from "@/lib/ops";
import { formatDateTime, formatMoney, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, Notice, useAct, usePeople } from "@/components/app/ops";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/assurance/cases/$caseId")({
  head: () => pageHead("Discrepancy case", "Details, evidence, comments and decisions of one case."),
  component: CasePage,
});

interface CaseRow {
  id: string; organization_id: string; station_id: string; legal_entity_id: string; case_type: string; severity: string; source_type: string; source_id: string; title: string; summary: string; amount: string | null; litres: string | null;
  status: string; assigned_to: string | null; response_due_at: string | null; opened_by: string | null; opened_at: string; closed_by: string | null; closed_at: string | null; closure_reason: string | null; resolution: string | null;
  original_amount: string | null; original_litres: string | null; original_severity: string | null; current_state: string; current_verification: string | null; current_checked_at: string | null; reopened_count: number; last_reopened_at: string | null;
}
const EVENT_LABEL: Record<string, string> = { opened: "Opened", recalculated: "Recalculated", awaiting_closure: "Awaiting independent closure", carried: "Gap carried forward", stale: "Figures not current", reopened: "Reopened", closed: "Closed", comment: "Comment", assigned: "Assigned", evidence: "Evidence", updated: "Updated" };
interface Event { id: string; event_type: string; actor_id: string | null; note: string | null; created_at: string }
interface Evidence { id: string; storage_path: string; file_name: string; uploaded_at: string; uploaded_by: string }

function CasePage() {
  const { caseId } = Route.useParams();
  const ws = useWorkspace();
  const who = usePeople();
  const [dialog, setDialog] = useState<"comment" | "assign" | "close" | "reopen" | null>(null);
  const done = () => setDialog(null);
  const query = useQuery({
    queryKey: ["ops", "case", ws.org.id, caseId],
    queryFn: async () => {
      const c = (await list<CaseRow>(db.from("discrepancy_cases").select("id, organization_id, station_id, legal_entity_id, case_type, severity, source_type, source_id, title, summary, amount::text, litres::text, status, assigned_to, response_due_at, opened_by, opened_at, closed_by, closed_at, closure_reason, resolution, original_amount::text, original_litres::text, original_severity, current_state, current_verification, current_checked_at, reopened_count, last_reopened_at")
        .eq("organization_id", ws.org.id).eq("id", caseId)))[0];
      if (!c) return null;
      const [events, evidence] = await Promise.all([
        list<Event>(db.from("discrepancy_case_events").select("id, event_type, actor_id, note, created_at").eq("case_id", caseId).order("created_at")),
        list<Evidence>(db.from("evidence_files").select("id, storage_path, file_name, uploaded_at, uploaded_by").eq("subject_type", "case").eq("subject_id", caseId).order("uploaded_at")),
      ]);
      return { c, events, evidence };
    },
  });
  const members = useQuery({
    queryKey: ["ops", "members", ws.org.id], enabled: dialog === "assign",
    queryFn: async () => {
      const [m, p] = await Promise.all([
        list<{ user_id: string }>(db.from("organization_members").select("user_id").eq("organization_id", ws.org.id).eq("status", "active")),
        list<{ id: string; full_name: string; email: string }>(db.from("profiles").select("id, full_name, email")),
      ]);
      return m.map((x) => { const pr = p.find((y) => y.id === x.user_id); return { value: x.user_id, label: pr?.full_name || pr?.email || "Member" }; });
    },
  });
  const comment = useAct((v: Record<string, string>) => rpc("case_comment", { _case: caseId, _note: v["note"] }), "Comment added", done);
  const assign = useAct((v: Record<string, string>) => rpc("case_assign", { _case: caseId, _assignee: v["assignee"], _due: toIso(v["due"] ?? "") }), "Reviewer assigned", done);
  const close = useAct((v: Record<string, string>) => rpc("case_close", { _case: caseId, _resolution: v["resolution"], _reason: v["reason"] }), "Case closed", done);
  const reopen = useAct((v: Record<string, string>) => rpc("case_reopen", { _case: caseId, _reason: v["reason"] }), "Case reopened", done);
  const upload = useAct(async (file: File) => {
    const c = query.data?.c;
    if (!c) return;
    await attachEvidence({ orgId: c.organization_id, stationId: c.station_id, userId: ws.user.id, subjectType: "case", subjectId: c.id, file });
  }, "Evidence attached");
  async function openFile(path: string) {
    try { window.open(await evidenceUrl(path), "_blank", "noopener"); } catch (e) { toast.error(e instanceof Error ? e.message : "The file could not be opened"); }
  }

  return (
    <div>
      <Link to="/assurance/cases" className="mb-2 inline-flex items-center gap-1 text-sm font-medium text-muted-foreground hover:text-foreground"><ChevronLeft className="size-4" /> Discrepancy Cases</Link>
      <Loadable query={query} height="h-96">
        {(b) => {
          if (!b) return <EmptyState title="Case not found" description="This case does not exist or belongs to a station you cannot see." />;
          const { c } = b;
          const scope = { entityId: c.legal_entity_id, stationId: c.station_id };
          const canDecide = ws.can("assurance.update", scope) || ws.can("operations.approve", scope);
          const canComment = canDecide || ws.can("operations.update", scope) || ws.can("inventory.update", scope);
          const st = ws.stations.find((s) => s.id === c.station_id);
          const fig = (amount: string | null, litres: string | null) => (amount != null ? formatMoney(amount, ws.org.currency) : litres != null ? `${formatQuantity(litres)} L` : "—");
          return (
            <div className="space-y-4">
              <PageHeader section="Audit & Assurance" title={c.title} description={`${CASE_TYPE[c.case_type] ?? c.case_type} · ${st ? `${st.code} – ${st.name}` : "Station"} · opened ${formatDateTime(c.opened_at, ws.org.timezone)}`}
                actions={<><StatusPill tone={c.severity === "critical" ? "danger" : c.severity === "high" ? "warning" : "neutral"}>{c.severity}</StatusPill><StatusPill tone={CASE_STATUS[c.status]?.tone ?? "neutral"}>{CASE_STATUS[c.status]?.label ?? c.status}</StatusPill></>} />
              {c.status === "awaiting_closure" && <Notice tone="warning"><b>Corrected, awaiting independent closure.</b> The latest calculation no longer shows a difference beyond tolerance. That is a corrected or changed record, not recovered money or fuel. Someone who did not raise the case must review it and close it.</Notice>}
              {c.current_state === "stale" && <Notice tone="warning">The report this case comes from is being corrected or must be reconciled again, so the figure shown as "now" is the last known one and is not current. Nothing is resolved by that.</Notice>}
              {c.current_state === "source_unavailable" && <Notice tone="warning">At the last calculation the source of this comparison was not available. The case keeps its last known figure; nothing is resolved by that.</Notice>}
              {c.reopened_count > 0 && c.status !== "closed" && <Notice tone="danger">This case was closed and has been reopened {c.reopened_count} {c.reopened_count === 1 ? "time" : "times"}, last on {formatDateTime(c.last_reopened_at, ws.org.timezone)}, because a difference beyond tolerance came back. The earlier closure is kept in the history.</Notice>}
              {c.case_type === "safety_escalation" && <Notice tone="danger"><b>Safety first.</b> Follow the site emergency procedure and arrange inspection by a qualified person. GoFuel AI records the report; it does not conclude that there is a leak.</Notice>}
              <Panel title="What was found">
                <p className="text-sm leading-relaxed">{c.summary}</p>
                <dl className="mt-4 grid grid-cols-[auto_minmax(0,1fr)] gap-x-4 gap-y-1.5 text-sm">
                  <dt className="text-muted-foreground">Original difference</dt><dd className="font-medium tabular-nums">{fig(c.original_amount, c.original_litres)} <span className="font-normal text-muted-foreground">when the case was opened{c.original_severity ? `, ${c.original_severity}` : ""}</span></dd>
                  <dt className="text-muted-foreground">Difference now</dt><dd className="font-medium tabular-nums">{fig(c.amount, c.litres)} <span className="font-normal text-muted-foreground">— {CASE_STATE[c.current_state] ?? c.current_state}{c.current_checked_at ? `, checked ${formatDateTime(c.current_checked_at, ws.org.timezone)}` : ""}</span></dd>
                  <dt className="text-muted-foreground">Verification</dt><dd>{c.current_verification ? (VERIFICATION[c.current_verification] ?? c.current_verification) : "—"}</dd>
                  <dt className="text-muted-foreground">Source</dt><dd>{c.source_type === "shift" ? <Link to="/operations/shifts/$shiftId" params={{ shiftId: c.source_id }} className="font-semibold text-gold-deep hover:underline">Shift report</Link> : c.source_type.replace(/_/g, " ")}</dd>
                  <dt className="text-muted-foreground">Reviewer</dt><dd>{c.assigned_to ? who(c.assigned_to) : "Unassigned"}</dd>
                  <dt className="text-muted-foreground">Respond by</dt><dd>{c.response_due_at ? formatDateTime(c.response_due_at, ws.org.timezone) : "—"}</dd>
                  {c.status === "closed" && <><dt className="text-muted-foreground">Closed</dt><dd>{(c.resolution ?? "").replace(/_/g, " ")} — {c.closure_reason} ({who(c.closed_by)}, {formatDateTime(c.closed_at, ws.org.timezone)})</dd></>}
                </dl>
                <div className="mt-4 flex flex-wrap gap-2">
                  {canComment && c.status !== "closed" && <Button variant="outline" onClick={() => setDialog("comment")}>Add comment</Button>}
                  {canDecide && c.status !== "closed" && <Button variant="outline" onClick={() => setDialog("assign")}>Assign reviewer</Button>}
                  {canDecide && c.status !== "closed" && c.opened_by !== ws.user.id && <Button onClick={() => setDialog("close")}>Close case</Button>}
                  {canDecide && c.status === "closed" && <Button variant="outline" onClick={() => setDialog("reopen")}>Reopen</Button>}
                </div>
                {canDecide && c.status !== "closed" && c.opened_by === ws.user.id && <p className="mt-3 text-sm text-muted-foreground">This case was raised by your own report, so someone else must close it.</p>}
              </Panel>
              <Panel title="Evidence" description="Private files linked to this case only; each link opens for two minutes. Attach only documents photographed or scanned in a safe place. Evidence supports a claim; it is not proof of payment."
                action={canComment ? (
                  <label className="inline-flex h-9 cursor-pointer items-center gap-2 rounded-md bg-primary px-3 text-sm font-medium text-primary-foreground">
                    <FileUp className="size-4" /> {upload.isPending ? "Uploading…" : "Attach file"}
                    <input type="file" className="sr-only" accept="image/jpeg,image/png,image/webp,application/pdf" disabled={upload.isPending} onChange={(e) => { const f = e.target.files?.[0]; if (f) upload.mutate(f); e.target.value = ""; }} />
                  </label>
                ) : undefined}>
                <DataTable rows={b.evidence} rowKey={(r) => r.id} empty="No evidence attached." minWidth={420}
                  columns={[
                    { header: "File", cell: (r) => <button type="button" className="font-medium text-gold-deep hover:underline" onClick={() => void openFile(r.storage_path)}>{r.file_name}</button> },
                    { header: "Attached", cell: (r) => `${formatDateTime(r.uploaded_at, ws.org.timezone)} by ${who(r.uploaded_by)}` },
                  ]} />
              </Panel>
              <Panel title="History" description="Kept permanently.">
                <DataTable rows={b.events} rowKey={(r) => r.id} empty="No history." minWidth={520}
                  columns={[
                    { header: "When", cell: (r) => formatDateTime(r.created_at, ws.org.timezone) },
                    { header: "Event", cell: (r) => (EVENT_LABEL[r.event_type] ?? r.event_type.replace(/^./, (ch) => ch.toUpperCase())) },
                    { header: "By", cell: (r) => (r.actor_id ? who(r.actor_id) : "System rule") },
                    { header: "Note", cell: (r) => r.note ?? "—" },
                  ]} />
              </Panel>
            </div>
          );
        }}
      </Loadable>
      <FormDialog open={dialog === "comment"} onOpenChange={(o) => !o && setDialog(null)} title="Add comment" description="Comments are kept in the case history." pending={comment.isPending} submitLabel="Add"
        fields={[{ name: "note", label: "Comment", type: "textarea", required: true }]} onSubmit={(v) => comment.mutate(v)} />
      <FormDialog open={dialog === "assign"} onOpenChange={(o) => !o && setDialog(null)} title="Assign reviewer" description="The reviewer must be an active member who may review this kind of case at this station." pending={assign.isPending} submitLabel="Assign"
        fields={[
          { name: "assignee", label: "Reviewer", type: "select", required: true, options: members.data ?? [] },
          { name: "due", label: "Respond by", type: "datetime", hint: "Leave empty to keep the station's standard response time." },
        ]} onSubmit={(v) => assign.mutate(v)} />
      <FormDialog open={dialog === "close"} onOpenChange={(o) => !o && setDialog(null)} title="Close case" description="Closing records how the difference was resolved. It does not change any figure; a stock correction is made with an approved adjustment." pending={close.isPending} submitLabel="Close case"
        fields={[
          { name: "resolution", label: "Resolution", type: "select", required: true, options: [...(query.data?.c.current_state === "within_tolerance" ? [{ value: "corrected_at_source", label: "Corrected at source: the record now agrees" }] : []), { value: "explained", label: "Explained" }, { value: "approved_adjustment", label: "Resolved by an approved adjustment" }, { value: "no_action_needed", label: "No action needed" }, { value: "escalated", label: "Escalated outside GoFuel AI" }] },
          { name: "reason", label: "Reason", type: "textarea", required: true },
        ]} onSubmit={(v) => close.mutate(v)} />
      <FormDialog open={dialog === "reopen"} onOpenChange={(o) => !o && setDialog(null)} title="Reopen case" description="The earlier closure stays in the history." pending={reopen.isPending} submitLabel="Reopen"
        fields={[{ name: "reason", label: "Reason", type: "textarea", required: true }]} onSubmit={(v) => reopen.mutate(v)} />
    </div>
  );
}
