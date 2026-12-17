import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Bar, BarChart, CartesianGrid, LabelList, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import { ArrowRight, BarChart3, ChevronRight, Coins, Fuel, Landmark, Layers, Scale, Truck, Users } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { currentMonth, derive, overviewQuery, validateMonthSearch } from "@/lib/overview";
import { monthLabel, monthRange } from "@/lib/dates";
import { formatCompact, formatMoney, formatPct, pctChange } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, ErrorState, errorMessage, KpiCard, KpiSkeleton, PageHeader, Panel, Trend } from "@/components/app/page";
import { MonthPicker } from "@/components/app/month-picker";
import { OverviewMeta } from "@/components/app/overview-meta";
import { Skeleton } from "@/components/ui/skeleton";

export const Route = createFileRoute("/_authenticated/_app/finance/")({
  validateSearch: validateMonthSearch,
  head: () => pageHead("Finance Dashboard", "Consolidated financial performance from the general ledger: profit, cash, debts and station results."),
  component: FinancePage,
});

const axis = { fontSize: 11, fill: "var(--muted-foreground)" } as const;

function FinancePage() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const month = search.month ?? currentMonth();
  const { from, to } = monthRange(month);
  const allowed = ws.canAnywhere("finance.view");
  const query = useQuery({ ...overviewQuery(ws.org.id, from, to, ws.stationId), enabled: allowed });
  const cur = ws.org.currency;
  const stationName = ws.stationId ? (ws.stations.find((s) => s.id === ws.stationId)?.name ?? "Station") : `All stations (${ws.stations.length})`;

  const header = (
    <PageHeader
      section="Finance and Accounting"
      title="Finance Dashboard"
      description={`Consolidated financial performance for ${ws.stationId ? stationName : `your ${ws.stations.length} petrol stations`}.`}
      actions={<MonthPicker value={month} onChange={(m) => void navigate({ search: { month: m } })} />}
    />
  );

  if (!allowed) return <div>{header}<EmptyState title="Financial information is not part of your role" description="Ask an organization owner for a role that includes financial viewing." /></div>;
  if (query.isError) return <div>{header}<ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} /></div>;
  if (!query.data) {
    return (
      <div>
        {header}
        <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-4"><KpiSkeleton count={8} /></div>
        <Skeleton className="mt-4 h-72 rounded-xl" />
      </div>
    );
  }

  const o = query.data;
  const d = derive(o);
  const range = { from, to };
  const monthly = o.monthly.map((m) => ({ label: monthLabel(m.month, true), net_profit: m.net_profit }));
  const rows = o.stations.map((s) => {
    const gross = s.revenue - s.cost_of_sales;
    const operating = gross - s.expenses;
    return { ...s, gross, operating, margin: s.revenue ? (operating / s.revenue) * 100 : null };
  });
  const total = rows.reduce((a, r) => ({ revenue: a.revenue + r.revenue, cost: a.cost + r.cost_of_sales, gross: a.gross + r.gross, expenses: a.expenses + r.expenses, operating: a.operating + r.operating }), { revenue: 0, cost: 0, gross: 0, expenses: 0, operating: 0 });

  return (
    <div>
      {header}
      <OverviewMeta overview={o} stationName={stationName} />

      <div className="grid gap-3 xl:grid-cols-[minmax(0,1.5fr)_repeat(4,minmax(0,1fr))]">
        <div className="relative overflow-hidden rounded-xl bg-primary p-5 text-primary-foreground shadow-card md:col-span-2 xl:col-span-1">
          <div className="flex items-center gap-3">
            <span className="inline-flex size-11 items-center justify-center rounded-full bg-ink text-primary"><Coins className="size-5" /></span>
            <span className="text-sm font-semibold">Consolidated net profit</span>
          </div>
          <div className="mt-3 text-3xl font-bold tabular-nums tracking-tight">{formatMoney(d.netProfit, cur)}</div>
          <div className="mt-2 text-sm">
            {(() => {
              const change = pctChange(d.netProfit, d.previousNetProfit);
              return change === null ? "No earlier period to compare" : <><b className="tabular-nums">{change >= 0 ? "▲" : "▼"} {Math.abs(change).toFixed(1)}%</b> compared with the previous {o.scope.to.slice(8) === "01" ? "day" : "period of the same length"}</>;
            })()}
          </div>
          <Fuel className="pointer-events-none absolute -bottom-4 -right-2 size-28 opacity-15" strokeWidth={1.5} />
        </div>
        <KpiCard label="Revenue" value={formatCompact(o.kpis.revenue, cur)} icon={BarChart3} to={{ type: "revenue", ...range }} footer={<Trend value={pctChange(o.kpis.revenue, o.previous.revenue)} />} />
        <KpiCard label="Gross profit" value={formatCompact(d.grossProfit, cur)} icon={Layers} to={{ type: "cost_of_sales", ...range }} footer={<Trend value={pctChange(d.grossProfit, d.previousGrossProfit)} />} />
        <KpiCard label="Cash and bank" value={formatCompact(o.balances.cash + o.balances.bank, cur)} icon={Landmark} to={{ subtype: "cash,bank", to }} footer={<span className="text-xs text-muted-foreground">Balance at period end</span>} />
        <KpiCard label="Fuel inventory" value={formatCompact(o.balances.inventory, cur)} icon={Fuel} to={{ subtype: "inventory", to }} footer={<span className="text-xs text-muted-foreground">Book value at period end</span>} />
      </div>

      <div className="mt-3 grid gap-3 md:grid-cols-2 xl:grid-cols-4">
        <BalanceCard icon={Users} label="Customer debts" value={formatCompact(o.balances.receivables, cur)} search={{ subtype: "receivable", to }} />
        <BalanceCard icon={Truck} label="Supplier debts" value={formatCompact(o.balances.payables, cur)} search={{ subtype: "payable", to }} />
        <BalanceCard icon={Layers} label="Total assets" value={formatCompact(o.balances.total_assets, cur)} search={{ type: "asset", to }} />
        <BalanceCard icon={Scale} label="Total liabilities" value={formatCompact(o.balances.total_liabilities, cur)} search={{ type: "liability", to }} />
      </div>
      {!o.scope.organization_wide && (
        <p className="mt-2 text-xs text-muted-foreground">Balances show only amounts recorded against the selected station; organization-level items such as loans and head-office bank movements are excluded.</p>
      )}

      <div className="mt-4 grid gap-4 xl:grid-cols-[minmax(0,1.6fr)_minmax(0,1fr)]">
        <Panel title="Monthly profitability" description="Net profit for the last six months" action={<Link to="/finance/general-ledger" search={{ type: "revenue", ...range }} className="inline-flex items-center gap-1 text-xs font-semibold text-gold-deep hover:underline">Open ledger <ArrowRight className="size-3.5" /></Link>}>
          <div className="h-64">
            <ResponsiveContainer>
              <BarChart data={monthly} margin={{ top: 24, left: 0, right: 8 }}>
                <CartesianGrid vertical={false} stroke="var(--border)" />
                <XAxis dataKey="label" tick={axis} tickLine={false} axisLine={false} />
                <YAxis tick={axis} tickLine={false} axisLine={false} tickFormatter={(v: number) => formatCompact(v, "").trim()} width={48} />
                <Tooltip formatter={(v: number) => formatMoney(v, cur)} cursor={{ fill: "var(--accent)" }} />
                <Bar dataKey="net_profit" name="Net profit" fill="var(--chart-1)" radius={[4, 4, 0, 0]}>
                  <LabelList dataKey="net_profit" position="top" formatter={(v: number) => formatCompact(v, "").trim()} style={{ fontSize: 11, fontWeight: 600, fill: "var(--foreground)" }} />
                </Bar>
              </BarChart>
            </ResponsiveContainer>
          </div>
        </Panel>

        <Panel title="Expense breakdown" description={`${monthLabel(month)} by account`}>
          {o.expenses.length === 0 ? <p className="py-10 text-center text-sm text-muted-foreground">No expenses posted in this period.</p> : (
            <ul className="divide-y text-sm">
              {o.expenses.slice(0, 9).map((e) => (
                <li key={e.code} className="flex items-center justify-between gap-3 py-1.5">
                  <span className="truncate"><span className="mr-2 text-xs tabular-nums text-muted-foreground">{e.code}</span>{e.name}</span>
                  <span className="shrink-0 font-semibold tabular-nums">{formatCompact(e.amount, cur)}</span>
                </li>
              ))}
            </ul>
          )}
        </Panel>
      </div>

      <Panel className="mt-4" title="Station performance" description={`${monthLabel(month)} — operating profit after station expenses`}>
        {rows.length === 0 ? <p className="py-8 text-center text-sm text-muted-foreground">No stations to show.</p> : (
          <div className="overflow-x-auto">
            <table className="w-full min-w-[720px] text-sm">
              <thead>
                <tr className="bg-secondary text-left text-xs font-semibold text-muted-foreground">
                  <th className="rounded-l-md px-3 py-2">Station</th>
                  {["Revenue", "Fuel cost", "Gross profit", "Expenses", "Operating profit", "Margin"].map((h) => <th key={h} className="px-3 py-2 text-right last:rounded-r-md">{h}</th>)}
                </tr>
              </thead>
              <tbody className="tabular-nums">
                {rows.map((r) => (
                  <tr key={r.id} className="border-b last:border-0">
                    <td className="px-3 py-2 font-semibold"><Fuel className="mr-2 inline size-4 text-gold-deep" />{r.code} – {r.name}</td>
                    <td className="px-3 py-2 text-right">{formatCompact(r.revenue, cur)}</td>
                    <td className="px-3 py-2 text-right">{formatCompact(r.cost_of_sales, cur)}</td>
                    <td className="px-3 py-2 text-right">{formatCompact(r.gross, cur)}</td>
                    <td className="px-3 py-2 text-right">{formatCompact(r.expenses, cur)}</td>
                    <td className="px-3 py-2 text-right font-bold text-gold-deep">{formatCompact(r.operating, cur)}</td>
                    <td className="px-3 py-2 text-right"><span className="rounded-full bg-accent px-2 py-0.5 text-xs font-semibold">{formatPct(r.margin)}</span></td>
                  </tr>
                ))}
              </tbody>
              <tfoot className="tabular-nums">
                <tr className="bg-accent font-bold">
                  <td className="rounded-l-md px-3 py-2">Total ({rows.length} stations)</td>
                  <td className="px-3 py-2 text-right">{formatCompact(total.revenue, cur)}</td>
                  <td className="px-3 py-2 text-right">{formatCompact(total.cost, cur)}</td>
                  <td className="px-3 py-2 text-right">{formatCompact(total.gross, cur)}</td>
                  <td className="px-3 py-2 text-right">{formatCompact(total.expenses, cur)}</td>
                  <td className="px-3 py-2 text-right">{formatCompact(total.operating, cur)}</td>
                  <td className="rounded-r-md px-3 py-2 text-right">{formatPct(total.revenue ? (total.operating / total.revenue) * 100 : null)}</td>
                </tr>
              </tfoot>
            </table>
          </div>
        )}
      </Panel>
    </div>
  );
}

function BalanceCard({ icon: Icon, label, value, search }: { icon: typeof Users; label: string; value: string; search: { type?: string; subtype?: string; to: string } }) {
  return (
    <Link to="/finance/general-ledger" search={search} className="flex items-center gap-3 rounded-xl border bg-card p-4 shadow-card transition-colors hover:border-gold" aria-label={`${label}: ${value}. Open supporting ledger lines`}>
      <span className="inline-flex size-10 shrink-0 items-center justify-center rounded-lg bg-accent text-gold-deep"><Icon className="size-5" /></span>
      <span className="min-w-0 flex-1">
        <span className="block text-xs font-medium text-muted-foreground">{label}</span>
        <span className="block truncate text-lg font-bold tabular-nums">{value}</span>
      </span>
      <ChevronRight className="size-4 shrink-0 text-muted-foreground" />
    </Link>
  );
}
