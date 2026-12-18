import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { monthToDate, scopeArgs } from "@/lib/finance";
import { type ExpenseSummary } from "@/lib/money";
import { rpc, validateRange } from "@/lib/ops";
import { formatCount, formatDate, formatMoney, formatPct } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, Loadable, Notice, RangeInputs, Stat } from "@/components/app/ops";
import { Amount, NotAllowed } from "@/components/app/finance";
import { CsvButton } from "@/components/app/money";
import { scopeName } from "@/components/app/overview-meta";

export const Route = createFileRoute("/_authenticated/_app/expenses/")({
  validateSearch: validateRange,
  head: () => pageHead("Expense Dashboard", "Posted expenses by category, station and month, and what still waits for a decision."),
  component: ExpenseDashboard,
});

function ExpenseDashboard() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const { from, to } = monthToDate(search, ws.org.timezone);
  const allowed = ws.canAnywhere("expenses.view");
  const args = { _org: ws.org.id, _from: from, _to: to, ...scopeArgs(ws.entityId, ws.stationId) };
  const query = useQuery({ queryKey: ["ops", "money", "expense-summary", args], enabled: allowed, queryFn: () => rpc<ExpenseSummary>("expense_summary", args) });
  const header = <PageHeader section="Expenses" title="Expense Dashboard" description={`Expenses of ${scopeName(ws)} recorded through Expense Requests. Amounts are shown without recoverable tax.`}
    actions={<><RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />
      {query.data && <CsvButton name={`expenses-${from}-${to}`} rows={() => [["Category", "Expenses", `Amount (${query.data.currency})`, "Share %"], ...query.data.by_category.map((r) => [r.name, r.count, r.amount, r.share_pct])]} />}</>} />;
  if (!allowed) return <div>{header}<NotAllowed what="Expenses" /></div>;
  return (
    <div>
      {header}
      <Loadable query={query} height="h-96">
        {(d) => (
          <div className="space-y-4">
            <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
              <Stat label="Posted expenses" value={formatMoney(d.posted_total, d.currency)} note={`${formatCount(d.posted_count)} expenses, ${formatDate(d.from)} – ${formatDate(d.to)}`} />
              <Stat label="Waiting for approval" value={formatCount(d.waiting_approval)} note={<Link to="/expenses/requests" search={{ status: "submitted" }} className="hover:underline">{formatMoney(d.waiting_approval_total, d.currency)} in total</Link>} />
              <Stat label="Approved, not posted" value={formatCount(d.waiting_posting)} note={<Link to="/expenses/requests" search={{ status: "approved" }} className="hover:underline">Open the list</Link>} />
              <Stat label="Drafts" value={formatCount(d.drafts)} note="Not sent for approval yet" />
            </div>
            <div className="grid gap-4 lg:grid-cols-2">
              <Panel title="By category">
                <DataTable rows={d.by_category} rowKey={(r) => r.name} empty="No posted expense in this period." minWidth={420}
                  columns={[{ header: "Category", cell: (r) => r.name }, { header: "Expenses", align: "right", cell: (r) => formatCount(r.count) },
                    { header: "Amount", align: "right", cell: (r) => <Amount value={r.amount} /> }, { header: "Share", align: "right", cell: (r) => (r.share_pct === null ? "—" : formatPct(r.share_pct)) }]} />
              </Panel>
              <Panel title="By station">
                <DataTable rows={d.by_station} rowKey={(r) => r.name} empty="No posted expense in this period." minWidth={360}
                  columns={[{ header: "Station", cell: (r) => r.name }, { header: "Expenses", align: "right", cell: (r) => formatCount(r.count) }, { header: "Amount", align: "right", cell: (r) => <Amount value={r.amount} /> }]} />
              </Panel>
            </div>
            <Panel title="By month">
              <DataTable rows={d.by_month} rowKey={(r) => r.month} empty="No posted expense in this period." minWidth={360}
                columns={[{ header: "Month", cell: (r) => r.month }, { header: "Expenses", align: "right", cell: (r) => formatCount(r.count) }, { header: "Amount", align: "right", cell: (r) => <Amount value={r.amount} /> }]} />
            </Panel>
            <Notice>Cash expenses paid at a station during a shift reach the ledger through the station report, as "awaiting classification", until someone records them here against a category. Salaries, depreciation and journals entered by hand are in the Profit and Loss, not in this list.</Notice>
          </div>
        )}
      </Loadable>
    </div>
  );
}
