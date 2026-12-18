import { useRef, useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Upload } from "lucide-react";
import { toast } from "sonner";

import { useWorkspace } from "@/lib/workspace";
import { parseStatementCsv, type Reconciliation } from "@/lib/money";
import { rpc } from "@/lib/ops";
import { formatCount, formatDate, formatMoney } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, PageHeader, Panel, StatusPill } from "@/components/app/page";
import { Loadable, Notice, Stat, useAct } from "@/components/app/ops";
import { Amount, EntityChooser, JournalDialog, NotAllowed, useEntity } from "@/components/app/finance";
import { useFinSetup } from "@/components/app/money";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

interface Search { account?: string }
export const Route = createFileRoute("/_authenticated/_app/cash/reconciliation")({
  validateSearch: (s: Record<string, unknown>): Search => { const v = s["account"]; return typeof v === "string" && /^[0-9a-f-]{36}$/.test(v) ? { account: v } : {}; },
  head: () => pageHead("Bank Reconciliation", "Import a bank statement and match its lines to the ledger."),
  component: BankReconciliation,
});

function BankReconciliation() {
  const ws = useWorkspace();
  const entity = useEntity();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const allowed = ws.canAnywhere("cash.view");
  const setup = useFinSetup();
  const banks = (setup.data?.financial_accounts ?? []).filter((f) => f.kind === "bank");
  const accountId = banks.find((b) => b.id === search.account)?.id ?? banks[0]?.id;
  const [line, setLine] = useState<string | null>(null);
  const [picked, setPicked] = useState<string[]>([]);
  const [journal, setJournal] = useState<string | null>(null);
  const file = useRef<HTMLInputElement>(null);
  const query = useQuery({
    queryKey: ["ops", "money", "reconciliation", ws.org.id, accountId], enabled: allowed && !!accountId,
    queryFn: () => rpc<Reconciliation>("bank_reconciliation", { _org: ws.org.id, _account: accountId }),
  });
  const importLines = useAct(async (a: { name: string; lines: unknown[] }) => {
    const res = await rpc<{ imported: number; skipped: number }>("import_bank_statement", { _account: accountId, _file_name: a.name, _lines: a.lines });
    toast.message(`${formatCount(res.imported)} lines imported, ${formatCount(res.skipped)} already loaded and skipped`);
  }, "Statement read");
  const match = useAct<void>(() => rpc("match_bank_line", { _line: line, _journal_lines: picked }), "Matched", () => { setLine(null); setPicked([]); });
  const unmatch = useAct((id: string) => rpc("unmatch_bank_line", { _line: id }), "Match removed");
  async function onFile(f: File | undefined) {
    if (!f) return;
    const parsed = parseStatementCsv(await f.text());
    if (file.current) file.current.value = "";
    if (parsed.error) { toast.error(parsed.error); return; }
    importLines.mutate({ name: f.name, lines: parsed.lines });
  }
  const header = <PageHeader section="Cash and Bank" title="Bank Reconciliation" description="Compare the bank's statement with the ledger. A statement line never posts anything: it is matched to what people recorded."
    actions={banks.length > 0 ? (
      <Select value={accountId ?? ""} onValueChange={(v) => { setLine(null); setPicked([]); void navigate({ search: { account: v } }); }}>
        <SelectTrigger className="h-9 w-64" aria-label="Bank account"><SelectValue placeholder="Bank account" /></SelectTrigger>
        <SelectContent>{banks.map((b) => <SelectItem key={b.id} value={b.id}>{b.name}</SelectItem>)}</SelectContent>
      </Select>) : undefined} />;
  if (!allowed) return <div>{header}<NotAllowed what="Cash and bank" /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  if (setup.data && banks.length === 0) return <div>{header}<EmptyState title="No bank account yet" description="Add a bank account under Bank Accounts, then import its statement here." /></div>;
  return (
    <div>
      {header}
      <Loadable query={query} height="h-96">
        {(d) => (
          <div className="space-y-4">
            <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
              <Stat label="Balance in the ledger" value={formatMoney(d.ledger_balance, d.currency)} note={`As at ${formatDate(d.as_of)}`} />
              <Stat label="Ledger lines not on a statement" value={formatMoney(d.ledger_unmatched, d.currency)} note={`${formatCount(d.ledger_lines.length)} lines`} />
              <Stat label="Statement lines not in the ledger" value={formatMoney(d.statement_unmatched, d.currency)} note={`${formatCount(d.statement_count - d.matched_count)} of ${formatCount(d.statement_count)} lines`} />
              <Stat label="Balance the bank should show" value={formatMoney(d.expected_bank_balance, d.currency)} note="Ledger balance, less ledger lines not at the bank, plus statement lines not in the ledger" />
            </div>
            <Notice>Compare "Balance the bank should show" with the closing balance printed on the statement{d.last_statement_date ? ` (last imported line: ${formatDate(d.last_statement_date)})` : ""}. No bank is connected; statements are imported as a CSV file with the columns date, description, reference, amount (money in as a positive amount, money out as a negative one).</Notice>
            <div className="grid gap-4 2xl:grid-cols-2">
              <Panel title="Bank statement lines" description="Choose one line that is not matched yet."
                action={d.can_import ? <><input ref={file} type="file" accept=".csv,text/csv" className="hidden" aria-label="Statement file" onChange={(e) => void onFile(e.target.files?.[0])} />
                  <Button size="sm" variant="outline" disabled={importLines.isPending} onClick={() => file.current?.click()}><Upload /> Import CSV</Button></> : undefined}>
                {d.statement_lines.length === 0 ? <p className="py-8 text-center text-sm text-muted-foreground">No statement imported for this account.</p> : (
                  <div className="-m-4 max-h-[520px] overflow-auto">
                    <table className="w-full min-w-[430px] text-sm">
                      <thead><tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground"><th scope="col" className="px-3 py-2">Date</th><th scope="col" className="px-3 py-2">Description</th><th scope="col" className="px-3 py-2 text-right">Amount</th><th scope="col" className="px-3 py-2" /></tr></thead>
                      <tbody>
                        {d.statement_lines.map((s) => (
                          <tr key={s.id} className={`border-b last:border-0 align-top ${line === s.id ? "bg-accent" : ""}`}>
                            <td className="whitespace-nowrap px-3 py-2">{formatDate(s.line_date)}</td>
                            <td className="px-3 py-2">{s.description}{s.reference && <div className="text-xs text-muted-foreground">{s.reference}</div>}</td>
                            <td className="whitespace-nowrap px-3 py-2 text-right"><Amount value={s.amount} /></td>
                            <td className="px-3 py-2 text-right">
                              {s.status === "matched" ? <><StatusPill tone="success">Matched {s.matched_to}</StatusPill>{d.can_match && <Button size="sm" variant="ghost" className="ml-1" disabled={unmatch.isPending} onClick={() => unmatch.mutate(s.id)}>Remove</Button>}</>
                                : d.can_match ? <Button size="sm" variant={line === s.id ? "default" : "outline"} onClick={() => { setLine(line === s.id ? null : s.id); setPicked([]); }}>{line === s.id ? "Chosen" : "Choose"}</Button> : <StatusPill tone="warning">Not matched</StatusPill>}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                )}
              </Panel>
              <Panel title="Ledger lines not matched" description="Tick the ledger lines that make up the chosen statement line. Their total must equal it exactly."
                action={d.can_match ? <Button size="sm" disabled={!line || picked.length === 0 || match.isPending} onClick={() => match.mutate()}>Match {picked.length > 0 ? `${picked.length} line${picked.length > 1 ? "s" : ""}` : ""}</Button> : undefined}>
                {d.ledger_lines.length === 0 ? <p className="py-8 text-center text-sm text-muted-foreground">Every ledger line of this account is matched.</p> : (
                  <div className="-m-4 max-h-[520px] overflow-auto">
                    <table className="w-full min-w-[430px] text-sm">
                      <thead><tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground"><th scope="col" className="px-3 py-2" /><th scope="col" className="px-3 py-2">Date</th><th scope="col" className="px-3 py-2">Journal</th><th scope="col" className="px-3 py-2 text-right">Amount</th></tr></thead>
                      <tbody>
                        {d.ledger_lines.map((l) => (
                          <tr key={l.id} className="border-b last:border-0 align-top">
                            <td className="px-3 py-2"><Checkbox aria-label={`Journal ${l.entry_number}`} disabled={!line || !d.can_match} checked={picked.includes(l.id)} onCheckedChange={(c) => setPicked((p) => (c ? [...p, l.id] : p.filter((x) => x !== l.id)))} /></td>
                            <td className="whitespace-nowrap px-3 py-2">{formatDate(l.entry_date)}</td>
                            <td className="px-3 py-2"><button type="button" className="text-left font-medium hover:underline" onClick={() => setJournal(l.journal_entry_id)}>#{l.entry_number}</button> {l.description}{l.memo && <div className="text-xs text-muted-foreground">{l.memo}</div>}</td>
                            <td className="whitespace-nowrap px-3 py-2 text-right"><Amount value={l.amount} /></td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                )}
              </Panel>
            </div>
          </div>
        )}
      </Loadable>
      <JournalDialog id={journal} onClose={() => setJournal(null)} />
    </div>
  );
}
