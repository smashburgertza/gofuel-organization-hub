import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { monthToDate } from "@/lib/finance";
import { type CashFlow } from "@/lib/money";
import { rpc, validateRange } from "@/lib/ops";
import { formatDate, formatMoney } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, Loadable, Notice, RangeInputs } from "@/components/app/ops";
import { Amount, NotAllowed, StatementRow } from "@/components/app/finance";
import { CsvButton, PrintButton } from "@/components/app/money";
import { scopeName } from "@/components/app/overview-meta";

export const Route = createFileRoute("/_authenticated/_app/finance/cash-flow")({
  validateSearch: validateRange,
  head: () => pageHead("Cash Flow Statement", "Where money came from and went to in a period, from the journals that moved cash and bank balances."),
  component: CashFlowPage,
});

function CashFlowPage() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const { from, to } = monthToDate(search, ws.org.timezone);
  const allowed = ws.canAnywhere("finance.view");
  const args = { _org: ws.org.id, _from: from, _to: to, ...(ws.entityId ? { _entity: ws.entityId } : {}) };
  const query = useQuery({ queryKey: ["ops", "money", "cash-flow", args], enabled: allowed && !ws.stationId, queryFn: () => rpc<CashFlow>("cash_flow_statement", args) });
  const header = <PageHeader section="Finance and Accounting" title="Cash Flow Statement" description={`Money in and out of the cash and bank accounts of ${scopeName(ws)}.`}
    actions={<><RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />
      {query.data && <CsvButton name={`cash-flow-${from}-${to}`} rows={() => [["Line", `Amount (${query.data.currency})`], ["Money at the start", query.data.opening],
        ...query.data.activities.flatMap((a) => [...a.lines.map((l) => [`${a.label}: ${l.label}`, l.amount]), [a.label, a.total]]), ["Net change", query.data.net_change], ["Money at the end", query.data.closing]]} />}
      <PrintButton /></>} />;
  if (!allowed) return <div>{header}<NotAllowed what="Financial statements" /></div>;
  if (ws.stationId) return <div>{header}<Notice>A cash flow statement is prepared for a legal entity. Clear the station filter in the top bar to see it.</Notice></div>;
  return (
    <div>
      {header}
      <Loadable query={query} height="h-96">
        {(d) => (
          <div className="space-y-3">
            <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
              <StatusPill tone={d.reconciles ? "success" : "danger"}>{d.reconciles ? "Agrees with the cash and bank balances of the ledger" : `Does not agree with the ledger by ${formatMoney(d.difference, d.currency)}`}</StatusPill>
              <span>{formatDate(d.from)} – {formatDate(d.to)}</span><span>Currency: {d.currency}</span><span>Direct method · Not audited</span>
            </div>
            <Panel>
              <div className="-m-4 overflow-x-auto">
                <table className="w-full min-w-[480px] text-sm">
                  <tbody>
                    <StatementRow label="Money at the start of the period" value={d.opening} strong />
                    {d.activities.map((a) => [
                      <tr key={a.activity} className="border-b"><td colSpan={2} className="px-4 pt-4 pb-1 text-xs font-semibold uppercase tracking-wide text-muted-foreground">{a.label}</td></tr>,
                      ...a.lines.map((l) => <StatementRow key={`${a.activity}-${l.label}`} label={l.label} value={l.amount} indent />),
                      a.lines.length === 0 ? <tr key={`${a.activity}-none`} className="border-b"><td colSpan={2} className="px-4 py-2 pl-8 text-muted-foreground">No movement</td></tr> : null,
                      <StatementRow key={`${a.activity}-total`} label={`Net money from ${a.label.toLowerCase()}`} value={a.total} strong />,
                    ])}
                    <StatementRow label="Net change in money" value={d.net_change} strong />
                    <StatementRow label="Money at the end of the period" value={d.closing} strong />
                  </tbody>
                </table>
              </div>
            </Panel>
            <Panel title="Cash and bank accounts">
              <DataTable rows={d.money_accounts} rowKey={(r) => r.code} empty="No cash or bank account has postings." minWidth={480}
                columns={[{ header: "Account", cell: (r) => <><span className="mr-1.5 text-xs tabular-nums text-muted-foreground">{r.code}</span>{r.name}</> },
                  { header: "At the start", align: "right", cell: (r) => <Amount value={r.opening} /> }, { header: "At the end", align: "right", cell: (r) => <Amount value={r.closing} /> }]} />
            </Panel>
            <Notice>Each line is the other side of the journals that moved cash or bank balances. Station cash counts as money; card, mobile money and bank transfer receipts count only when they are recorded as received in a bank account.</Notice>
          </div>
        )}
      </Loadable>
    </div>
  );
}
