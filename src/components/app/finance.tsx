import { useState, type ReactNode } from "react";
import { useQuery } from "@tanstack/react-query";
import { Building2 } from "lucide-react";

import { useWorkspace, type EntityRow } from "@/lib/workspace";
import { JOURNAL_SOURCE, POSTING_EVENT, journalDetailQuery } from "@/lib/finance";
import { formatAmount, formatDate, formatDateTime, formatMoney, formatQuantity, isNegative } from "@/lib/format";
import { cn } from "@/lib/utils";
import { rpc } from "@/lib/ops";
import { EmptyState, StatusPill } from "@/components/app/page";
import { Loadable, Notice, useAct } from "@/components/app/ops";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Textarea } from "@/components/ui/textarea";

/** Screens that work on one set of books need one legal entity. Returns it, or null when one must be chosen. */
export function useEntity(): EntityRow | null {
  const ws = useWorkspace();
  if (ws.stationId) {
    const station = ws.stations.find((s) => s.id === ws.stationId);
    return ws.entities.find((e) => e.id === station?.legal_entity_id) ?? null;
  }
  if (ws.entityId) return ws.entities.find((e) => e.id === ws.entityId) ?? null;
  return ws.entities.length === 1 ? (ws.entities[0] ?? null) : null;
}

export function EntityChooser() {
  const ws = useWorkspace();
  if (ws.entities.length === 0) return <EmptyState title="No legal entity" description="No legal entity is available to you. Ask an organization owner for access." />;
  return (
    <div className="rounded-xl border bg-card p-5">
      <h2 className="text-base font-semibold">Choose a legal entity</h2>
      <p className="mt-1 text-sm text-muted-foreground">Each legal entity keeps its own books, so this screen works on one at a time.</p>
      <div className="mt-4 grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
        {ws.entities.map((e) => (
          <button key={e.id} type="button" onClick={() => ws.setEntityId(e.id)}
            className="flex min-h-12 items-center gap-2 rounded-lg border bg-background px-3 py-2 text-left text-sm font-medium hover:border-gold focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring">
            <Building2 className="size-4 shrink-0 text-gold-deep" /> <span className="truncate">{e.name}</span>
          </button>
        ))}
      </div>
    </div>
  );
}

export function NotAllowed({ what }: { what: string }) {
  return <EmptyState title={`${what} is not part of your role`} description="Ask an organization owner for a role that includes it." />;
}

/** An amount cell: blank for zero, red for negative. The text comes from the database unchanged. */
export function Amount({ value, blankZero = false, className }: { value: string | null | undefined; blankZero?: boolean; className?: string }) {
  if (value === null || value === undefined) return <span className="text-muted-foreground">—</span>;
  if (blankZero && !/[1-9]/.test(value)) return null;
  return <span className={cn("tabular-nums", isNegative(value) && "text-destructive", className)}>{formatAmount(value)}</span>;
}

/** One row of a statement: label on the left, one or two amounts on the right. */
export function StatementRow({ label, value, previous, strong, indent, sub }: { label: ReactNode; value: string; previous?: string | undefined; strong?: boolean; indent?: boolean; sub?: boolean }) {
  return (
    <tr className={cn("border-b last:border-0", strong && "bg-secondary/60 font-semibold", sub && "text-muted-foreground")}>
      <td className={cn("px-4 py-2", indent && "pl-8")}>{label}</td>
      <td className="whitespace-nowrap px-4 py-2 text-right"><Amount value={value} /></td>
      {previous !== undefined && <td className="whitespace-nowrap px-4 py-2 text-right text-muted-foreground"><Amount value={previous} /></td>}
    </tr>
  );
}

/** The whole journal behind a figure, with its source record and its reversal links. */
export function JournalDialog({ id, onClose }: { id: string | null; onClose: () => void }) {
  const ws = useWorkspace();
  const query = useQuery(journalDetailQuery(ws.org.id, id));
  const [reason, setReason] = useState("");
  const reverse = useAct((a: { id: string; reason: string }) => rpc("reverse_journal", { _entry: a.id, _reason: a.reason }), "Journal reversed", () => { setReason(""); onClose(); });
  return (
    <Dialog open={!!id} onOpenChange={(o) => { if (!o) { setReason(""); onClose(); } }}>
      <DialogContent className="max-h-[92vh] overflow-y-auto sm:max-w-3xl">
        <DialogHeader>
          <DialogTitle>Journal {query.data ? `#${query.data.entry_number}` : ""}</DialogTitle>
          <DialogDescription>Posted journals are never edited. A correction is a reversal, which is a new journal.</DialogDescription>
        </DialogHeader>
        <Loadable query={query}>
          {(j) => (
            <div className="space-y-3 text-sm">
              <dl className="grid grid-cols-2 gap-x-4 gap-y-2 md:grid-cols-4">
                {[
                  ["Date", formatDate(j.entry_date)], ["Legal entity", j.legal_entity_name], ["Source", JOURNAL_SOURCE[j.source_type] ?? j.source_type.replace(/_/g, " ")],
                  ["Total", formatMoney(j.total_amount, j.currency)], ["Posted", formatDateTime(j.posted_at, ws.org.timezone)], ["Posted by", j.posted_by || "—"],
                  ["Period", j.period ? `${j.period.name} (${j.period.status})` : "—"],
                ].map(([k, v]) => <div key={k}><dt className="text-xs text-muted-foreground">{k}</dt><dd className="font-medium">{v}</dd></div>)}
              </dl>
              <p className="font-medium">{j.description}</p>
              {j.reason && <p className="text-muted-foreground">Reason: {j.reason}</p>}
              <div className="flex flex-wrap gap-2">
                {j.reverses && <StatusPill tone="warning">Reverses journal #{j.reverses.entry_number}</StatusPill>}
                {j.reversed_by && <StatusPill tone="neutral">Reversed by journal #{j.reversed_by.entry_number}</StatusPill>}
                {j.event && <StatusPill tone="gold">From: {POSTING_EVENT[j.event.event_type] ?? j.event.event_type}, {j.event.station_name}, {formatDate(j.event.business_date)}</StatusPill>}
              </div>
              {!j.complete && <Notice tone="warning">Only the lines of stations you can see are shown, so they may not add up to the journal total.</Notice>}
              <div className="overflow-x-auto rounded-lg border">
                <table className="w-full min-w-[640px] text-sm">
                  <thead><tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
                    <th scope="col" className="px-3 py-2">Account</th><th scope="col" className="px-3 py-2">Station</th><th scope="col" className="px-3 py-2">Note</th>
                    <th scope="col" className="px-3 py-2 text-right">Litres</th><th scope="col" className="px-3 py-2 text-right">Debit</th><th scope="col" className="px-3 py-2 text-right">Credit</th>
                  </tr></thead>
                  <tbody>
                    {j.lines.map((l) => (
                      <tr key={l.line_no} className="border-b last:border-0 align-top">
                        <td className="px-3 py-1.5"><span className="mr-1.5 text-xs tabular-nums text-muted-foreground">{l.account_code}</span>{l.account_name}</td>
                        <td className="px-3 py-1.5">{l.station_name ?? "—"}</td>
                        <td className="max-w-[240px] px-3 py-1.5 text-xs text-muted-foreground">{l.memo}</td>
                        <td className="whitespace-nowrap px-3 py-1.5 text-right tabular-nums">{l.quantity === null ? "" : formatQuantity(l.quantity)}</td>
                        <td className="whitespace-nowrap px-3 py-1.5 text-right"><Amount value={l.debit} blankZero /></td>
                        <td className="whitespace-nowrap px-3 py-1.5 text-right"><Amount value={l.credit} blankZero /></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              {j.source_type === "operational_event" && !j.reversed_by && (
                <Notice>This journal came from an operational record. To correct it, reverse it from Operational Postings so that its stock value is corrected too.</Notice>
              )}
              {j.can_reverse && (
                <form className="space-y-2 rounded-lg border p-3" onSubmit={(e) => { e.preventDefault(); if (reason.trim()) reverse.mutate({ id: j.id, reason: reason.trim() }); }}>
                  <label htmlFor="rev-reason" className="text-sm font-medium">Reverse this journal</label>
                  <Textarea id="rev-reason" rows={2} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Reason for the reversal" />
                  <Button type="submit" variant="outline" disabled={reverse.isPending || !reason.trim()}>{reverse.isPending ? "Reversing…" : "Post reversal"}</Button>
                </form>
              )}
            </div>
          )}
        </Loadable>
      </DialogContent>
    </Dialog>
  );
}
