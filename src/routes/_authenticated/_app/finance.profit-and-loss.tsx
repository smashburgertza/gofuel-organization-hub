import { Fragment } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { monthToDate, scopeArgs, type ProfitAndLoss } from "@/lib/finance";
import { BASIS_LABEL, type ComparisonBasis } from "@/lib/overview";
import { rpc, validateRange } from "@/lib/ops";
import { formatDate, formatPct } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { Loadable, Notice, RangeInputs } from "@/components/app/ops";
import { NotAllowed, StatementRow } from "@/components/app/finance";
import { scopeName } from "@/components/app/overview-meta";

export const Route = createFileRoute("/_authenticated/_app/finance/profit-and-loss")({
  validateSearch: validateRange,
  head: () => pageHead("Profit and Loss", "Revenue, cost of sales, expenses and profit for a period, with the previous period beside it."),
  component: ProfitAndLossPage,
});

function ProfitAndLossPage() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const { from, to } = monthToDate(search, ws.org.timezone);
  const allowed = ws.canAnywhere("finance.view");
  const args = { _org: ws.org.id, _from: from, _to: to, ...scopeArgs(ws.entityId, ws.stationId) };
  const query = useQuery({ queryKey: ["ops", "fin", "pl", args], enabled: allowed, queryFn: () => rpc<ProfitAndLoss>("profit_and_loss", args) });
  const header = <PageHeader section="Finance and Accounting" title="Profit and Loss" description={`Result of ${scopeName(ws)}, calculated from posted journals.`}
    actions={<RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />} />;
  if (!allowed) return <div>{header}<NotAllowed what="Financial information" /></div>;
  return (
    <div>
      {header}
      <Loadable query={query} height="h-96">
        {(p) => {
          const sec = (k: string) => p.sections.find((s) => s.section === k);
          const block = (k: string) => {
            const s = sec(k);
            if (!s) return null;
            return (
              <Fragment key={k}>
                <StatementRow label={s.label} value={s.amount} previous={s.previous} strong />
                {s.accounts.map((a) => (
                  <StatementRow key={a.code} indent sub value={a.amount} previous={a.previous}
                    label={<Link to="/finance/general-ledger" search={{ section: k, from, to }} className="hover:underline"><span className="mr-1.5 text-xs tabular-nums">{a.code}</span>{a.name}</Link>} />
                ))}
              </Fragment>
            );
          };
          return (
            <div className="space-y-3">
              <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
                {!p.whole_books && <StatusPill tone="neutral">Station view: head-office items are not included</StatusPill>}
                {p.whole_books && !p.income_tax_recorded && <StatusPill tone="neutral">Pre-tax — no income tax recorded</StatusPill>}
                <span>{formatDate(p.from)} – {formatDate(p.to)}</span>
                <span>Compared with {formatDate(p.comparison.from)} – {formatDate(p.comparison.to)} ({BASIS_LABEL[p.comparison.basis as ComparisonBasis] ?? p.comparison.basis})</span>
                <span>Currency: {p.currency}</span><span>Not audited</span>
              </div>
              <Panel>
                <div className="-m-4 overflow-x-auto">
                  <table className="w-full min-w-[560px] text-sm">
                    <thead><tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
                      <th scope="col" className="px-4 py-2">&nbsp;</th><th scope="col" className="px-4 py-2 text-right">This period</th><th scope="col" className="px-4 py-2 text-right">Previous period</th>
                    </tr></thead>
                    <tbody>
                      {block("revenue")}{block("cost_of_sales")}
                      <StatementRow label={`Gross profit${p.totals.gross_margin_pct ? ` (${formatPct(p.totals.gross_margin_pct)} of revenue)` : ""}`} value={p.totals.gross_profit} previous={p.previous.gross_profit} strong />
                      {block("operating_expense")}
                      <StatementRow label="Operating profit" value={p.totals.operating_profit} previous={p.previous.operating_profit} strong />
                      {p.whole_books && <>{block("other_income")}{block("other_expense")}{block("financing_expense")}
                        <StatementRow label="Profit before tax" value={p.totals.profit_before_tax} previous={p.previous.profit_before_tax} strong />
                        {p.income_tax_recorded && <>{block("income_tax")}<StatementRow label="Net profit after tax" value={p.totals.net_profit} previous={p.previous.net_profit} strong /></>}</>}
                    </tbody>
                  </table>
                </div>
              </Panel>
              <Notice>Sales posted from operations are sales by meter at the prices in effect, and cost of sales is the moving average cost of the litres sold. Shortages under review are not in this statement until they are written off by a journal.</Notice>
            </div>
          );
        }}
      </Loadable>
    </div>
  );
}
