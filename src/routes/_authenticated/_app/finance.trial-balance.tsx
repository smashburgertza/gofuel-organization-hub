import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { ACCOUNT_TYPE, monthToDate, scopeArgs, type AccountStatement, type TrialBalance } from "@/lib/finance";
import { rpc, validateRange } from "@/lib/ops";
import { formatCount, formatDate, formatMoney } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { Loadable, Notice, RangeInputs } from "@/components/app/ops";
import { Amount, JournalDialog, NotAllowed } from "@/components/app/finance";
import { scopeName } from "@/components/app/overview-meta";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";

export const Route = createFileRoute("/_authenticated/_app/finance/trial-balance")({
  validateSearch: validateRange,
  head: () => pageHead("Trial Balance", "Opening balance, movements and closing balance of every account for a period."),
  component: TrialBalancePage,
});

function TrialBalancePage() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const { from, to } = monthToDate(search, ws.org.timezone);
  const allowed = ws.canAnywhere("ledger.view");
  const [account, setAccount] = useState<string | null>(null);
  const [journal, setJournal] = useState<string | null>(null);
  const args = { _org: ws.org.id, _from: from, _to: to, ...scopeArgs(ws.entityId, ws.stationId) };
  const query = useQuery({ queryKey: ["ops", "fin", "tb", args], enabled: allowed, queryFn: () => rpc<TrialBalance>("trial_balance", args) });
  const statement = useQuery({ queryKey: ["ops", "fin", "statement", args, account], enabled: allowed && !!account, queryFn: () => rpc<AccountStatement>("account_statement", { ...args, _code: account, _limit: 500 }) });
  const header = <PageHeader section="Finance and Accounting" title="Trial Balance" description={`Accounts of ${scopeName(ws)}, from posted journals. Select an account to see its entries.`}
    actions={<RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />} />;
  if (!allowed) return <div>{header}<NotAllowed what="The ledger" /></div>;
  return (
    <div>
      {header}
      <Loadable query={query} height="h-96">
        {(t) => (
          <div className="space-y-3">
            <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
              {t.whole_books
                ? <StatusPill tone={t.totals.balanced ? "success" : "danger"}>{t.totals.balanced ? "Debits equal credits" : `Out of balance by ${formatMoney(t.totals.difference, t.currency)}`}</StatusPill>
                : <StatusPill tone="neutral">Station view: one station's lines do not balance on their own</StatusPill>}
              <span>{formatDate(t.from)} – {formatDate(t.to)}</span><span>Currency: {t.currency}</span><span>Not audited</span>
            </div>
            <Panel>
              {t.rows.length === 0 ? <p className="py-8 text-center text-sm text-muted-foreground">No posted journals up to this date.</p> : (
                <div className="-m-4 overflow-x-auto">
                  <table className="w-full min-w-[820px] text-sm">
                    <thead><tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
                      <th scope="col" className="px-4 py-2">Account</th><th scope="col" className="px-4 py-2">Type</th><th scope="col" className="px-4 py-2 text-right">Opening</th>
                      <th scope="col" className="px-4 py-2 text-right">Debit</th><th scope="col" className="px-4 py-2 text-right">Credit</th><th scope="col" className="px-4 py-2 text-right">Closing</th>
                    </tr></thead>
                    <tbody>
                      {t.rows.map((r) => (
                        <tr key={r.code} className="border-b last:border-0 hover:bg-accent/40">
                          <td className="px-4 py-1.5"><button type="button" className="text-left hover:underline" onClick={() => setAccount(r.code)}><span className="mr-1.5 text-xs tabular-nums text-muted-foreground">{r.code}</span>{r.name}</button></td>
                          <td className="px-4 py-1.5 text-muted-foreground">{ACCOUNT_TYPE[r.account_type] ?? r.account_type}</td>
                          <td className="px-4 py-1.5 text-right"><Amount value={r.opening} blankZero /></td>
                          <td className="px-4 py-1.5 text-right"><Amount value={r.debit} blankZero /></td>
                          <td className="px-4 py-1.5 text-right"><Amount value={r.credit} blankZero /></td>
                          <td className="px-4 py-1.5 text-right font-medium"><Amount value={r.closing} /></td>
                        </tr>
                      ))}
                    </tbody>
                    <tfoot><tr className="bg-secondary/60 font-semibold">
                      <td className="px-4 py-2" colSpan={3}>Totals for the period</td>
                      <td className="px-4 py-2 text-right"><Amount value={t.totals.debit} /></td><td className="px-4 py-2 text-right"><Amount value={t.totals.credit} /></td>
                      <td className="px-4 py-2 text-right text-xs font-normal text-muted-foreground">Closing debit {formatMoney(t.totals.closing_debit, "")} · credit {formatMoney(t.totals.closing_credit, "")}</td>
                    </tr></tfoot>
                  </table>
                </div>
              )}
            </Panel>
            <Notice>Opening and closing are debit minus credit; a negative figure is a credit balance.</Notice>
          </div>
        )}
      </Loadable>
      <Dialog open={!!account} onOpenChange={(o) => { if (!o) setAccount(null); }}>
        <DialogContent className="max-h-[92vh] overflow-y-auto sm:max-w-3xl">
          <DialogHeader>
            <DialogTitle>Account {account} {statement.data?.name ?? ""}</DialogTitle>
            <DialogDescription>{formatDate(from)} – {formatDate(to)}. Select a journal number to see the whole journal and its source.</DialogDescription>
          </DialogHeader>
          <Loadable query={statement}>
            {(s) => (
              <div className="space-y-2 text-sm">
                <p className="text-muted-foreground">Opening {formatMoney(s.opening, s.currency)} · {formatCount(s.count)} entries · closing <b className="text-foreground">{formatMoney(s.closing, s.currency)}</b></p>
                <div className="overflow-x-auto rounded-lg border">
                  <table className="w-full min-w-[640px] text-sm">
                    <thead><tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
                      <th scope="col" className="px-3 py-2">Date</th><th scope="col" className="px-3 py-2">Journal</th><th scope="col" className="px-3 py-2">Description</th>
                      <th scope="col" className="px-3 py-2 text-right">Debit</th><th scope="col" className="px-3 py-2 text-right">Credit</th><th scope="col" className="px-3 py-2 text-right">Balance</th>
                    </tr></thead>
                    <tbody>
                      {s.rows.map((r, i) => (
                        <tr key={`${r.journal_entry_id}:${i}`} className="border-b last:border-0">
                          <td className="whitespace-nowrap px-3 py-1.5 tabular-nums">{formatDate(r.entry_date)}</td>
                          <td className="px-3 py-1.5"><button type="button" className="font-semibold tabular-nums text-gold-deep hover:underline" onClick={() => setJournal(r.journal_entry_id)}>#{r.entry_number}</button></td>
                          <td className="max-w-[260px] truncate px-3 py-1.5 text-muted-foreground" title={r.memo ?? r.description}>{r.memo ?? r.description}{r.station_name ? ` · ${r.station_name}` : ""}</td>
                          <td className="px-3 py-1.5 text-right"><Amount value={r.debit} blankZero /></td><td className="px-3 py-1.5 text-right"><Amount value={r.credit} blankZero /></td>
                          <td className="px-3 py-1.5 text-right"><Amount value={r.balance} /></td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
                {s.count > s.rows.length && <p className="text-xs text-muted-foreground">Showing the first {formatCount(s.rows.length)} entries. Narrow the dates to see the rest.</p>}
              </div>
            )}
          </Loadable>
        </DialogContent>
      </Dialog>
      <JournalDialog id={journal} onClose={() => setJournal(null)} />
    </div>
  );
}
