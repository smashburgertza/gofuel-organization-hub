import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { DOC_STATUS, MONEY_SOURCE, type TransferRow } from "@/lib/money";
import { newKey, rpc } from "@/lib/ops";
import { formatDate } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, DecideButtons, FormDialog, Loadable, Notice, useAct } from "@/components/app/ops";
import { Amount, EntityChooser, JournalDialog, NotAllowed, useEntity } from "@/components/app/finance";
import { ApprovalNote, DocStatus, MappingNotice, noneOption, pick, ReasonButton, useFinSetup } from "@/components/app/money";
import { Button } from "@/components/ui/button";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

interface Search { status?: string }
export const Route = createFileRoute("/_authenticated/_app/cash/transfers")({
  validateSearch: (s: Record<string, unknown>): Search => { const v = s["status"]; return typeof v === "string" && v in DOC_STATUS ? { status: v } : {}; },
  head: () => pageHead("Cash Transfers", "Deposits, settlements and transfers between cash and bank, approved by a second person."),
  component: Transfers,
});

function Transfers() {
  const ws = useWorkspace();
  const entity = useEntity();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const allowed = ws.canAnywhere("cash.view");
  const setup = useFinSetup();
  const [creating, setCreating] = useState(false);
  const [key, setKey] = useState(newKey);
  const [journal, setJournal] = useState<string | null>(null);
  const query = useQuery({
    queryKey: ["ops", "money", "transfers", ws.org.id, entity?.id, search.status], enabled: allowed && !!entity,
    queryFn: () => rpc<TransferRow[]>("cash_transfer_list", { _org: ws.org.id, _entity: entity?.id, ...(search.status ? { _status: search.status } : {}) }),
  });
  const create = useAct((v: Record<string, string>) => {
    const from = v["from"] ?? ""; const to = v["to"] ?? "";
    return rpc("request_cash_transfer", {
      _entity: entity?.id, _date: v["date"], _from_account: from.startsWith("a:") ? from.slice(2) : null, _from_role: from.startsWith("r:") ? from.slice(2) : null,
      _to_account: to.startsWith("a:") ? to.slice(2) : null, _to_role: to.startsWith("r:") ? to.slice(2) : null, _station: pick(v["station"]),
      _amount: v["amount"], _charges: v["charges"] || "0", _reference: v["reference"] ?? "", _note: v["note"] ?? "", _key: key,
    });
  }, "Movement recorded. It waits for another person's approval", () => { setCreating(false); setKey(newKey()); });
  const decide = useAct((a: { id: string; approve: boolean; reason: string }) => rpc("decide_cash_transfer", { _id: a.id, _approve: a.approve, _reason: a.reason }), "Decision recorded");
  const post = useAct((id: string) => rpc("post_cash_transfer", { _id: id }), "Posted to the ledger");
  const reverse = useAct((a: { id: string; reason: string }) => rpc("reverse_cash_transfer", { _id: a.id, _reason: a.reason }), "Movement reversed");
  const can = setup.data?.can ?? {};
  const accounts = (setup.data?.financial_accounts ?? []).filter((f) => f.is_active);
  const header = <PageHeader section="Cash and Bank" title="Cash Transfers" description="Money moved between station cash, deposits on the way, electronic receipts, bank accounts and petty cash. Each movement is approved by a second person before it is posted."
    actions={can["cash.create"] ? <Button onClick={() => setCreating(true)}><Plus /> Record movement</Button> : undefined} />;
  if (!allowed) return <div>{header}<NotAllowed what="Cash and bank" /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  return (
    <div>
      {header}
      <div className="space-y-3">
        {setup.data && <MappingNotice confirmed={setup.data.mapping_confirmed} />}
        <Notice>A movement never creates sales. It only moves money the ledger already holds, for example a bank deposit from "cash on the way" into the bank account once the bank shows it.</Notice>
        <Panel title="Movements" action={
          <Select value={search.status ?? "all"} onValueChange={(v) => void navigate({ search: v === "all" ? {} : { status: v } })}>
            <SelectTrigger className="h-9 w-56" aria-label="Status"><SelectValue /></SelectTrigger>
            <SelectContent><SelectItem value="all">All statuses</SelectItem>{["pending", "approved", "posted", "rejected", "reversed"].map((k) => <SelectItem key={k} value={k}>{DOC_STATUS[k]?.label}</SelectItem>)}</SelectContent>
          </Select>}>
          <Loadable query={query}>
            {(rows) => (
              <DataTable rows={rows} rowKey={(r) => r.id} empty="No movement of money recorded." minWidth={980}
                columns={[
                  { header: "Date", cell: (r) => formatDate(r.transfer_date) },
                  { header: "From", cell: (r) => r.from_label },
                  { header: "To", cell: (r) => <><div>{r.to_label}</div>{(r.reference || r.note) && <div className="text-xs text-muted-foreground">{[r.reference, r.note].filter(Boolean).join(" · ")}</div>}</> },
                  { header: "Amount", align: "right", cell: (r) => <><Amount value={r.amount} />{/[1-9]/.test(r.charges) && <div className="text-xs text-muted-foreground">charges <Amount value={r.charges} /></div>}</> },
                  { header: "Status", cell: (r) => <><DocStatus status={r.status} /><ApprovalNote item={r} waiting={r.status === "pending"} />
                    {r.reason && <div className="mt-1 text-xs text-muted-foreground">{r.reason}</div>}
                    {r.entry_number !== null && r.journal_entry_id && <button type="button" className="mt-1 block text-xs font-medium hover:underline" onClick={() => setJournal(r.journal_entry_id)}>Journal #{r.entry_number}</button>}</> },
                  { header: "Recorded by", cell: (r) => r.created_by || "—" },
                  { header: "", align: "right", cell: (r) => (
                    r.status === "pending" && can["cash.approve"] && !r.is_mine && !r.i_approved ? <DecideButtons pending={decide.isPending} onDecide={(approve, reason) => decide.mutate({ id: r.id, approve, reason })} />
                    : r.status === "approved" && can["cash.post"] ? <Button size="sm" disabled={post.isPending} onClick={() => post.mutate(r.id)}>Post</Button>
                    : r.status === "posted" && can["cash.reverse"] ? <ReasonButton label="Reverse" title="Reverse this movement" description="A reversal journal is posted today. The original stays in the ledger." pending={reverse.isPending} onSubmit={(reason) => reverse.mutate({ id: r.id, reason })} variant="ghost" />
                    : null) },
                ]} />
            )}
          </Loadable>
        </Panel>
      </div>
      <FormDialog open={creating} onOpenChange={setCreating} pending={create.isPending} wide title="Record a movement of money" description="Another person approves it before it is posted to the ledger."
        initial={{ date: setup.data?.today ?? "", station: "none", charges: "0" }} submitLabel="Record"
        fields={[
          { name: "date", label: "Date", type: "date", required: true },
          { name: "amount", label: "Amount", type: "decimal", required: true, unit: setup.data?.currency ?? "" },
          { name: "from", label: "From", type: "select", required: true, options: [...Object.entries(MONEY_SOURCE).map(([k, v]) => ({ value: `r:${k}`, label: v })), ...accounts.map((f) => ({ value: `a:${f.id}`, label: f.name }))] },
          { name: "to", label: "To", type: "select", required: true, options: [...accounts.map((f) => ({ value: `a:${f.id}`, label: f.name })), { value: "r:station_cash", label: MONEY_SOURCE["station_cash"] ?? "" }, { value: "r:cash_in_transit", label: MONEY_SOURCE["cash_in_transit"] ?? "" }] },
          { name: "station", label: "Station", type: "select", required: true, hint: "Needed when station cash is moved", options: [noneOption, ...(setup.data?.stations ?? []).map((s) => ({ value: s.id, label: s.name }))] },
          { name: "charges", label: "Charges kept by the bank or provider", type: "decimal", unit: setup.data?.currency ?? "", hint: "Taken out of the amount that arrives" },
          { name: "reference", label: "Reference", placeholder: "Deposit slip or settlement number" },
          { name: "note", label: "Note", type: "textarea" },
        ]}
        onSubmit={(v) => create.mutate(v)} />
      <JournalDialog id={journal} onClose={() => setJournal(null)} />
    </div>
  );
}
