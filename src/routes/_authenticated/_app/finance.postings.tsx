import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { POSTING_EVENT, POSTING_STATUS, scopeArgs, type Queue, type QueueRow } from "@/lib/finance";
import { rpc } from "@/lib/ops";
import { formatAmount, formatCount, formatDate, formatDateTime, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { cn } from "@/lib/utils";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, Notice, useAct } from "@/components/app/ops";
import { JournalDialog, NotAllowed } from "@/components/app/finance";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

const FILTERS = [["all", "All"], ["awaiting_accounting", "Awaiting posting"], ["posted", "Posted"], ["reversed", "Reversed"], ["superseded", "Replaced"]] as const;
const PAGE_SIZE = 200;

export const Route = createFileRoute("/_authenticated/_app/finance/postings")({
  validateSearch: (s: Record<string, unknown>): { status?: string; deliveries?: true; page?: number } => {
    const v = s["status"];
    const page = s["page"];
    return {
      ...(typeof v === "string" && FILTERS.some(([k]) => k === v) && v !== "all" ? { status: v } : {}),
      ...(s["deliveries"] === true ? { deliveries: true } : {}),
      ...(typeof page === "number" && Number.isInteger(page) && page > 1 && page <= 1_000_000 ? { page } : {}),
    };
  },
  head: () => pageHead("Operational Postings", "Approved shift, delivery, transfer and stock records waiting to be posted to the ledger, and those already posted."),
  component: Postings,
});

function Postings() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const allowed = ws.canAnywhere("ledger.view");
  const page = search.page ?? 1;
  const [deliverySearch, setDeliverySearch] = useState("");
  const [valueFor, setValueFor] = useState<QueueRow | null>(null);
  const [reverseFor, setReverseFor] = useState<QueueRow | null>(null);
  const [journal, setJournal] = useState<string | null>(null);
  const query = useQuery({
    queryKey: ["ops", "fin", "queue", ws.org.id, ws.entityId, ws.stationId, search.status ?? "all", page], enabled: allowed,
    queryFn: () => rpc<Queue>("posting_queue", { _org: ws.org.id, ...scopeArgs(ws.entityId, ws.stationId), ...(search.status ? { _status: search.status } : {}), _limit: PAGE_SIZE, _offset: (page - 1) * PAGE_SIZE }),
  });
  const post = useAct((a: { id: string; input: Record<string, string> }) => rpc("post_operational_event", { _event: a.id, _input: a.input }), "Posted to the ledger", () => setValueFor(null));
  const reverse = useAct((a: { id: string; reason: string }) => rpc("reverse_operational_posting", { _event: a.id, _reason: a.reason }), "Posting reversed", () => setReverseFor(null));

  const header = <PageHeader section="Finance and Accounting" title="Operational Postings" description="Records approved in operations are posted here, one by one and in date order. Nothing reaches the ledger by itself." />;
  if (!allowed) return <div>{header}<NotAllowed what="The ledger" /></div>;

  return (
    <div>
      {header}
      <div className="space-y-3">
        <Notice>
          Sales are recognised from meter readings at the prices in effect, and stock leaves at its average cost. Shortages and overs are held in
          <b> Station differences under review</b>; they are not written off and are not called a loss. Opening stock and deliveries are valued with the amount you enter from the supplier's document.
          The account mapping and these posting rules need review by a qualified accountant. <Link to="/finance/settings" className="font-semibold text-gold-deep hover:underline">Accounting settings</Link>
        </Notice>
        <div className="flex flex-wrap items-center gap-3">
          <Button type="button" variant={search.deliveries ? "default" : "outline"} aria-pressed={!!search.deliveries}
            onClick={() => void navigate({ search: ({ deliveries, ...prev }) => deliveries ? prev : { ...prev, deliveries: true } })}>
            Delivery cost review
          </Button>
          {ws.canAnywhere("suppliers.view") && <Link to="/finance/payables" className="text-sm font-semibold text-gold-deep hover:underline">Review supplier invoices</Link>}
        </div>
        {search.deliveries && (
          <div className="space-y-2">
            <Notice>Open a delivery journal to see its posted cost and any supplier document number entered at posting. Compare it with the invoice in Accounts Payable.</Notice>
            <Label htmlFor="delivery-posting-search">Find deliveries on this page</Label>
            <Input id="delivery-posting-search" type="search" className="max-w-md" value={deliverySearch}
              placeholder="Delivery note, supplier or station" onChange={(event) => setDeliverySearch(event.target.value)} />
          </div>
        )}
        <div className="flex flex-wrap gap-2" role="group" aria-label="Filter by status">
          {FILTERS.map(([key, label]) => {
            const active = (search.status ?? "all") === key;
            const count = key === "all" ? null : query.data?.counts[key];
            return (
              <Button key={key} size="sm" variant={active ? "default" : "outline"} aria-pressed={active}
                onClick={() => void navigate({ search: {
                  ...(search.deliveries ? { deliveries: true } : {}),
                  ...(key === "all" ? {} : { status: key }),
                } })}>
                {label}{count !== null && count !== undefined ? ` (${formatCount(count)})` : ""}
              </Button>
            );
          })}
        </div>
        <Panel>
          <Loadable query={query}>
            {(q) => (
              <DataTable rows={search.deliveries ? q.rows.filter((row) => row.event_type === "fuel_delivery" &&
                [row.detail, row.station_name].some((value) => value?.toLowerCase().includes(deliverySearch.trim().toLowerCase()))) : q.rows}
                rowKey={(r) => r.id} empty={search.deliveries ? "No deliveries match on this page of the posting queue." : "No operational records on this page."} minWidth={900}
                columns={[
                  { header: "Date", cell: (r) => <span className="whitespace-nowrap tabular-nums">{formatDate(r.business_date)}</span> },
                  { header: "Record", cell: (r) => <><div className="font-medium">{POSTING_EVENT[r.event_type] ?? r.event_type}</div><div className="text-xs text-muted-foreground">{r.station_name}{r.detail ? ` · ${r.detail}` : ""}</div>
                    {r.difference !== null && <div className={cn("text-xs", /[1-9]/.test(r.difference) ? "font-medium text-warning" : "text-muted-foreground")}>
                      {r.declared !== null ? `Declared ${formatAmount(r.declared)} · ` : ""}Difference {formatAmount(r.difference)}</div>}</> },
                  { header: "Litres", align: "right", cell: (r) => (r.litres ? formatQuantity(r.litres) : "") },
                  { header: "Amount", align: "right", cell: (r) => (r.amount ? formatAmount(r.amount) : "") },
                  { header: "Status", cell: (r) => {
                    const st = POSTING_STATUS[r.status] ?? { label: r.status, tone: "neutral" as const };
                    return (
                      <div className="max-w-[320px] space-y-1">
                        <StatusPill tone={st.tone}>{st.label}</StatusPill>
                        {r.block && <p className={cn("text-xs", r.block.code === "before_start" ? "text-muted-foreground" : "text-warning")}>{r.block.message}</p>}
                        {r.status === "posted" && <p className="text-xs text-muted-foreground">{r.posted_by || "—"}, {formatDateTime(r.posted_at, ws.org.timezone)}{r.posting_note ? ` · ${r.posting_note}` : ""}</p>}
                        {r.status === "reversed" && <p className="text-xs text-muted-foreground">Reversed {formatDateTime(r.reversed_at, ws.org.timezone)}: {r.reversal_reason}</p>}
                        {r.status === "superseded" && r.superseded_reason && <p className="text-xs text-muted-foreground">{r.superseded_reason}</p>}
                      </div>
                    );
                  } },
                  { header: "Journal", cell: (r) => (r.journal_entry_id
                    ? <button type="button" className="font-semibold tabular-nums text-gold-deep hover:underline" onClick={() => setJournal(r.journal_entry_id)}>{search.deliveries ? "Review journal " : ""}#{r.entry_number}</button>
                    : <span className="text-muted-foreground">—</span>) },
                  { header: "", align: "right", cell: (r) => (
                    <div className="flex justify-end gap-2">
                      {(r.status === "awaiting_accounting" || r.status === "reversed") && !r.block && r.can_post && (
                        <Button size="sm" disabled={post.isPending} onClick={() => (r.needs_value ? setValueFor(r) : post.mutate({ id: r.id, input: {} }))}>
                          {r.needs_value ? "Enter value and post" : "Post"}
                        </Button>
                      )}
                      {r.status === "posted" && r.can_reverse && <Button size="sm" variant="outline" onClick={() => setReverseFor(r)}>Reverse</Button>}
                    </div>
                  ) },
                ]} />
            )}
          </Loadable>
        </Panel>
        {(page > 1 || (query.data?.rows.length ?? 0) === PAGE_SIZE) && (
          <nav className="flex flex-wrap items-center gap-3" aria-label="Posting queue pages">
            <Button variant="outline" disabled={page <= 1}
              onClick={() => void navigate({ search: ({ page: current, ...prev }) => current && current > 2 ? { ...prev, page: current - 1 } : prev })}>Previous</Button>
            <span className="text-sm">Page {page}</span>
            <Button variant="outline" disabled={query.data?.rows.length !== PAGE_SIZE}
              onClick={() => void navigate({ search: (prev) => ({ ...prev, page: page + 1 }) })}>Next</Button>
          </nav>
        )}
      </div>

      <FormDialog open={!!valueFor} onOpenChange={(o) => { if (!o) setValueFor(null); }} pending={post.isPending} submitLabel="Post to the ledger"
        title={valueFor?.event_type === "fuel_delivery" ? "Value of this delivery" : "Value of this opening stock"}
        description={`${valueFor ? formatQuantity(valueFor.litres) : ""} L at ${valueFor?.station_name ?? ""}. Enter the total cost of this quantity from the supplier's document or your opening records. GoFuel does not assume a price.`}
        fields={[
          { name: "total_value", label: "Total value", unit: valueFor?.currency ?? "TZS", type: "decimal", required: true, hint: "Cost of the whole quantity, excluding any tax you recover." },
          ...(valueFor?.event_type === "fuel_delivery" ? [{ name: "supplier_document", label: "Supplier invoice or document number" }] : []),
        ]}
        onSubmit={(v) => { if (valueFor) post.mutate({ id: valueFor.id, input: { total_value: v["total_value"] ?? "", ...(v["supplier_document"] ? { supplier_document: v["supplier_document"] } : {}) } }); }} />
      <FormDialog open={!!reverseFor} onOpenChange={(o) => { if (!o) setReverseFor(null); }} pending={reverse.isPending} submitLabel="Reverse posting"
        title="Reverse this posting" description="A reversal journal is posted and the stock value is put back. The original journal stays on record. Later postings of the same station must be reversed first."
        fields={[{ name: "reason", label: "Reason", type: "textarea", required: true }]}
        onSubmit={(v) => { if (reverseFor) reverse.mutate({ id: reverseFor.id, reason: v["reason"] ?? "" }); }} />
      <JournalDialog id={journal} onClose={() => setJournal(null)} />
    </div>
  );
}
