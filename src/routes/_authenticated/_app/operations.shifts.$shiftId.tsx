import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ChevronLeft, FileUp, Plus } from "lucide-react";
import { toast } from "sonner";

import { useWorkspace } from "@/lib/workspace";
import { useLanguage } from "@/lib/language-context";
import {
  attachEvidence, db, DECIMAL, EVENT_TYPE, EVIDENCE_SUBJECT, evidenceUrl, fuelOverviewQuery, list, MONEY_CATEGORY, newKey, NON_SALE_KIND, nowLocal, rpc, toIso, type OverviewNozzle, type ShiftCalc,
} from "@/lib/ops";
import { formatAmount, formatDate, formatDateTime, formatMoney, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, PageHeader, Panel, StatusPill } from "@/components/app/page";
import { CalcView } from "@/components/app/calc-view";
import { Connectivity, DataTable, DecideButtons, FormDialog, Loadable, Notice, ReconStatus, ShiftStatus, useAct, usePeople, type Field } from "@/components/app/ops";
import { TankInput } from "@/components/app/tank-input";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";

export const Route = createFileRoute("/_authenticated/_app/operations/shifts/$shiftId")({
  head: () => pageHead("Shift report", "Readings, records, reconciliation, review and history of one shift."),
  component: ShiftPage,
});

interface Shift {
  id: string; organization_id: string; legal_entity_id: string; station_id: string; business_date: string; name: string; status: string;
  opened_at: string; opened_by: string; submitted_at: string | null; submitted_by: string | null; reviewed_by: string | null; approved_at: string | null;
  opening_notes: string | null; report_version: number; needs_rereconciliation: boolean; is_late: boolean;
}
/** Cash and sales fields of a shift, and its reconciliation runs, as the server allows this person to see them. */
interface ShiftViewData {
  can: { sales: boolean; cash: boolean };
  money: { opening_float?: string; float_note?: string | null; counted_cash?: string | null; fiscal_total?: string | null; fiscal_reference?: string | null; variance_explanation?: string | null };
  runs: Run[];
}
interface Reading { id: string; nozzle_id: string; kind: string; reading: string; taken_at: string; fuel_price_id: string | null; carried_from: string | null }
interface TankReading { id: string; tank_id: string; kind: string; method: string; dip_mm: string | null; volume_litres: string; taken_at: string }
interface Money { id: string; category: string; amount: string; counterparty: string | null; reference: string | null; note: string | null; authorized_by_name: string | null; verification: string; recorded_at: string; recorded_by: string | null; voided_at: string | null; void_reason: string | null; decision: string | null; decided_by: string | null; decision_reason: string | null }
interface NonSale { id: string; nozzle_id: string; kind: string; litres: string; reason: string; authorized_by_name: string; occurred_at: string; voided_at: string | null }
interface History { id: string; from_status: string | null; to_status: string; report_version: number; actor_id: string | null; reason: string | null; created_at: string }
interface Approval { id: string; action: string; actor_id: string; reason: string | null; created_at: string }
interface Run { id: string; report_version: number; run_version: number; computed_at: string; overall_status: string; is_current: boolean; result: ShiftCalc }
interface Evidence { id: string; subject_type: string; subject_id: string; storage_path: string; file_name: string; mime_type: string; size_bytes: number; uploaded_at: string; uploaded_by: string; note: string | null }
const NEEDS_DECISION = ["sale_discount", "cash_expense", "cash_refund"];
interface Price { id: string; product_id: string; price_per_litre: string; effective_from: string }
interface CaseRow { id: string; case_type: string; severity: string; status: string; title: string }

const shiftQuery = (orgId: string, id: string) => ({
  queryKey: ["ops", "shift", orgId, id] as const,
  queryFn: async () => {
    const { data: shift, error } = await db.from("shifts")
      .select("id, organization_id, legal_entity_id, station_id, business_date, name, status, opened_at, opened_by, submitted_at, submitted_by, reviewed_by, approved_at, opening_notes, report_version, needs_rereconciliation, is_late")
      .eq("organization_id", orgId).eq("id", id).maybeSingle();
    if (error) throw new Error(error.message);
    if (!shift) return null;
    const s = shift as Shift;
    const [nozzleIds, readings, tankReadings, money, nonSale, history, approvals, view, staff, prices, cases] = await Promise.all([
      list<{ nozzle_id: string }>(db.from("shift_nozzles").select("nozzle_id").eq("shift_id", id)),
      list<Reading>(db.from("pump_readings").select("id, nozzle_id, kind, reading::text, taken_at, fuel_price_id, carried_from").eq("shift_id", id).order("taken_at")),
      list<TankReading>(db.from("tank_readings").select("id, tank_id, kind, method, dip_mm::text, volume_litres::text, taken_at").eq("shift_id", id).order("taken_at")),
      list<Money>(db.from("shift_money_records").select("id, category, amount::text, counterparty, reference, note, authorized_by_name, verification, recorded_at, recorded_by, voided_at, void_reason, decision, decided_by, decision_reason").eq("shift_id", id).order("recorded_at")),
      list<NonSale>(db.from("non_sale_dispensing").select("id, nozzle_id, kind, litres::text, reason, authorized_by_name, occurred_at, voided_at").eq("shift_id", id).order("occurred_at")),
      list<History>(db.from("shift_status_history").select("id, from_status, to_status, report_version, actor_id, reason, created_at").eq("shift_id", id).order("created_at")),
      list<Approval>(db.from("approvals").select("id, action, actor_id, reason, created_at").eq("subject_type", "shift").eq("subject_id", id).order("created_at")),
      rpc<ShiftViewData>("shift_view", { _shift: id }),
      list<{ id: string; person_name: string; duty: string }>(db.from("shift_assignments").select("id, person_name, duty").eq("shift_id", id)),
      list<Price>(db.from("fuel_prices").select("id, product_id, price_per_litre::text, effective_from").eq("station_id", s.station_id).gt("effective_from", s.opened_at).order("effective_from")),
      list<CaseRow>(db.from("discrepancy_cases").select("id, case_type, severity, status, title").eq("source_type", "shift").eq("source_id", id)),
    ]);
    // evidence is linked to one record each: the shift itself, a reading, a money entry, the cash count or the fiscal report
    const subjects = [id, ...readings.map((r) => r.id), ...tankReadings.map((r) => r.id), ...money.map((r) => r.id)];
    const evidence = await list<Evidence>(db.from("evidence_files").select("id, subject_type, subject_id, storage_path, file_name, mime_type, size_bytes, uploaded_at, uploaded_by, note").eq("station_id", s.station_id).in("subject_id", subjects).order("uploaded_at"));
    return { shift: s, view, nozzleIds: nozzleIds.map((n) => n.nozzle_id), readings, tankReadings, money, nonSale, history, approvals, runs: view.runs, evidence, staff, prices, cases };
  },
});
type Bundle = NonNullable<Awaited<ReturnType<ReturnType<typeof shiftQuery>["queryFn"]>>>;

function ShiftPage() {
  const { org } = useWorkspace();
  const { shiftId } = Route.useParams();
  const query = useQuery(shiftQuery(org.id, shiftId));
  return (
    <div>
      <Link to="/operations/shifts" className="mb-2 inline-flex items-center gap-1 text-sm font-medium text-muted-foreground hover:text-foreground"><ChevronLeft className="size-4" /> Shift History</Link>
      <Loadable query={query} height="h-96">
        {(b) => (b ? <ShiftView b={b} /> : <EmptyState title="Shift not found" description="This shift does not exist or belongs to a station you cannot see." />)}
      </Loadable>
    </div>
  );
}

function ShiftView({ b }: { b: Bundle }) {
  const ws = useWorkspace();
  const who = usePeople();
  const { shift } = b;
  const station = ws.stations.find((s) => s.id === shift.station_id);
  const scope = { entityId: shift.legal_entity_id, stationId: shift.station_id };
  const editable = ["open", "closing", "correction_requested"].includes(shift.status);
  const canRecord = editable && (ws.can("operations.update", scope) || ws.can("operations.create", scope));
  const canMoney = editable && (ws.can("cash.create", scope) || ws.can("sales.create", scope));
  const current = b.runs.find((r) => r.is_current);
  const fuel = useQuery(fuelOverviewQuery(ws.org.id, null, shift.station_id));
  const nozzles = (fuel.data?.nozzles ?? []).filter((n) => b.nozzleIds.includes(n.id));
  const nozzleName = (id: string) => { const n = nozzles.find((x) => x.id === id); return n ? `${n.pump_code} / ${n.code}` : "Nozzle"; };

  return (
    <div>
      <PageHeader section="Fuel Operations" title={`${shift.name} — ${formatDate(shift.business_date)}`}
        description={`${station ? `${station.code} – ${station.name}` : "Station"}. Opened ${formatDateTime(shift.opened_at, ws.org.timezone)} by ${who(shift.opened_by)}. Report version ${shift.report_version}.`}
        actions={<><Connectivity /><ShiftStatus status={shift.status} />{shift.is_late && <StatusPill tone="warning">Late</StatusPill>}</>} />
      {shift.status === "correction_requested" && <div className="mb-3"><Notice tone="danger">A reviewer sent this report back: {[...b.history].reverse().find((h) => h.to_status === "correction_requested")?.reason ?? "see history"}. Correct it and submit again; the earlier version is kept.</Notice></div>}
      {shift.needs_rereconciliation && <div className="mb-3"><Notice tone="warning">An earlier shift was corrected after this report was submitted. Reconcile it again on the Review tab before it is approved.</Notice></div>}
      {b.cases.length > 0 && (
        <div className="mb-3 flex flex-wrap gap-2">
          {b.cases.map((c) => <Link key={c.id} to="/assurance/cases/$caseId" params={{ caseId: c.id }} className="rounded-full border bg-card px-3 py-1 text-xs font-semibold hover:border-gold">Case: {c.title} · {c.status}</Link>)}
        </div>
      )}
      <Tabs defaultValue={editable ? (shift.status === "open" ? "records" : "closing") : "reconciliation"}>
        <TabsList className="mb-3 h-auto flex-wrap justify-start">
          <TabsTrigger value="records">During the shift</TabsTrigger>
          <TabsTrigger value="closing">Closing</TabsTrigger>
          <TabsTrigger value="reconciliation">Reconciliation</TabsTrigger>
          <TabsTrigger value="review">Review and history</TabsTrigger>
          <TabsTrigger value="evidence">Evidence</TabsTrigger>
        </TabsList>
        <TabsContent value="records"><Records b={b} canRecord={canRecord} canMoney={canMoney} nozzles={nozzles} nozzleName={nozzleName} tanks={fuel.data?.tanks ?? []} /></TabsContent>
        <TabsContent value="closing"><Closing b={b} canRecord={canRecord} canMoney={canMoney} editable={editable} nozzles={nozzles} tanks={fuel.data?.tanks ?? []} /></TabsContent>
        <TabsContent value="reconciliation">
          {current ? (
            <div className="space-y-3">
              <p className="text-xs text-muted-foreground">Run {current.run_version} of report version {current.report_version}, calculated {formatDateTime(current.computed_at, ws.org.timezone)}. Earlier runs are kept: {b.runs.length} in total.</p>
              {current.result.formula_version !== "gofuel-verify-2" && <Notice>This run was calculated with the earlier formula ({current.result.formula_version}), before evidence was linked to single records and before the gap at opening was shown. It is kept as it was.</Notice>}
              <CalcView calc={current.result} currency={ws.org.currency} />
            </div>
          ) : <EmptyState title="Not reconciled yet" description="The reconciliation is calculated when the report is submitted. Use the Closing tab to see the calculation so far." />}
        </TabsContent>
        <TabsContent value="review"><Review b={b} /></TabsContent>
        <TabsContent value="evidence"><EvidencePanel b={b} /></TabsContent>
      </Tabs>
    </div>
  );
}

type NozzleLite = OverviewNozzle;
type TankLite = Parameters<typeof TankInput>[0]["tank"];

function Records({ b, canRecord, canMoney, nozzles, nozzleName, tanks }: { b: Bundle; canRecord: boolean; canMoney: boolean; nozzles: NozzleLite[]; nozzleName: (id: string) => string; tanks: TankLite[] }) {
  const ws = useWorkspace();
  const [dialog, setDialog] = useState<"money" | "nonsale" | "checkpoint" | null>(null);
  const [key, setKey] = useState(newKey);
  const done = () => { setDialog(null); setKey(newKey()); };
  const id = b.shift.id;
  const money = useAct((v: Record<string, string>) => rpc("record_shift_money", { _shift: id, _category: v["category"], _amount: v["amount"], _idempotency_key: key,
    _details: { counterparty: v["counterparty"], reference: v["reference"], note: v["note"], authorized_by_name: v["authorized_by_name"] } }), "Entry recorded", done);
  const nonSale = useAct((v: Record<string, string>) => rpc("record_non_sale", { _shift: id, _nozzle: v["nozzle"], _kind: v["kind"], _litres: v["litres"], _reason: v["reason"],
    _authorized_by_name: v["authorized_by_name"], _returned_to_tank: v["kind"] === "test_returned" ? v["tank"] : null, _occurred_at: toIso(v["occurred_at"] ?? ""), _idempotency_key: key }), "Non-sale dispensing recorded", done);
  const checkpoint = useAct((v: Record<string, string>) => rpc("record_pump_reading", { _shift: id, _nozzle: v["nozzle"], _kind: "checkpoint", _reading: v["reading"],
    _taken_at: toIso(v["taken_at"] ?? ""), _fuel_price_id: v["price"] && v["price"] !== "none" ? v["price"] : null }), "Checkpoint reading recorded", done);
  const voidRecord = useAct((a: { kind: string; id: string; reason: string }) => rpc("void_shift_record", { _kind: a.kind, _id: a.id, _reason: a.reason }), "Entry removed");
  const decide = useAct((a: { id: string; approve: boolean; reason: string }) => rpc("decide_shift_money", { _record: a.id, _approve: a.approve, _reason: a.reason }), "Decision recorded");
  const who = usePeople();
  const scope = { entityId: b.shift.legal_entity_id, stationId: b.shift.station_id };
  const editable = ["open", "closing", "correction_requested"].includes(b.shift.status);
  const canSales = ws.can("sales.create", scope);
  const canCash = ws.can("cash.create", scope);
  const mayRemove = (category: string) => canMoney && (category.startsWith("sale_") ? canSales : canCash);
  const mayDecide = (r: Money) => editable && !r.voided_at && r.decision === null && NEEDS_DECISION.includes(r.category) && r.recorded_by !== ws.user.id
    && (r.category === "sale_discount" ? ws.can("sales.approve", scope) : r.category === "cash_expense" ? ws.can("cash.approve", scope) || ws.can("expenses.approve", scope) : ws.can("cash.approve", scope));
  const decisionText = (r: Money) => (!NEEDS_DECISION.includes(r.category) ? null
    : r.decision === "approved" ? `Approved by ${who(r.decided_by)}`
    : r.decision === "rejected" ? `Rejected by ${who(r.decided_by)}: ${r.decision_reason ?? ""} — left out of the figures`
    : "Declared, not yet approved");
  const [voiding, setVoiding] = useState<{ kind: string; id: string } | null>(null);
  const nozzleOptions = nozzles.map((n) => ({ value: n.id, label: `${n.pump_code} / ${n.code} — ${n.product_name}` }));
  const needs = (keys: string[]) => (v: Record<string, string>) => keys.includes(v["category"] ?? "");
  const moneyFields: Field[] = [
    { name: "category", label: "What is it", type: "select", required: true, options: Object.entries(MONEY_CATEGORY).filter(([value]) => (value.startsWith("sale_") ? canSales : canCash)).map(([value, label]) => ({ value, label })) },
    { name: "amount", label: "Amount", unit: ws.org.currency, type: "decimal", required: true },
    { name: "counterparty", label: "Customer", required: true, show: needs(["sale_credit", "debtor_collection_cash", "debtor_collection_electronic", "prepayment_cash", "prepayment_electronic"]) },
    { name: "reference", label: "Slip, batch or transfer reference", required: true, show: needs(["cash_deposit", "cash_transfer_in", "cash_transfer_out"]) },
    { name: "reference", label: "Provider or batch reference", show: needs(["sale_mobile_money", "sale_card", "sale_bank_transfer", "debtor_collection_electronic", "prepayment_electronic"]) },
    { name: "note", label: "Description", required: true, show: needs(["cash_expense", "cash_refund", "sale_discount"]) },
    { name: "authorized_by_name", label: "Who authorised it (name, as told to you)", required: true, hint: "A name typed here is a declaration. The entry counts as approved only when a second signed-in person with the approval right approves it.", show: needs(["cash_expense", "cash_refund", "sale_discount"]) },
  ];
  const checkpoints = b.readings.filter((r) => r.kind === "checkpoint");

  return (
    <div className="space-y-4">
      {(canRecord || canMoney) && (
        <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
          {canMoney && <Button className="h-12" onClick={() => setDialog("money")}><Plus /> Money entry</Button>}
          {canRecord && <Button className="h-12" variant="outline" onClick={() => setDialog("nonsale")}><Plus /> Non-sale dispensing</Button>}
          {canRecord && <Button className="h-12" variant="outline" onClick={() => setDialog("checkpoint")}><Plus /> Meter checkpoint</Button>}
        </div>
      )}
      {!canMoney && canRecord && <Notice>Your role records meter readings, tank readings and non-sale dispensing. Cash, sales by payment type, deposits and expenses are entered by a cashier or manager.</Notice>}
      <Notice>Deliveries and transfers are recorded under Fuel Inventory, and incidents under Daily Operations; they are tied to this shift by their time. Credit sales are declarations with a named customer; credit limits and invoicing arrive with customer accounts in Phase 4.</Notice>
      {!b.view.can.sales && !b.view.can.cash ? (
        <Panel title="Money entries"><p className="py-4 text-sm text-muted-foreground">Sales, cash, deposits, expenses and credit are not part of your role, so the money entries of this shift are not shown. Meter and tank readings are below and on the Closing tab.</p></Panel>
      ) : (
      <Panel title="Money entries" description={`Sales by payment type are declarations compared with meter sales. Collections, deposits, expenses and transfers move cash and are never counted as sales.${b.view.can.sales && b.view.can.cash ? "" : b.view.can.cash ? " Your role shows the cash entries only." : " Your role shows the sales entries only."}`}>
        <DataTable rows={b.money} rowKey={(r) => r.id} empty="No money entries yet." minWidth={900}
          columns={[
            { header: "Entry", cell: (r) => <span className={r.voided_at ? "text-muted-foreground line-through" : "font-medium"}>{MONEY_CATEGORY[r.category] ?? r.category}</span> },
            { header: "Amount", align: "right", cell: (r) => formatAmount(r.amount) },
            { header: "Details", cell: (r) => [r.counterparty, r.reference, r.note, r.authorized_by_name ? `authoriser named: ${r.authorized_by_name}` : null].filter(Boolean).join(" · ") || "—" },
            { header: "Approval", cell: (r) => { const t = decisionText(r); return r.voided_at || !t ? "—" : <StatusPill tone={r.decision === "approved" ? "success" : r.decision === "rejected" ? "danger" : "warning"}>{t}</StatusPill>; } },
            { header: "Verification", cell: (r) => (r.voided_at ? `Removed: ${r.void_reason}` : b.evidence.some((e) => e.subject_type === "money_record" && e.subject_id === r.id) ? "Evidence attached to this entry" : r.verification === "awaiting_verification" ? "Awaiting independent verification" : "Manager reported") },
            { header: "", align: "right", cell: (r) => (
              <div className="flex flex-col items-end gap-1">
                {mayDecide(r) && <DecideButtons pending={decide.isPending} onDecide={(approve, reason) => decide.mutate({ id: r.id, approve, reason })} />}
                {mayRemove(r.category) && !r.voided_at && r.decision === null ? <Button size="sm" variant="ghost" onClick={() => setVoiding({ kind: "money", id: r.id })}>Remove</Button> : null}
              </div>) },
          ]} />
      </Panel>
      )}
      <Panel title="Non-sale dispensing" description="Litres that passed the meter without being sold. Only a test returned to the tank goes back into book stock.">
        <DataTable rows={b.nonSale} rowKey={(r) => r.id} empty="No non-sale dispensing recorded." minWidth={720}
          columns={[
            { header: "Nozzle", cell: (r) => nozzleName(r.nozzle_id) },
            { header: "Type", cell: (r) => <span className={r.voided_at ? "text-muted-foreground line-through" : ""}>{NON_SALE_KIND[r.kind] ?? r.kind}</span> },
            { header: "Litres", align: "right", cell: (r) => formatQuantity(r.litres) },
            { header: "Reason", cell: (r) => `${r.reason} — authorized by ${r.authorized_by_name}` },
            { header: "", align: "right", cell: (r) => (canRecord && !r.voided_at ? <Button size="sm" variant="ghost" onClick={() => setVoiding({ kind: "non_sale", id: r.id })}>Remove</Button> : null) },
          ]} />
      </Panel>
      <Panel title="Meter checkpoints" description="A checkpoint is required on every nozzle of a product whose price changes during the shift.">
        <DataTable rows={checkpoints} rowKey={(r) => r.id} empty="No checkpoints recorded." minWidth={520}
          columns={[
            { header: "Nozzle", cell: (r) => nozzleName(r.nozzle_id) },
            { header: "Reading", align: "right", cell: (r) => formatQuantity(r.reading) },
            { header: "Time", cell: (r) => formatDateTime(r.taken_at, ws.org.timezone) },
            { header: "Price change", cell: (r) => { const p = b.prices.find((x) => x.id === r.fuel_price_id); return p ? `New price ${formatAmount(p.price_per_litre)}` : "—"; } },
          ]} />
      </Panel>

      <FormDialog open={dialog === "money"} onOpenChange={(o) => !o && setDialog(null)} title="Money entry" description="Recorded with your name and the time. It can be removed with a reason until the report is submitted."
        fields={moneyFields} initial={{ category: "sale_cash" }} pending={money.isPending} submitLabel="Record" onSubmit={(v) => money.mutate(v)} />
      <FormDialog open={dialog === "nonsale"} onOpenChange={(o) => !o && setDialog(null)} title="Non-sale dispensing" description="Tests, internal use and other authorized dispensing."
        pending={nonSale.isPending} submitLabel="Record" initial={{ kind: "test_returned", occurred_at: nowLocal(), nozzle: nozzleOptions[0]?.value ?? "" }} onSubmit={(v) => nonSale.mutate(v)}
        fields={[
          { name: "nozzle", label: "Nozzle", type: "select", required: true, options: nozzleOptions },
          { name: "kind", label: "Type", type: "select", required: true, options: Object.entries(NON_SALE_KIND).map(([value, label]) => ({ value, label })) },
          { name: "litres", label: "Litres", type: "decimal", required: true },
          { name: "tank", label: "Returned to tank", type: "select", required: true, show: (v) => v["kind"] === "test_returned",
            options: tanks.map((t) => ({ value: t.id, label: `${t.code} — ${t.product_name}` })) },
          { name: "occurred_at", label: "When", type: "datetime", required: true },
          { name: "reason", label: "Reason", required: true },
          { name: "authorized_by_name", label: "Authorized by (name)", required: true },
        ]} />
      <FormDialog open={dialog === "checkpoint"} onOpenChange={(o) => !o && setDialog(null)} title="Meter checkpoint" description="Read the meter now. When a price changes, choose the new price: the reading is then recorded at the moment the price took effect."
        pending={checkpoint.isPending} submitLabel="Record" initial={{ taken_at: nowLocal(), price: "none", nozzle: nozzleOptions[0]?.value ?? "" }} onSubmit={(v) => checkpoint.mutate(v)}
        fields={[
          { name: "nozzle", label: "Nozzle", type: "select", required: true, options: nozzleOptions },
          { name: "reading", label: "Meter reading", type: "decimal", required: true },
          { name: "price", label: "Price change", type: "select", options: [{ value: "none", label: "No price change" }, ...b.prices.map((p) => ({ value: p.id, label: `${formatAmount(p.price_per_litre)} from ${formatDateTime(p.effective_from, ws.org.timezone)}` }))] },
          { name: "taken_at", label: "Time of reading", type: "datetime", required: true, show: (v) => (v["price"] ?? "none") === "none" },
        ]} />
      <FormDialog open={voiding !== null} onOpenChange={(o) => !o && setVoiding(null)} title="Remove entry" description="The entry stays visible as removed, with your reason." pending={voidRecord.isPending} submitLabel="Remove"
        fields={[{ name: "reason", label: "Reason", type: "textarea", required: true }]}
        onSubmit={(v) => { if (voiding) voidRecord.mutate({ ...voiding, reason: v["reason"] ?? "" }); setVoiding(null); }} />
    </div>
  );
}

function Closing({ b, canRecord, canMoney, editable, nozzles, tanks }: { b: Bundle; canRecord: boolean; canMoney: boolean; editable: boolean; nozzles: NozzleLite[]; tanks: TankLite[] }) {
  const ws = useWorkspace();
  const { shift } = b;
  const { t } = useLanguage();
  const scope = { entityId: shift.legal_entity_id, stationId: shift.station_id };
  const reading = (nozzle: string, kind: string) => b.readings.find((r) => r.nozzle_id === nozzle && r.kind === kind)?.reading ?? "";
  const [meters, setMeters] = useState<Record<string, string>>(() => Object.fromEntries(nozzles.map((n) => [n.id, reading(n.id, "closing")])));
  const tankIds = [...new Set([...b.tankReadings.map((t) => t.tank_id), ...nozzles.flatMap((n) => n.tanks.map((t) => t.tank_id))])];
  const shiftTanks = tanks.filter((t) => tankIds.includes(t.id));
  const tankValue = (id: string) => { const r = b.tankReadings.find((t) => t.tank_id === id && t.kind === "closing"); return r ? (r.method === "dip" ? (r.dip_mm ?? "") : r.volume_litres) : ""; };
  const [dips, setDips] = useState<Record<string, string>>(() => Object.fromEntries(tankIds.map((id) => [id, tankValue(id)])));
  const m = b.view.money;
  const [cash, setCash] = useState(m.counted_cash ?? "");
  const [fiscal, setFiscal] = useState(m.fiscal_total ?? "");
  const [fiscalRef, setFiscalRef] = useState(m.fiscal_reference ?? "");
  const [explanation, setExplanation] = useState(m.variance_explanation ?? "");
  const seesMoney = b.view.can.cash || b.view.can.sales;
  const [confirmed, setConfirmed] = useState(false);

  const [metersDirty, setMetersDirty] = useState(false);
  const [tanksDirty, setTanksDirty] = useState(false);
  const [cashDirty, setCashDirty] = useState(false);
  const unsaved = metersDirty || tanksDirty || cashDirty;
  const saveMeters = useAct(async () => {
    for (const n of nozzles) {
      const v = (meters[n.id] ?? "").trim();
      if (!v && reading(n.id, "closing")) throw new Error(`Enter a closing reading for nozzle ${n.code}; saved readings cannot be cleared here.`);
      if (!v || v === reading(n.id, "closing")) continue;
      if (!DECIMAL.test(v)) throw new Error(`Enter a number for nozzle ${n.code}`);
      await rpc("record_pump_reading", { _shift: shift.id, _nozzle: n.id, _kind: "closing", _reading: v, _taken_at: new Date().toISOString() });
    }
  }, "Closing meter readings saved", () => setMetersDirty(false));
  const saveTanks = useAct(async () => {
    for (const t of shiftTanks) {
      const v = (dips[t.id] ?? "").trim();
      if (!v && tankValue(t.id)) throw new Error(`Enter a closing reading for tank ${t.code}; saved readings cannot be cleared here.`);
      if (!v || v === tankValue(t.id)) continue;
      if (!DECIMAL.test(v)) throw new Error(`Enter a number for tank ${t.code}`);
      await rpc("record_shift_tank_reading", { _shift: shift.id, _tank: t.id, _reading: t.measurement_method === "manual_dip" ? { dip_mm: v } : { volume_litres: v } });
    }
  }, "Tank readings saved", () => setTanksDirty(false));
  const saveCash = useAct(() => {
    if (cash.trim() && !DECIMAL.test(cash.trim())) throw new Error("Enter the counted cash as a number");
    if (fiscal.trim() && !DECIMAL.test(fiscal.trim())) throw new Error("Enter the fiscal total as a number");
    return rpc("set_shift_closing", { _shift: shift.id, _counted_cash: cash.trim() || null, _fiscal_total: fiscal.trim() || null, _fiscal_reference: fiscalRef, _variance_explanation: explanation });
  }, "Cash count and explanation saved", () => setCashDirty(false));
  const preview = useQuery({ queryKey: ["ops", "shift-preview", shift.id], enabled: editable, queryFn: () => rpc<ShiftCalc>("shift_preview", { _shift: shift.id }) });
  const submit = useAct(() => rpc("shift_submit", { _shift: shift.id }), "Report submitted for review");
  const canSubmit = ws.can("operations.submit", scope);
  const saving = saveMeters.isPending || saveTanks.isPending || saveCash.isPending;

  if (!editable) return <EmptyState title="This report has been handed in" description="Its readings and records are frozen. See the Reconciliation tab for the result, or Review and history for what happened next." />;
  return (
    <div className="space-y-4">
      <Panel title={t("metersStep")} description="Read every nozzle. The opening reading was carried forward and cannot be changed here.">
        <div className="grid gap-3 sm:grid-cols-2">
          {nozzles.map((n) => (
            <div key={n.id} className="space-y-1">
              <Label htmlFor={`m-${n.id}`}>{n.pump_code} / {n.code} — {n.product_name}</Label>
              <Input id={`m-${n.id}`} className="h-14 text-xl font-bold tabular-nums" inputMode="decimal" autoComplete="off" disabled={!canRecord || saving || submit.isPending} value={meters[n.id] ?? ""} onChange={(e) => { setMetersDirty(true); setConfirmed(false); setMeters((p) => ({ ...p, [n.id]: e.target.value })); }} />
              <p className="text-xs text-muted-foreground">Opening {formatQuantity(reading(n.id, "opening"))}</p>
            </div>
          ))}
        </div>
        {canRecord && <Button className="mt-4 h-12 w-full sm:w-auto" disabled={saving || submit.isPending} onClick={() => saveMeters.mutate(undefined)}>{saveMeters.isPending ? t("saving") : t("saveMeters")}</Button>}
      </Panel>
      <Panel title={t("tanksStep")} description="Measure each tank. The reading is compared with book stock; it never replaces it.">
        <div className="grid gap-3 sm:grid-cols-2">
          {shiftTanks.map((t) => <fieldset key={t.id} disabled={!canRecord || saving || submit.isPending}><TankInput tank={t} value={dips[t.id] ?? ""} onChange={(v) => { setTanksDirty(true); setConfirmed(false); setDips((p) => ({ ...p, [t.id]: v })); }} /></fieldset>)}
        </div>
        {canRecord && <Button className="mt-4 h-12 w-full sm:w-auto" disabled={saving || submit.isPending} onClick={() => saveTanks.mutate(undefined)}>{saveTanks.isPending ? t("saving") : t("saveTanks")}</Button>}
      </Panel>
      {seesMoney ? (
      <Panel title={t("cashStep")} description="Record sales by payment type, deposits and expenses on the During the shift tab first.">
        <div className="grid gap-3 sm:grid-cols-2">
          <div className="space-y-1">
            <Label htmlFor="cc">Cash counted at closing ({ws.org.currency})</Label>
            <Input id="cc" className="h-14 text-xl font-bold tabular-nums" inputMode="decimal" autoComplete="off" disabled={!canMoney || saving || submit.isPending} value={cash} onChange={(e) => { setCashDirty(true); setConfirmed(false); setCash(e.target.value); }} />
            <p className="text-xs text-muted-foreground">Opening float {formatMoney(m.opening_float, ws.org.currency)}{m.float_note ? ` — ${m.float_note}` : ""}.</p>
          </div>
          <div className="space-y-1">
            <Label htmlFor="ft">Fiscal sales total — leave empty if not available</Label>
            <Input id="ft" className="h-14 text-xl font-bold tabular-nums" inputMode="decimal" autoComplete="off" disabled={!canMoney || saving || submit.isPending} value={fiscal} onChange={(e) => { setCashDirty(true); setConfirmed(false); setFiscal(e.target.value); }} />
            <Input className="h-11" placeholder="Fiscal report reference" aria-label="Fiscal report reference" disabled={!canMoney || saving || submit.isPending} value={fiscalRef} onChange={(e) => { setCashDirty(true); setConfirmed(false); setFiscalRef(e.target.value); }} />
          </div>
          <div className="space-y-1 sm:col-span-2">
            <Label htmlFor="ex">Explanation of any variance — required when the calculation shows a discrepancy</Label>
            <Textarea id="ex" rows={3} disabled={!canMoney || saving || submit.isPending} value={explanation} onChange={(e) => { setCashDirty(true); setConfirmed(false); setExplanation(e.target.value); }} />
          </div>
        </div>
        {canMoney && <Button className="mt-4 h-12 w-full sm:w-auto" disabled={saving || submit.isPending} onClick={() => saveCash.mutate(undefined)}>{saveCash.isPending ? t("saving") : t("saveCash")}</Button>}
      </Panel>
      ) : <Panel title={t("cashStep")}><p className="py-2 text-sm text-muted-foreground">The cash count and fiscal total are entered by a cashier or manager; they are not part of your role and are not shown to you. Your meter and tank readings above are saved.</p></Panel>}
      <Panel title={t("reviewStep")} description="The calculation below is made by the database from what has been saved.">
        {unsaved && <Notice tone="warning">{t("unsaved")}</Notice>}
        <Loadable query={preview}>
          {(calc) => (calc.ok ? (
            <div className="space-y-4">
              <CalcView calc={calc} currency={ws.org.currency} />
              {calc.has_discrepancy && <Notice tone="warning">There are differences outside the station's tolerance. You can still submit: a case will be opened for each so it can be reviewed. A difference is not an accusation.</Notice>}
              {canSubmit ? (
                <div className="space-y-3">
                  <label className="flex items-start gap-3 rounded-lg border p-3 text-sm">
                    <Checkbox className="mt-0.5 size-5" checked={confirmed} disabled={unsaved || saving || preview.isFetching || submit.isPending} onCheckedChange={(c) => setConfirmed(c === true)} />
                    <span>I confirm the readings, cash count and records of this shift are complete and correct to my knowledge. After submission they are frozen and go to a reviewer.</span>
                  </label>
                  <Button className="h-14 w-full text-base sm:w-auto sm:px-8" disabled={!confirmed || unsaved || saving || preview.isFetching || submit.isPending} onClick={() => submit.mutate(undefined)}>{submit.isPending ? t("submitting") : t("submit")}</Button>
                </div>
              ) : <Notice>Submitting the report needs a station manager or supervisor.</Notice>}
            </div>
          ) : <Notice tone="warning"><b>Not ready to submit.</b> {calc.problem}</Notice>)}
        </Loadable>
      </Panel>
    </div>
  );
}

function Review({ b }: { b: Bundle }) {
  const ws = useWorkspace();
  const who = usePeople();
  const { shift } = b;
  const scope = { entityId: shift.legal_entity_id, stationId: shift.station_id };
  const canApprove = ws.can("operations.approve", scope);
  const canSubmit = ws.can("operations.submit", scope);
  const [dialog, setDialog] = useState<"approve" | "correct" | "reopen" | "approve_reopen" | null>(null);
  const done = () => setDialog(null);
  const begin = useAct(() => rpc("shift_begin_review", { _shift: shift.id }), "Report taken for review");
  const review = useAct((a: { decision: string; reason: string }) => rpc("shift_review", { _shift: shift.id, _decision: a.decision, _reason: a.reason }), "Decision recorded", done);
  const reopenRequest = useAct((reason: string) => rpc("request_shift_reopen", { _shift: shift.id, _reason: reason }), "Reopening requested", done);
  const reopenApprove = useAct((reason: string) => rpc("approve_shift_reopen", { _shift: shift.id, _reason: reason }), "Report reopened for correction", done);
  const rerun = useAct(() => rpc("shift_rereconcile", { _shift: shift.id }), "Reconciled again");
  const reviewable = ["submitted", "under_review"].includes(shift.status);
  const pendingReopen = shift.status === "approved" && b.approvals.some((a) => a.action === "reopen_requested" && (!shift.approved_at || a.created_at >= shift.approved_at));
  const mine = shift.submitted_by === ws.user.id;
  const current = b.runs.find((r) => r.is_current);

  return (
    <div className="space-y-4">
      <Panel title="Review" description="A report is reviewed by someone other than the person who submitted it. Approval is operational: nothing is posted to the financial ledger.">
        <div className="flex flex-wrap items-center gap-2">
          <ShiftStatus status={shift.status} /><ReconStatus status={current?.overall_status} />
          {shift.status === "approved" && <StatusPill tone="gold">Approved operationally, awaiting accounting</StatusPill>}
        </div>
        <div className="mt-3 flex flex-wrap gap-2">
          {reviewable && canApprove && !mine && shift.status === "submitted" && <Button variant="outline" disabled={begin.isPending} onClick={() => begin.mutate(undefined)}>Start review</Button>}
          {reviewable && canApprove && !mine && <Button onClick={() => setDialog("approve")}>Approve</Button>}
          {reviewable && canApprove && !mine && <Button variant="outline" onClick={() => setDialog("correct")}>Request correction</Button>}
          {shift.needs_rereconciliation && reviewable && (canApprove || canSubmit) && <Button variant="outline" disabled={rerun.isPending} onClick={() => rerun.mutate(undefined)}>Reconcile again</Button>}
          {shift.status === "approved" && (canSubmit || canApprove) && !pendingReopen && <Button variant="outline" onClick={() => setDialog("reopen")}>Request reopening for correction</Button>}
          {pendingReopen && canApprove && <Button onClick={() => setDialog("approve_reopen")}>Approve reopening</Button>}
        </div>
        {reviewable && mine && canApprove && <p className="mt-3 text-sm text-muted-foreground">You submitted this report, so someone else must review it.</p>}
        {pendingReopen && <p className="mt-3 text-sm text-muted-foreground">A reopening has been requested and waits for approval by a different person.</p>}
        {shift.status === "locked" && <p className="mt-3 text-sm text-muted-foreground">The daily report is approved, so this shift is locked: it cannot be changed, reopened or reconciled again. A late correction needs a separately authorised correction with a new version and a new approval, which is not available yet.</p>}
        {shift.status === "approved" && <p className="mt-3 text-sm text-muted-foreground">An approved report is not recalculated in place. To change it, request a reopening: its queued accounting events are withdrawn (kept as superseded), it is corrected, reconciled and approved again, and later reports of the station are reconciled again.</p>}
      </Panel>
      <Panel title="Opening details">
        <dl className="grid grid-cols-[auto_minmax(0,1fr)] gap-x-4 gap-y-1.5 text-sm">
          <dt className="text-muted-foreground">On duty</dt><dd>{b.staff.map((s) => `${s.person_name} (${s.duty})`).join(", ") || "—"}</dd>
          {b.view.can.cash && <><dt className="text-muted-foreground">Opening float</dt><dd className="tabular-nums">{formatMoney(b.view.money.opening_float, ws.org.currency)}{b.view.money.float_note ? ` — ${b.view.money.float_note}` : ""}</dd></>}
          <dt className="text-muted-foreground">Notes</dt><dd>{shift.opening_notes ?? "—"}</dd>
          {(b.view.can.cash || b.view.can.sales) && <><dt className="text-muted-foreground">Explanation</dt><dd>{b.view.money.variance_explanation ?? "—"}</dd></>}
        </dl>
      </Panel>
      <Panel title="History" description="Every change of status, with who and when. History cannot be edited.">
        <DataTable rows={b.history} rowKey={(r) => r.id} empty="No history." minWidth={620}
          columns={[
            { header: "When", cell: (r) => formatDateTime(r.created_at, ws.org.timezone) },
            { header: "Change", cell: (r) => <><ShiftStatus status={r.to_status} /> <span className="text-xs text-muted-foreground">version {r.report_version}</span></> },
            { header: "By", cell: (r) => who(r.actor_id) },
            { header: "Reason", cell: (r) => r.reason ?? "—" },
          ]} />
      </Panel>
      <Panel title="Decisions">
        <DataTable rows={b.approvals} rowKey={(r) => r.id} empty="No decisions yet." minWidth={560}
          columns={[
            { header: "When", cell: (r) => formatDateTime(r.created_at, ws.org.timezone) },
            { header: "Action", cell: (r) => r.action.replace(/_/g, " ") },
            { header: "By", cell: (r) => who(r.actor_id) },
            { header: "Reason", cell: (r) => r.reason ?? "—" },
          ]} />
      </Panel>
      <FormDialog open={dialog !== null} onOpenChange={(o) => !o && setDialog(null)} pending={review.isPending || reopenRequest.isPending || reopenApprove.isPending}
        title={dialog === "approve" ? "Approve report" : dialog === "correct" ? "Request correction" : dialog === "reopen" ? "Request reopening" : "Approve reopening"}
        description={dialog === "approve" ? "A reason is required when the report has unresolved discrepancies." : dialog === "correct" ? "The report goes back to the station. Its stock movements are reversed and a new version is started; the earlier version is kept."
          : "Reopening reverses the stock movements of this report, withdraws its queued accounting events and flags later shifts for re-reconciliation."}
        fields={[{ name: "reason", label: "Reason", type: "textarea", required: dialog !== "approve" && dialog !== "approve_reopen" }]}
        submitLabel={dialog === "approve" ? "Approve" : dialog === "correct" ? "Send back" : dialog === "reopen" ? "Request" : "Reopen"}
        onSubmit={(v) => {
          const reason = v["reason"] ?? "";
          if (dialog === "approve") review.mutate({ decision: "approve", reason });
          else if (dialog === "correct") review.mutate({ decision: "request_correction", reason });
          else if (dialog === "reopen") reopenRequest.mutate(reason);
          else reopenApprove.mutate(reason);
        }} />
    </div>
  );
}

function EvidencePanel({ b }: { b: Bundle }) {
  const ws = useWorkspace();
  const who = usePeople();
  const { shift } = b;
  const scope = { entityId: shift.legal_entity_id, stationId: shift.station_id };
  const can = (p: string) => ws.can(p, scope);
  const fuel = useQuery(fuelOverviewQuery(ws.org.id, null, shift.station_id));
  const nozzle = (id: string) => { const n = fuel.data?.nozzles.find((x) => x.id === id); return n ? `${n.pump_code}/${n.code}` : "nozzle"; };
  const tank = (id: string) => fuel.data?.tanks.find((x) => x.id === id)?.code ?? "tank";
  // what a file can be linked to, limited to what this person may attach evidence to
  const targets: { value: string; type: string; id: string; label: string }[] = [
    ...(can("operations.create") || can("operations.update") ? [
      { value: `shift:${shift.id}`, type: "shift", id: shift.id, label: "Shift report in general (does not raise any single source)" },
      ...b.readings.filter((r) => r.kind !== "opening").map((r) => ({ value: `pump_reading:${r.id}`, type: "pump_reading", id: r.id, label: `Meter ${r.kind} reading — ${nozzle(r.nozzle_id)} at ${formatQuantity(r.reading)}` })),
    ] : []),
    ...(can("operations.create") || can("operations.update") || can("inventory.create") ? b.tankReadings.map((r) => ({ value: `tank_reading:${r.id}`, type: "tank_reading", id: r.id, label: `Tank ${r.kind} reading — ${tank(r.tank_id)} at ${formatQuantity(r.volume_litres)} L` })) : []),
    ...(can("cash.create") ? [{ value: `cash_count:${shift.id}`, type: "cash_count", id: shift.id, label: "Cash count at closing" }] : []),
    ...(can("cash.create") || can("sales.create") ? [{ value: `fiscal_report:${shift.id}`, type: "fiscal_report", id: shift.id, label: "Fiscal report" }] : []),
    ...b.money.filter((r) => !r.voided_at && (r.category.startsWith("sale_") ? can("sales.create") : can("cash.create")))
      .map((r) => ({ value: `money_record:${r.id}`, type: "money_record", id: r.id, label: `${MONEY_CATEGORY[r.category] ?? r.category} — ${formatAmount(r.amount)}${r.reference ? ` (${r.reference})` : ""}` })),
  ];
  const [target, setTarget] = useState("");
  const chosen = targets.find((t) => t.value === target);
  const upload = useAct(async (file: File) => {
    if (!chosen) throw new Error("Choose what this file documents first");
    await attachEvidence({ orgId: shift.organization_id, stationId: shift.station_id, userId: ws.user.id, subjectType: chosen.type, subjectId: chosen.id, file });
  }, "Evidence attached");
  async function openFile(path: string) {
    try { window.open(await evidenceUrl(path), "_blank", "noopener"); } catch (e) { toast.error(e instanceof Error ? e.message : "The file could not be opened"); }
  }
  const supports = (e: Evidence) => {
    const base = EVIDENCE_SUBJECT[e.subject_type] ?? e.subject_type;
    if (e.subject_type === "pump_reading") { const r = b.readings.find((x) => x.id === e.subject_id); return r ? `${base}: ${nozzle(r.nozzle_id)} ${r.kind}` : base; }
    if (e.subject_type === "tank_reading") { const r = b.tankReadings.find((x) => x.id === e.subject_id); return r ? `${base}: ${tank(r.tank_id)} ${r.kind}` : base; }
    if (e.subject_type === "money_record") { const r = b.money.find((x) => x.id === e.subject_id); return r ? `${base}: ${MONEY_CATEGORY[r.category] ?? r.category} ${formatAmount(r.amount)}` : base; }
    return base;
  };
  return (
    <div className="space-y-4">
      <Notice tone="warning">Attach documents from a safe place: deposit slips, fiscal reports, delivery notes. Do not use an ordinary phone camera on the forecourt or near fill points.</Notice>
      <Notice>A file is linked to one record and marks only that record as "evidence attached". It supports what the station reported; it is not proof of payment and it is not independent verification. Bank, mobile money, fiscal device and tank gauge connections do not exist yet, so nothing here is independently verified.</Notice>
      <Panel title="Evidence" description="Files are private. Each link opens for two minutes and only for people who may see the record it belongs to. Files cannot be replaced or deleted.">
        {targets.length > 0 && (
          <div className="mb-4 grid gap-2 sm:grid-cols-[minmax(0,1fr)_auto] sm:items-end">
            <div className="space-y-1">
              <Label htmlFor="ev-target">What does the file document?</Label>
              <Select value={target} onValueChange={setTarget}>
                <SelectTrigger id="ev-target" className="h-11"><SelectValue placeholder="Choose a record…" /></SelectTrigger>
                <SelectContent>{targets.map((t) => <SelectItem key={t.value} value={t.value}>{t.label}</SelectItem>)}</SelectContent>
              </Select>
            </div>
            <label className={`inline-flex h-11 items-center justify-center gap-2 rounded-md px-4 text-sm font-medium ${chosen ? "cursor-pointer bg-primary text-primary-foreground" : "cursor-not-allowed bg-muted text-muted-foreground"}`}>
              <FileUp className="size-4" /> {upload.isPending ? "Uploading…" : "Attach file"}
              <input type="file" className="sr-only" accept="image/jpeg,image/png,image/webp,application/pdf" disabled={upload.isPending || !chosen}
                onChange={(e) => { const f = e.target.files?.[0]; if (f) upload.mutate(f); e.target.value = ""; }} />
            </label>
          </div>
        )}
        <DataTable rows={b.evidence} rowKey={(r) => r.id} empty="No evidence attached to this shift or its records." minWidth={680}
          columns={[
            { header: "File", cell: (r) => <button type="button" className="font-medium text-gold-deep underline-offset-2 hover:underline" onClick={() => void openFile(r.storage_path)}>{r.file_name}</button> },
            { header: "Documents", cell: (r) => supports(r) },
            { header: "Type", cell: (r) => r.mime_type.split("/")[1]?.toUpperCase() ?? r.mime_type },
            { header: "Attached", cell: (r) => `${formatDateTime(r.uploaded_at, ws.org.timezone)} by ${who(r.uploaded_by)}` },
          ]} />
      </Panel>
      <p className="text-xs text-muted-foreground">Recorded meter events: {Object.values(EVENT_TYPE).join(", ")} are kept under Pumps → Meter History.</p>
    </div>
  );
}
