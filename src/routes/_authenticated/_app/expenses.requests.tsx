import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";
import { toast } from "sonner";

import { useWorkspace } from "@/lib/workspace";
import { scopeArgs } from "@/lib/finance";
import { DOC_STATUS, PAID_FROM, type ExpenseList, type ExpenseRow, type ExpenseSetup } from "@/lib/money";
import { rpc } from "@/lib/ops";
import { formatCount, formatDate } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, DecideButtons, FormDialog, Loadable, Notice, useAct } from "@/components/app/ops";
import { Amount, EntityChooser, JournalDialog, NotAllowed, useEntity } from "@/components/app/finance";
import { ApprovalNote, DocStatus, noneOption, pick, ReasonButton } from "@/components/app/money";
import { Button } from "@/components/ui/button";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

interface Search { status?: string }
export const Route = createFileRoute("/_authenticated/_app/expenses/requests")({
  validateSearch: (s: Record<string, unknown>): Search => { const v = s["status"]; return typeof v === "string" && v in DOC_STATUS ? { status: v } : {}; },
  head: () => pageHead("Expense Requests", "Record an expense, send it for approval and post it to the ledger."),
  component: ExpenseRequests,
});

function ExpenseRequests() {
  const ws = useWorkspace();
  const entity = useEntity();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const allowed = ws.canAnywhere("expenses.view");
  const [editing, setEditing] = useState<ExpenseRow | "new" | null>(null);
  const [sending, setSending] = useState<ExpenseRow | null>(null);
  const [journal, setJournal] = useState<string | null>(null);
  const setup = useQuery({ queryKey: ["ops", "money", "expense-setup", ws.org.id, entity?.id], enabled: allowed && !!entity, queryFn: () => rpc<ExpenseSetup>("expense_setup", { _org: ws.org.id, _entity: entity?.id }) });
  const args = { _org: ws.org.id, ...scopeArgs(ws.entityId ?? entity?.id ?? null, ws.stationId), ...(search.status ? { _status: search.status } : {}), _limit: 200 };
  const query = useQuery({ queryKey: ["ops", "money", "expenses", args], enabled: allowed, queryFn: () => rpc<ExpenseList>("expense_list", args) });
  const save = useAct(async (v: Record<string, string>) => {
    const res = await rpc<{ duplicates: unknown[] }>("save_expense", {
      _entity: entity?.id, _id: editing !== "new" && editing ? editing.id : null, _station: pick(v["station"]), _category: v["category"], _date: v["date"], _amount: v["amount"],
      _tax_code: pick(v["tax_code"]), _payee: v["payee"], _reference: v["reference"] ?? "", _description: v["description"], _paid_from: v["paid_from"],
      _financial_account: v["paid_from"] === "account" ? pick(v["account"]) : null, _party: v["paid_from"] === "on_credit" ? pick(v["supplier"]) : null,
    });
    if (res.duplicates.length > 0) toast.warning(`${formatCount(res.duplicates.length)} similar expense${res.duplicates.length > 1 ? "s are" : " is"} already recorded. You will be asked to explain when you send this one for approval.`);
  }, "Saved as a draft", () => setEditing(null));
  const submit = useAct((a: { id: string; note: string }) => rpc("submit_expense", { _id: a.id, _duplicate_note: a.note }), "Sent for approval", () => setSending(null));
  const decide = useAct((a: { id: string; approve: boolean; reason: string }) => rpc("decide_expense", { _id: a.id, _approve: a.approve, _reason: a.reason }), "Decision recorded");
  const post = useAct((id: string) => rpc("post_expense", { _id: id }), "Posted to the ledger");
  const reverse = useAct((a: { id: string; reason: string }) => rpc("reverse_expense", { _id: a.id, _reason: a.reason }), "Expense reversed");
  const s = setup.data;
  const stationsForMe = (s?.stations ?? []).filter((x) => x.can_create);
  const canCreate = !!s && (s.can_create_entity || stationsForMe.length > 0);
  const current = editing && editing !== "new" ? editing : null;
  const header = <PageHeader section="Expenses" title="Expense Requests" description="Every expense is recorded, sent for approval, approved by another person and then posted to the ledger."
    actions={canCreate ? <Button onClick={() => setEditing("new")}><Plus /> Record expense</Button> : undefined} />;
  if (!allowed) return <div>{header}<NotAllowed what="Expenses" /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  return (
    <div>
      {header}
      <div className="space-y-3">
        {s && s.categories.filter((c) => c.is_active).length === 0 && <Notice tone="warning">No expense category exists yet. Add categories under Expense Categories before recording expenses.</Notice>}
        <Panel title={query.data ? `${formatCount(query.data.count)} expense${query.data.count === 1 ? "" : "s"}` : "Expenses"} action={
          <Select value={search.status ?? "all"} onValueChange={(v) => void navigate({ search: v === "all" ? {} : { status: v } })}>
            <SelectTrigger className="h-9 w-56" aria-label="Status"><SelectValue /></SelectTrigger>
            <SelectContent><SelectItem value="all">All statuses</SelectItem>{["draft", "submitted", "approved", "posted", "rejected", "reversed"].map((k) => <SelectItem key={k} value={k}>{DOC_STATUS[k]?.label}</SelectItem>)}</SelectContent>
          </Select>}>
          <Loadable query={query}>
            {(d) => (
              <DataTable rows={d.rows} rowKey={(r) => r.id} empty="No expense recorded." minWidth={1040}
                columns={[
                  { header: "No.", cell: (r) => <span className="tabular-nums">#{r.expense_number}</span> },
                  { header: "Date", cell: (r) => formatDate(r.expense_date) },
                  { header: "Paid to", cell: (r) => <><div className="font-medium">{r.payee}</div><div className="text-xs text-muted-foreground">{r.description}{r.reference ? ` · ${r.reference}` : ""}</div></> },
                  { header: "Category", cell: (r) => <><div>{r.category_name}</div><div className="text-xs text-muted-foreground">{r.station_name ?? "Head office"} · {r.paid_from_label}</div></> },
                  { header: "Amount", align: "right", cell: (r) => <><Amount value={r.amount} />{/[1-9]/.test(r.tax_amount) && <div className="text-xs text-muted-foreground">incl. tax <Amount value={r.tax_amount} /></div>}</> },
                  { header: "Status", cell: (r) => <><DocStatus status={r.status} /><ApprovalNote item={r} waiting={r.status === "submitted"} />
                    {r.duplicate_note && <div className="mt-1 text-xs text-muted-foreground">Similar expense explained: {r.duplicate_note}</div>}
                    {r.reason && <div className="mt-1 text-xs text-muted-foreground">{r.reason}</div>}
                    {r.entry_number !== null && r.journal_entry_id && <button type="button" className="mt-1 block text-xs font-medium hover:underline" onClick={() => setJournal(r.journal_entry_id)}>Journal #{r.entry_number}</button>}</> },
                  { header: "Recorded by", cell: (r) => r.created_by || "—" },
                  { header: "", align: "right", cell: (r) => (
                    r.status === "draft" && r.is_mine ? <div className="flex justify-end gap-1.5"><Button size="sm" variant="ghost" onClick={() => setEditing(r)}>Edit</Button><Button size="sm" onClick={() => setSending(r)}>Send for approval</Button></div>
                    : r.status === "submitted" && r.can_approve && !r.is_mine && !r.i_approved ? <DecideButtons pending={decide.isPending} onDecide={(approve, reason) => decide.mutate({ id: r.id, approve, reason })} />
                    : r.status === "approved" && r.can_post ? <Button size="sm" disabled={post.isPending} onClick={() => post.mutate(r.id)}>Post</Button>
                    : r.status === "posted" && r.can_reverse ? <ReasonButton label="Reverse" title={`Reverse expense #${r.expense_number}`} description="A reversal journal is posted today. The original stays in the ledger." pending={reverse.isPending} onSubmit={(reason) => reverse.mutate({ id: r.id, reason })} variant="ghost" />
                    : null) },
                ]} />
            )}
          </Loadable>
        </Panel>
      </div>
      <FormDialog open={editing !== null} onOpenChange={(o) => !o && setEditing(null)} pending={save.isPending} wide title={current ? `Edit expense #${current.expense_number}` : "Record an expense"}
        description="Saved as a draft. Nothing reaches the ledger until another person approves it." submitLabel="Save draft"
        initial={current ? { station: current.station_id ?? "none", category: current.category_id, date: current.expense_date, amount: current.amount, tax_code: current.tax_code_id ?? "none", payee: current.payee, reference: current.reference ?? "",
            description: current.description, paid_from: current.paid_from, account: current.financial_account_id ?? "none", supplier: current.party_id ?? "none" }
          : { station: s?.can_create_entity ? "none" : (stationsForMe[0]?.id ?? "none"), date: s?.today ?? "", tax_code: "none", paid_from: "account", account: s?.financial_accounts[0]?.id ?? "none", supplier: "none" }}
        fields={[
          { name: "station", label: "For", type: "select", required: true, options: [...(s?.can_create_entity ? [{ ...noneOption, label: "Head office" }] : []), ...(s?.can_create_entity ? (s?.stations ?? []) : stationsForMe).map((x) => ({ value: x.id, label: x.name }))] },
          { name: "category", label: "Category", type: "select", required: true, options: (s?.categories ?? []).filter((c) => c.is_active).map((c) => ({ value: c.id, label: c.name })) },
          { name: "date", label: "Date", type: "date", required: true },
          { name: "amount", label: "Amount, tax included", type: "decimal", required: true, unit: s?.currency ?? "" },
          { name: "tax_code", label: "Tax code", type: "select", required: true, options: [{ ...noneOption, label: "No recoverable tax" }, ...(s?.tax_codes ?? []).map((t) => ({ value: t.id, label: `${t.code} — ${t.name} (${t.rate_pct}%)` }))], hint: "The tax inside the amount is worked out when you save" },
          { name: "payee", label: "Paid to", required: true },
          { name: "reference", label: "Receipt or invoice number" },
          { name: "paid_from", label: "How it is paid", type: "select", required: true, options: Object.entries(PAID_FROM).map(([k, v]) => ({ value: k, label: v })) },
          { name: "account", label: "Paid from", type: "select", required: true, show: (v) => v["paid_from"] === "account", options: (s?.financial_accounts ?? []).map((f) => ({ value: f.id, label: f.name })) },
          { name: "supplier", label: "Supplier owed", type: "select", required: true, show: (v) => v["paid_from"] === "on_credit", options: (s?.suppliers ?? []).map((p) => ({ value: p.id, label: p.name })), hint: "Suppliers are added under Accounts Payable" },
          { name: "description", label: "What it was for", type: "textarea", required: true },
        ]}
        onSubmit={(v) => save.mutate(v)} />
      <FormDialog open={sending !== null} onOpenChange={(o) => !o && setSending(null)} pending={submit.isPending} title={`Send expense #${sending?.expense_number ?? ""} for approval`}
        description="After sending, the expense can no longer be changed. If a similar expense is already recorded, explain why this is a different one." submitLabel="Send"
        fields={[{ name: "note", label: "Why this is not a repeat of a similar expense", type: "textarea" }]}
        onSubmit={(v) => sending && submit.mutate({ id: sending.id, note: v["note"] ?? "" })} />
      <JournalDialog id={journal} onClose={() => setJournal(null)} />
    </div>
  );
}
