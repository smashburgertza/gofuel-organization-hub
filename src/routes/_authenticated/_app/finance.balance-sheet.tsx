import { Fragment } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { type BalanceSheet } from "@/lib/finance";
import { rpc } from "@/lib/ops";
import { businessToday, isIsoDate } from "@/lib/dates";
import { formatDate, formatMoney } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, PageHeader, Panel, StatusPill } from "@/components/app/page";
import { Loadable, Notice } from "@/components/app/ops";
import { NotAllowed, StatementRow } from "@/components/app/finance";
import { Input } from "@/components/ui/input";

export const Route = createFileRoute("/_authenticated/_app/finance/balance-sheet")({
  validateSearch: (s: Record<string, unknown>): { date?: string } => { const d = s["date"]; return isIsoDate(d) ? { date: d } : {}; },
  head: () => pageHead("Balance Sheet", "Assets, liabilities and equity at a date, from posted journals."),
  component: BalanceSheetPage,
});

function BalanceSheetPage() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const date = search.date ?? businessToday(new Date(), ws.org.timezone);
  const allowed = ws.canAnywhere("finance.view");
  const args = { _org: ws.org.id, _as_of: date, ...(ws.entityId ? { _entity: ws.entityId } : {}) };
  const query = useQuery({ queryKey: ["ops", "fin", "bs", args], enabled: allowed && !ws.stationId, queryFn: () => rpc<BalanceSheet>("balance_sheet", args) });
  const header = <PageHeader section="Finance and Accounting" title="Balance Sheet" description="What the business owns and owes at a date, calculated from posted journals."
    actions={<Input type="date" aria-label="Balance sheet date" className="h-9 w-[160px] bg-card text-[13px]" value={date} onChange={(e) => { if (isIsoDate(e.target.value)) void navigate({ search: { date: e.target.value } }); }} />} />;
  if (!allowed) return <div>{header}<NotAllowed what="Financial information" /></div>;
  if (ws.stationId) return <div>{header}<EmptyState title="A balance sheet is prepared for a legal entity" description="A single station does not have its own balance sheet. Choose all stations or a legal entity in the top bar." /></div>;
  return (
    <div>
      {header}
      <Loadable query={query} height="h-96">
        {(b) => (
          <div className="space-y-3">
            <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
              <StatusPill tone={b.totals.balanced ? "success" : "danger"}>{b.totals.balanced ? "Assets equal liabilities and equity" : `Out of balance by ${formatMoney(b.totals.difference, b.currency)}`}</StatusPill>
              <span>At {formatDate(b.as_of)}</span><span>Currency: {b.currency}</span><span>Not audited</span>
            </div>
            <Panel>
              <div className="-m-4 overflow-x-auto">
                <table className="w-full min-w-[480px] text-sm">
                  <tbody>
                    {b.groups.map((g) => (
                      <Fragment key={g.account_type}>
                        <StatementRow label={g.label} value={g.total} strong />
                        {g.accounts.map((a) => (
                          <StatementRow key={a.code} indent sub value={a.amount}
                            label={<Link to="/finance/general-ledger" search={{ type: g.account_type, to: date }} className="hover:underline"><span className="mr-1.5 text-xs tabular-nums">{a.code}</span>{a.name}</Link>} />
                        ))}
                        {g.account_type === "equity" && <StatementRow indent sub label="Result to date, not yet transferred to retained earnings" value={b.result_to_date} />}
                      </Fragment>
                    ))}
                    <StatementRow label="Equity including result to date" value={b.totals.equity_and_result} strong />
                    <StatementRow label="Liabilities and equity" value={b.totals.liabilities_and_equity} strong />
                  </tbody>
                </table>
              </div>
            </Panel>
            <Notice>Year-end closing entries are not built yet, so the result of all periods is shown as one line under equity instead of being moved to retained earnings.</Notice>
          </div>
        )}
      </Loadable>
    </div>
  );
}
