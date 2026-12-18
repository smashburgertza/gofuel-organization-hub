import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { CASE_STATUS, CASE_TYPE, db, list } from "@/lib/ops";
import { formatDateTime, formatMoney, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, Loadable, Notice, stationScope, usePeople } from "@/components/app/ops";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

export const Route = createFileRoute("/_authenticated/_app/assurance/cases/")({
  validateSearch: (s: Record<string, unknown>): { show?: string; type?: string } => ({ ...(typeof s["show"] === "string" ? { show: s["show"] } : {}), ...(typeof s["type"] === "string" ? { type: s["type"] } : {}) }),
  head: () => pageHead("Open Cases", "Discrepancy cases opened by reconciliation, deliveries, transfers and incidents."),
  component: Cases,
});

interface CaseRow {
  id: string; station_id: string; legal_entity_id: string; case_type: string; severity: string; source_type: string; source_id: string; title: string; summary: string; amount: string | null; litres: string | null;
  status: string; assigned_to: string | null; response_due_at: string | null; opened_by: string | null; opened_at: string; closed_by: string | null; closed_at: string | null; closure_reason: string | null; resolution: string | null;
  original_amount: string | null; original_litres: string | null; current_state: string; reopened_count: number;
}
const GROUPS: Record<string, string[]> = { fuel: ["fuel_variance", "delivery_variance", "delivery_unverified", "transfer_mismatch", "negative_book_stock", "tank_over_safe_capacity"], cash: ["cash_variance", "sales_gap", "fiscal_mismatch"], safety: ["safety_escalation"] };

function Cases() {
  const ws = useWorkspace();
  const who = usePeople();
  const navigate = Route.useNavigate();
  const search = Route.useSearch();
  const show = search.show === "closed" || search.show === "all" || search.show === "awaiting" ? search.show : "open";
  const group = search.type && GROUPS[search.type] ? search.type : "all";
  const ids = stationScope(ws);
  const query = useQuery({
    queryKey: ["ops", "cases", ids, show, group], enabled: ids.length > 0,
    queryFn: () => {
      let q = db.from("discrepancy_cases").select("id, station_id, legal_entity_id, case_type, severity, source_type, source_id, title, summary, amount::text, litres::text, status, assigned_to, response_due_at, opened_by, opened_at, closed_by, closed_at, closure_reason, resolution, original_amount::text, original_litres::text, current_state, reopened_count").in("station_id", ids);
      if (show === "open") q = q.in("status", ["open", "assigned", "awaiting_closure"]);
      if (show === "awaiting") q = q.eq("status", "awaiting_closure");
      if (show === "closed") q = q.eq("status", "closed");
      if (group !== "all") q = q.in("case_type", GROUPS[group] ?? []);
      return list<CaseRow>(q.order("opened_at", { ascending: false }).limit(300));
    },
  });
  const station = (id: string) => ws.stations.find((s) => s.id === id)?.code ?? "—";
  const overdue = (r: CaseRow) => (r.status === "open" || r.status === "assigned") && !!r.response_due_at && new Date(r.response_due_at).getTime() < Date.now();
  const fig = (amount: string | null, litres: string | null) => (amount != null ? formatMoney(amount, ws.org.currency) : litres != null ? `${formatQuantity(litres)} L` : "—");
  return (
    <div>
      <PageHeader section="Audit & Assurance" title="Discrepancy Cases" description="One case per difference and source, however many times a report is recalculated. The original figure is kept; the figure now follows the latest calculation. A case records a difference to explain; it is not a finding against anyone."
        actions={<>
          <Select value={group} onValueChange={(v) => void navigate({ search: ({ type: _t, ...p }) => (v === "all" ? p : { ...p, type: v }) })}>
            <SelectTrigger className="h-9 w-[190px] bg-card" aria-label="Type"><SelectValue /></SelectTrigger>
            <SelectContent><SelectItem value="all">All types</SelectItem><SelectItem value="fuel">Fuel discrepancies</SelectItem><SelectItem value="cash">Cash and sales discrepancies</SelectItem><SelectItem value="safety">Safety escalations</SelectItem></SelectContent>
          </Select>
          <Select value={show} onValueChange={(v) => void navigate({ search: ({ show: _s, ...p }) => (v === "open" ? p : { ...p, show: v }) })}>
            <SelectTrigger className="h-9 w-[200px] bg-card" aria-label="Status"><SelectValue /></SelectTrigger>
            <SelectContent><SelectItem value="open">Not closed</SelectItem><SelectItem value="awaiting">Awaiting independent closure</SelectItem><SelectItem value="closed">Closed</SelectItem><SelectItem value="all">All</SelectItem></SelectContent>
          </Select>
        </>} />
      <div className="space-y-3">
        <Notice>Cases are opened by fixed rules from recorded figures. Automated investigation by AI is planned for Phase 5 and is not running.</Notice>
        <Panel>
          <Loadable query={query}>
            {(rows) => (
              <DataTable rows={rows} rowKey={(r) => r.id} empty={show === "open" ? "No open cases." : "No cases."} minWidth={1100}
                columns={[
                  { header: "Case", cell: (r) => <><Link to="/assurance/cases/$caseId" params={{ caseId: r.id }} className="font-semibold text-gold-deep hover:underline">{r.title}</Link><div className="text-xs text-muted-foreground">{CASE_TYPE[r.case_type] ?? r.case_type}</div></> },
                  { header: "Station", cell: (r) => station(r.station_id) },
                  { header: "Severity", cell: (r) => <StatusPill tone={r.severity === "critical" ? "danger" : r.severity === "high" ? "warning" : "neutral"}>{r.severity}</StatusPill> },
                  { header: "Original", align: "right", cell: (r) => fig(r.original_amount, r.original_litres) },
                  { header: "Now", align: "right", cell: (r) => <>{fig(r.amount, r.litres)}{r.current_state === "stale" || r.current_state === "source_unavailable" ? <div className="text-xs font-normal text-muted-foreground">not current</div> : null}</> },
                  { header: "Opened", cell: (r) => formatDateTime(r.opened_at, ws.org.timezone) },
                  { header: "Reviewer", cell: (r) => (r.assigned_to ? who(r.assigned_to) : "Unassigned") },
                  { header: "Respond by", cell: (r) => (r.response_due_at ? <span className={overdue(r) ? "font-semibold text-destructive" : ""}>{formatDateTime(r.response_due_at, ws.org.timezone)}</span> : "—") },
                  { header: "Status", cell: (r) => <><StatusPill tone={CASE_STATUS[r.status]?.tone ?? "neutral"}>{r.status === "closed" ? `Closed: ${(r.resolution ?? "").replace(/_/g, " ")}` : (CASE_STATUS[r.status]?.label ?? r.status)}</StatusPill>{r.reopened_count > 0 && <div className="mt-0.5 text-xs text-muted-foreground">Reopened {r.reopened_count}×</div>}</> },
                ]} />
            )}
          </Loadable>
        </Panel>
      </div>
    </div>
  );
}
