import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { CheckCircle2, CircleAlert, Plus, XCircle } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { type PeriodRow } from "@/lib/finance";
import { WRITEOFF_KIND, type Checklist, type Writeoffs, type YearEnd } from "@/lib/money";
import { rpc } from "@/lib/ops";
import { formatAmount, formatDate, formatMoney } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, DecideButtons, FormDialog, Loadable, Notice, useAct } from "@/components/app/ops";
import { Amount, EntityChooser, JournalDialog, NotAllowed, useEntity } from "@/components/app/finance";
import { ApprovalNote, DocStatus, noneOption, pick, ReasonButton, useFinSetup } from "@/components/app/money";
import { Button } from "@/components/ui/button";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

interface Search { period?: string }
export const Route = createFileRoute("/_authenticated/_app/finance/closing")({
  validateSearch: (s: Record<string, unknown>): Search => { const v = s["period"]; return typeof v === "string" && /^[0-9a-f-]{36}$/.test(v) ? { period: v } : {}; },
  head: () => pageHead("Financial Closing", "Closing checklist, period locking, year-end entry and write-off of shortages and overs under review."),
  component: Closing,
});

function Closing() {
  const ws = useWorkspace();
  const entity = useEntity();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const allowed = ws.canAnywhere("ledger.view");
  const setup = useFinSetup();
  const [writing, setWriting] = useState(false);
  const [journal, setJournal] = useState<string | null>(null);
  const base = { _org: ws.org.id, _entity: entity?.id };
  const periods = useQuery({ queryKey: ["ops", "fin", "periods", ws.org.id, entity?.id], enabled: allowed && !!entity, queryFn: () => rpc<{ rows: PeriodRow[] }>("period_list", base) });
  const today = setup.data?.today ?? "";
  const rows = periods.data?.rows ?? [];
  const periodId = rows.find((p) => p.id === search.period)?.id ?? rows.find((p) => p.start_date <= today && today <= p.end_date)?.id ?? rows[0]?.id;
  const checklist = useQuery({ queryKey: ["ops", "money", "checklist", ws.org.id, periodId], enabled: allowed && !!periodId, queryFn: () => rpc<Checklist>("closing_checklist", { _org: ws.org.id, _period: periodId }) });
  const years = useQuery({ queryKey: ["ops", "money", "year-end", base], enabled: allowed && !!entity, queryFn: () => rpc<YearEnd>("year_end_status", base) });
  const writeoffs = useQuery({ queryKey: ["ops", "money", "writeoffs", base], enabled: ws.canAnywhere("finance.view") && !!entity, queryFn: () => rpc<Writeoffs>("writeoff_list", base) });
  const setStatus = useAct((status: string) => rpc("set_period_status", { _period: periodId, _status: status }), "Period updated");
  const lock = useAct<void>(() => rpc("lock_period", { _period: periodId }), "Period locked");
  const closeYear = useAct((year: number) => rpc("post_year_end_close", { _entity: entity?.id, _year: year }), "Year-end entry posted");
  const request = useAct((v: Record<string, string>) => rpc("request_difference_writeoff", { _station: v["station"], _kind: v["kind"], _date: v["date"], _amount: v["amount"], _case: pick(v["case"]), _reason: v["reason"] }),
    "Write-off recorded. It waits for another person's approval", () => setWriting(false));
  const decide = useAct((a: { id: string; approve: boolean; reason: string }) => rpc("decide_difference_writeoff", { _id: a.id, _approve: a.approve, _reason: a.reason }), "Decision recorded");
  const reverse = useAct((a: { id: string; reason: string }) => rpc("reverse_difference_writeoff", { _id: a.id, _reason: a.reason }), "Write-off reversed");
  const header = <PageHeader section="Finance and Accounting" title="Financial Closing" description="What must be done before a period is closed, the final lock, the year-end entry and the write-off of differences under review."
    actions={rows.length > 0 ? (
      <Select value={periodId ?? ""} onValueChange={(v) => void navigate({ search: { period: v } })}>
        <SelectTrigger className="h-9 w-56" aria-label="Period"><SelectValue placeholder="Period" /></SelectTrigger>
        <SelectContent>{rows.map((p) => <SelectItem key={p.id} value={p.id}>{p.name}</SelectItem>)}</SelectContent>
      </Select>) : undefined} />;
  if (!allowed) return <div>{header}<NotAllowed what="The ledger" /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  const w = writeoffs.data;
  return (
    <div>
      {header}
      <div className="space-y-4">
        <Loadable query={checklist}>
          {(c) => (
            <Panel title={`Closing checklist: ${c.period.name}`} description={`${formatDate(c.period.start_date)} – ${formatDate(c.period.end_date)}`}
              action={<StatusPill tone={c.period.status === "open" ? "warning" : "success"}>{c.period.status === "open" ? "Open" : c.period.status === "closed" ? "Closed" : "Locked"}</StatusPill>}>
              <ul className="divide-y">
                {c.items.map((i) => (
                  <li key={i.key} className="grid grid-cols-[auto_minmax(0,1fr)_auto] items-start gap-3 py-2.5 text-sm">
                    {i.ok ? <CheckCircle2 className="mt-0.5 size-4 shrink-0 text-success" aria-label="Done" /> : i.blocking ? <XCircle className="mt-0.5 size-4 shrink-0 text-destructive" aria-label="Not done" /> : <CircleAlert className="mt-0.5 size-4 shrink-0 text-warning" aria-label="To review" />}
                    <div className="min-w-0"><div className="font-medium">{i.label}</div><div className="text-xs text-muted-foreground">{i.detail.replace(/-?\d+\.\d{2}\b/g, (m) => formatAmount(m))}{!i.blocking && !i.ok ? " · does not stop the closing, review it" : ""}</div></div>
                    {!i.ok && <Link to={i.to} className="text-xs font-medium hover:underline">Open</Link>}
                  </li>
                ))}
              </ul>
              <div className="mt-3 flex flex-wrap items-center gap-2 border-t pt-3">
                {c.period.status === "open" && c.can_close && <Button disabled={!c.ready || setStatus.isPending} onClick={() => setStatus.mutate("closed")}>Close {c.period.name}</Button>}
                {c.period.status === "closed" && c.can_close && <Button variant="outline" disabled={setStatus.isPending} onClick={() => setStatus.mutate("open")}>Reopen</Button>}
                {c.period.status === "closed" && c.can_lock && <ReasonlessLock pending={lock.isPending} name={c.period.name} onLock={() => lock.mutate()} />}
                {c.period.status === "locked" && <span className="text-sm text-muted-foreground">Locked periods can never be reopened.</span>}
                {c.period.status === "open" && !c.ready && <span className="text-sm text-muted-foreground">Finish the items marked in red to close the period.</span>}
                {c.earlier_open > 0 && <span className="text-sm text-warning">{c.earlier_open} earlier period{c.earlier_open > 1 ? "s" : ""} with journals still open.</span>}
              </div>
            </Panel>
          )}
        </Loadable>

        <Panel title="Year end" description="The year-end entry moves the result of a calendar year into retained earnings. It is posted once, on 31 December, while December is still open.">
          <Loadable query={years}>
            {(y) => (
              <DataTable rows={y.years} rowKey={(r) => String(r.year)} empty="No accounting period." minWidth={620}
                columns={[
                  { header: "Year", cell: (r) => <span className="font-medium">{r.year}</span> },
                  { header: "Result of the year", align: "right", cell: (r) => <Amount value={r.result} /> },
                  { header: "Open periods", align: "right", cell: (r) => r.open_periods },
                  { header: "Year-end entry", cell: (r) => (r.closing_entry !== null ? <StatusPill tone="success">Journal #{r.closing_entry}</StatusPill> : r.ended ? <StatusPill tone="warning">Not posted</StatusPill> : <span className="text-muted-foreground">Year not ended</span>) },
                  { header: "", align: "right", cell: (r) => (y.can_manage && r.ended && r.closing_entry === null ? <Button size="sm" variant="outline" disabled={closeYear.isPending} onClick={() => closeYear.mutate(r.year)}>Post year-end entry</Button> : null) },
                ]} />
            )}
          </Loadable>
        </Panel>

        {w && (
          <Panel title="Shortages and overs under review" description="A shortage or over stays under review until a person writes it off and another person approves. Nothing is expensed automatically."
            action={w.can_request ? <Button size="sm" onClick={() => setWriting(true)}><Plus /> Write off</Button> : undefined}>
            <div className="mb-4 grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
              {w.stations.map((s) => (
                <div key={s.station_id} className="rounded-lg border p-3 text-sm">
                  <div className="font-medium">{s.station_name}</div>
                  <div className="mt-1 text-lg font-bold tabular-nums">{formatMoney(s.balance, w.currency)}</div>
                  <div className="text-xs text-muted-foreground">{s.balance.startsWith("-") ? "Overs under review" : "Shortages under review"} · {s.open_cases.length} open case{s.open_cases.length === 1 ? "" : "s"}</div>
                </div>
              ))}
            </div>
            <DataTable rows={w.rows} rowKey={(r) => r.id} empty="No write-off recorded." minWidth={900}
              columns={[
                { header: "Date", cell: (r) => formatDate(r.writeoff_date) },
                { header: "Station", cell: (r) => r.station_name },
                { header: "What", cell: (r) => <><div className="font-medium">{WRITEOFF_KIND[r.kind] ?? r.kind}</div><div className="text-xs text-muted-foreground">{r.reason}{r.case_title ? ` · Case: ${r.case_title}` : ""}</div></> },
                { header: "Amount", align: "right", cell: (r) => <Amount value={r.amount} /> },
                { header: "Status", cell: (r) => <><DocStatus status={r.status} /><ApprovalNote item={r} waiting={r.status === "pending"} />
                  {r.decided_reason && <div className="mt-1 text-xs text-muted-foreground">{r.decided_reason}</div>}
                  {r.entry_number !== null && r.journal_entry_id && <button type="button" className="mt-1 block text-xs font-medium hover:underline" onClick={() => setJournal(r.journal_entry_id)}>Journal #{r.entry_number}</button>}</> },
                { header: "Recorded by", cell: (r) => r.created_by || "—" },
                { header: "", align: "right", cell: (r) => (
                  r.status === "pending" && w.can_approve && !r.is_mine && !r.i_approved ? <DecideButtons pending={decide.isPending} onDecide={(approve, reason) => decide.mutate({ id: r.id, approve, reason })} />
                  : r.status === "posted" && w.can_reverse ? <ReasonButton label="Reverse" title="Reverse this write-off" description="The amount returns to differences under review." pending={reverse.isPending} onSubmit={(reason) => reverse.mutate({ id: r.id, reason })} variant="ghost" />
                  : null) },
              ]} />
          </Panel>
        )}
        <Notice>Not built: depreciation runs, accruals and prepayments schedules, a fiscal year other than the calendar year, and reversal of a year-end entry.</Notice>
      </div>
      <FormDialog open={writing} onOpenChange={setWriting} pending={request.isPending} wide title="Write off a difference under review" description="Another person with the right to approve must agree before anything is posted." submitLabel="Record"
        initial={{ date: today, station: w?.stations[0]?.station_id ?? "", kind: "cash_shortage", case: "none" }}
        fields={[
          { name: "station", label: "Station", type: "select", required: true, options: (w?.stations ?? []).map((s) => ({ value: s.station_id, label: `${s.station_name} (${formatMoney(s.balance, w?.currency)})` })) },
          { name: "kind", label: "What is written off", type: "select", required: true, options: Object.entries(WRITEOFF_KIND).map(([k, v]) => ({ value: k, label: v })) },
          { name: "date", label: "Date", type: "date", required: true },
          { name: "amount", label: "Amount", type: "decimal", required: true, unit: w?.currency ?? "" },
          { name: "case", label: "Discrepancy case", type: "select", required: true, options: [{ ...noneOption, label: "No case" }, ...(w?.stations ?? []).flatMap((s) => s.open_cases.map((c) => ({ value: c.id, label: `${s.station_name}: ${c.title}` })))], hint: "The case must belong to the chosen station" },
          { name: "reason", label: "Explanation", type: "textarea", required: true },
        ]}
        onSubmit={(v) => request.mutate(v)} />
      <JournalDialog id={journal} onClose={() => setJournal(null)} />
    </div>
  );
}

/** Locking is final, so it asks once more. */
function ReasonlessLock({ pending, name, onLock }: { pending: boolean; name: string; onLock: () => void }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <Button variant="outline" disabled={pending} onClick={() => setOpen(true)}>Lock {name}</Button>
      <FormDialog open={open} onOpenChange={setOpen} pending={pending} title={`Lock ${name}?`} description="A locked period can never be reopened and nothing can be posted into it again." submitLabel="Lock for good"
        fields={[]} onSubmit={() => { onLock(); setOpen(false); }} />
    </>
  );
}
