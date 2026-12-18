import { useState, type FormEvent } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { ChevronLeft, ChevronRight, Plus, Trash2 } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { JOURNAL_SOURCE, scopeArgs, type ChartRow, type JournalRow } from "@/lib/finance";
import { DECIMAL, newKey, rpc } from "@/lib/ops";
import { businessToday, isIsoDate } from "@/lib/dates";
import { formatCount, formatDate, formatDateTime } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, Loadable, Notice, useAct } from "@/components/app/ops";
import { Amount, JournalDialog, NotAllowed, useEntity } from "@/components/app/finance";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Textarea } from "@/components/ui/textarea";

const PAGE = 50;
interface Search { from?: string; to?: string; source?: string; page?: number }

export const Route = createFileRoute("/_authenticated/_app/finance/journals")({
  validateSearch: (s: Record<string, unknown>): Search => {
    const from = s["from"]; const to = s["to"]; const source = s["source"]; const page = Number(s["page"]);
    return {
      ...(isIsoDate(from) ? { from } : {}), ...(isIsoDate(to) ? { to } : {}),
      ...(typeof source === "string" && source in JOURNAL_SOURCE ? { source } : {}),
      ...(Number.isInteger(page) && page > 1 ? { page } : {}),
    };
  },
  head: () => pageHead("Journal Entries", "Every posted journal with its source, and manual journals with a reason."),
  component: Journals,
});

interface Line { account: string; station: string; debit: string; credit: string; memo: string }
const emptyLine = (): Line => ({ account: "", station: "none", debit: "", credit: "", memo: "" });

function Journals() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const entity = useEntity();
  const allowed = ws.canAnywhere("ledger.view");
  const page = search.page ?? 1;
  const [open, setOpen] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);
  const query = useQuery({
    queryKey: ["ops", "fin", "journals", ws.org.id, ws.entityId, ws.stationId, search], enabled: allowed, placeholderData: keepPreviousData,
    queryFn: () => rpc<{ count: number; rows: JournalRow[] }>("journal_list", {
      _org: ws.org.id, ...scopeArgs(ws.entityId, ws.stationId), ...(search.from ? { _from: search.from } : {}), ...(search.to ? { _to: search.to } : {}),
      ...(search.source ? { _source: search.source } : {}), _limit: PAGE, _offset: (page - 1) * PAGE,
    }),
  });
  const canPost = !!entity && ws.can("ledger.post", { entityId: entity.id });
  const update = (patch: Partial<Search>, remove: (keyof Search)[] = []) => void navigate({ search: (prev) => { const next: Search = { ...prev, ...patch }; delete next.page; for (const k of remove) delete next[k]; return next; } });

  const header = <PageHeader section="Finance and Accounting" title="Journal Entries" description="Posted journals, newest first. Posted journals are never edited; a correction is a reversal."
    actions={canPost ? <Button onClick={() => setCreating(true)}><Plus /> Manual journal</Button> : undefined} />;
  if (!allowed) return <div>{header}<NotAllowed what="The ledger" /></div>;
  const pages = Math.max(1, Math.ceil((query.data?.count ?? 0) / PAGE));

  return (
    <div>
      {header}
      <Panel className="mb-4">
        <div className="flex flex-wrap items-end gap-3">
          <div className="space-y-1"><Label htmlFor="j-from" className="text-xs">From</Label>
            <Input id="j-from" type="date" className="h-9 w-40" value={search.from ?? ""} onChange={(e) => (isIsoDate(e.target.value) ? update({ from: e.target.value }) : update({}, ["from"]))} /></div>
          <div className="space-y-1"><Label htmlFor="j-to" className="text-xs">To</Label>
            <Input id="j-to" type="date" className="h-9 w-40" value={search.to ?? ""} onChange={(e) => (isIsoDate(e.target.value) ? update({ to: e.target.value }) : update({}, ["to"]))} /></div>
          <div className="space-y-1"><Label className="text-xs">Source</Label>
            <Select value={search.source ?? "all"} onValueChange={(v) => (v === "all" ? update({}, ["source"]) : update({ source: v }))}>
              <SelectTrigger className="h-9 w-52" aria-label="Source"><SelectValue /></SelectTrigger>
              <SelectContent><SelectItem value="all">All sources</SelectItem>{Object.entries(JOURNAL_SOURCE).map(([k, v]) => <SelectItem key={k} value={k}>{v}</SelectItem>)}</SelectContent>
            </Select></div>
          <span className="pb-2 text-sm text-muted-foreground tabular-nums">{query.data ? `${formatCount(query.data.count)} journals` : ""}</span>
        </div>
      </Panel>
      <Panel>
        <Loadable query={query}>
          {(d) => (
            <>
              <DataTable rows={d.rows} rowKey={(r) => r.id} empty="No journals match." minWidth={900}
                columns={[
                  { header: "Date", cell: (r) => <span className="whitespace-nowrap tabular-nums">{formatDate(r.entry_date)}</span> },
                  { header: "Journal", cell: (r) => <button type="button" className="font-semibold tabular-nums text-gold-deep hover:underline" onClick={() => setOpen(r.id)}>#{r.entry_number}</button> },
                  { header: "Description", cell: (r) => <><div>{r.description}</div><div className="text-xs text-muted-foreground">{JOURNAL_SOURCE[r.source_type] ?? r.source_type.replace(/_/g, " ")} · {r.legal_entity_name}
                    {r.is_reversal ? " · reversal" : ""}{r.is_reversed ? " · reversed" : ""}</div></> },
                  { header: "Total", align: "right", cell: (r) => <Amount value={r.total_amount} /> },
                  { header: "Posted", cell: (r) => <span className="text-xs text-muted-foreground">{r.posted_by ?? "—"}<br />{formatDateTime(r.posted_at, ws.org.timezone)}</span> },
                ]} />
              <div className="mt-8 flex items-center justify-between text-sm">
                <span className="text-muted-foreground tabular-nums">Page {page} of {formatCount(pages)}</span>
                <div className="flex gap-2">
                  <Button variant="outline" size="sm" disabled={page <= 1} onClick={() => void navigate({ search: (prev) => { const next: Search = { ...prev }; if (page - 1 > 1) next.page = page - 1; else delete next.page; return next; } })}><ChevronLeft /> Previous</Button>
                  <Button variant="outline" size="sm" disabled={page >= pages} onClick={() => void navigate({ search: (prev) => ({ ...prev, page: page + 1 }) })}>Next <ChevronRight /></Button>
                </div>
              </div>
            </>
          )}
        </Loadable>
      </Panel>
      <JournalDialog id={open} onClose={() => setOpen(null)} />
      {entity && creating && <ManualJournal entityId={entity.id} entityName={entity.name} onClose={() => setCreating(false)} />}
    </div>
  );
}

function ManualJournal({ entityId, entityName, onClose }: { entityId: string; entityName: string; onClose: () => void }) {
  const ws = useWorkspace();
  const [key] = useState(newKey);
  const [date, setDate] = useState(() => businessToday(new Date(), ws.org.timezone));
  const [description, setDescription] = useState("");
  const [reason, setReason] = useState("");
  const [lines, setLines] = useState<Line[]>([emptyLine(), emptyLine()]);
  const [error, setError] = useState<string | null>(null);
  const chart = useQuery({ queryKey: ["ops", "fin", "chart", ws.org.id, entityId], queryFn: () => rpc<{ rows: ChartRow[] }>("chart_list", { _org: ws.org.id, _entity: entityId }) });
  const stations = ws.stations.filter((s) => s.legal_entity_id === entityId);
  const post = useAct((payload: Record<string, unknown>) => rpc("post_manual_journal", payload), "Journal posted", onClose);
  const set = (i: number, patch: Partial<Line>) => setLines((p) => p.map((l, k) => (k === i ? { ...l, ...patch } : l)));

  function submit(e: FormEvent) {
    e.preventDefault();
    const used = lines.filter((l) => l.account || l.debit || l.credit);
    if (!description.trim() || !reason.trim()) return setError("Enter a description and the reason for this journal.");
    if (used.length < 2) return setError("A journal needs at least two lines.");
    for (const l of used) {
      if (!l.account) return setError("Choose an account on every line.");
      if ((l.debit && l.credit) || (!l.debit && !l.credit)) return setError("Each line needs either a debit or a credit.");
      if (!DECIMAL.test(l.debit || l.credit)) return setError("Amounts are numbers such as 1250.50.");
    }
    setError(null);
    post.mutate({
      _entity: entityId, _date: date, _description: description.trim(), _reason: reason.trim(), _idempotency_key: key,
      _lines: used.map((l) => ({ account_id: l.account, ...(l.station !== "none" ? { station_id: l.station } : {}), ...(l.debit ? { debit: l.debit } : { credit: l.credit }), ...(l.memo.trim() ? { memo: l.memo.trim() } : {}) })),
    });
  }

  return (
    <Dialog open onOpenChange={(o) => { if (!o) onClose(); }}>
      <DialogContent className="max-h-[92vh] overflow-y-auto sm:max-w-3xl">
        <DialogHeader>
          <DialogTitle>Manual journal — {entityName}</DialogTitle>
          <DialogDescription>The ledger checks that debits equal credits and that the period is open. A posted journal cannot be edited, only reversed.</DialogDescription>
        </DialogHeader>
        <form onSubmit={submit} className="space-y-3" noValidate>
          <div className="grid gap-3 sm:grid-cols-[160px_minmax(0,1fr)]">
            <div className="space-y-1"><Label htmlFor="mj-date">Date</Label><Input id="mj-date" type="date" className="h-11" value={date} onChange={(e) => setDate(e.target.value)} /></div>
            <div className="space-y-1"><Label htmlFor="mj-desc">Description</Label><Input id="mj-desc" className="h-11" value={description} onChange={(e) => setDescription(e.target.value)} /></div>
          </div>
          <div className="space-y-1"><Label htmlFor="mj-reason">Reason</Label><Textarea id="mj-reason" rows={2} value={reason} onChange={(e) => setReason(e.target.value)} /></div>
          <div className="space-y-2">
            {lines.map((l, i) => (
              <fieldset key={i} className="grid gap-2 rounded-lg border p-2 sm:grid-cols-[minmax(0,2fr)_minmax(0,1.2fr)_110px_110px_auto]">
                <legend className="sr-only">Line {i + 1}</legend>
                <Select value={l.account} onValueChange={(v) => set(i, { account: v })}>
                  <SelectTrigger className="h-10" aria-label={`Account, line ${i + 1}`}><SelectValue placeholder="Account…" /></SelectTrigger>
                  <SelectContent>{(chart.data?.rows ?? []).filter((a) => a.is_active).map((a) => <SelectItem key={a.id} value={a.id}>{a.code} {a.name}</SelectItem>)}</SelectContent>
                </Select>
                <Select value={l.station} onValueChange={(v) => set(i, { station: v })}>
                  <SelectTrigger className="h-10" aria-label={`Station, line ${i + 1}`}><SelectValue /></SelectTrigger>
                  <SelectContent><SelectItem value="none">No station (head office)</SelectItem>{stations.map((s) => <SelectItem key={s.id} value={s.id}>{s.name}</SelectItem>)}</SelectContent>
                </Select>
                <Input className="h-10 tabular-nums" inputMode="decimal" placeholder="Debit" aria-label={`Debit, line ${i + 1}`} value={l.debit} onChange={(e) => set(i, { debit: e.target.value.trim(), credit: "" })} />
                <Input className="h-10 tabular-nums" inputMode="decimal" placeholder="Credit" aria-label={`Credit, line ${i + 1}`} value={l.credit} onChange={(e) => set(i, { credit: e.target.value.trim(), debit: "" })} />
                <Button type="button" variant="ghost" size="icon" aria-label={`Remove line ${i + 1}`} disabled={lines.length <= 2} onClick={() => setLines((p) => p.filter((_, k) => k !== i))}><Trash2 /></Button>
              </fieldset>
            ))}
            <Button type="button" variant="outline" size="sm" onClick={() => setLines((p) => [...p, emptyLine()])}><Plus /> Add line</Button>
          </div>
          {error && <Notice tone="danger">{error}</Notice>}
          <DialogFooter>
            <Button type="button" variant="outline" onClick={onClose}>Cancel</Button>
            <Button type="submit" disabled={post.isPending}>{post.isPending ? "Posting…" : "Post journal"}</Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
