import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import {
  Area, AreaChart, Bar, BarChart, CartesianGrid, Cell, Pie, PieChart, ResponsiveContainer, Tooltip, XAxis, YAxis,
} from "recharts";
import {
  AlertTriangle, Banknote, ClipboardCheck, Coins, Droplets, Fuel, HandCoins, Landmark, LineChart, Sparkles, TrendingUp,
  Truck, Wallet,
} from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { currentMonth, derive, overviewQuery, validateMonthSearch } from "@/lib/overview";
import { monthLabel, monthRange } from "@/lib/dates";
import { formatCompact, formatMoney, formatNumber, formatPct, pctChange } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, ErrorState, errorMessage, KpiCard, KpiSkeleton, PageHeader, Panel, PendingCard, Trend } from "@/components/app/page";
import { MonthPicker } from "@/components/app/month-picker";
import { OverviewMeta } from "@/components/app/overview-meta";
import { Skeleton } from "@/components/ui/skeleton";

export const Route = createFileRoute("/_authenticated/_app/dashboard")({
  validateSearch: validateMonthSearch,
  head: () => pageHead("Executive Dashboard", "Consolidated performance of your petrol stations, calculated from the general ledger."),
  component: DashboardPage,
});

const PIE_COLORS = ["var(--chart-1)", "var(--chart-2)", "var(--chart-3)", "var(--chart-4)"];
const axis = { fontSize: 11, fill: "var(--muted-foreground)" } as const;
const compactTick = (v: number) => formatCompact(v, "").trim();

function DashboardPage() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const month = search.month ?? currentMonth();
  const { from, to } = monthRange(month);
  const allowed = ws.canAnywhere("finance.view");
  const query = useQuery({ ...overviewQuery(ws.org.id, from, to, ws.stationId), enabled: allowed });
  const stationName = ws.stationId ? (ws.stations.find((s) => s.id === ws.stationId)?.name ?? "Station") : `All stations (${ws.stations.length})`;
  const cur = ws.org.currency;

  const header = (
    <PageHeader
      section="Overview"
      title="Executive Dashboard"
      description={`Business performance for ${stationName.toLowerCase().startsWith("all") ? "all your stations" : stationName}, calculated from posted journals.`}
      actions={<MonthPicker value={month} onChange={(m) => void navigate({ search: { month: m } })} />}
    />
  );

  if (!allowed) {
    return (
      <div>
        {header}
        <EmptyState title="Financial information is not part of your role" description="Ask an organization owner to give you a role that includes financial viewing if you need this dashboard." />
      </div>
    );
  }
  if (query.isError) return <div>{header}<ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} /></div>;
  if (!query.data) {
    return (
      <div>
        {header}
        <div className="grid grid-cols-2 gap-3 md:grid-cols-3 xl:grid-cols-4"><KpiSkeleton count={12} /></div>
        <div className="mt-4 grid gap-4 xl:grid-cols-2"><Skeleton className="h-72 rounded-xl" /><Skeleton className="h-72 rounded-xl" /></div>
      </div>
    );
  }

  const o = query.data;
  const d = derive(o);
  const range = { from, to };
  const asOf = { to };
  const monthly = o.monthly.map((m) => ({ ...m, label: monthLabel(m.month, true) }));
  const stationBars = [...o.stations].sort((a, b) => a.code.localeCompare(b.code)).map((s) => ({ name: s.name, revenue: s.revenue, profit: s.revenue - s.cost_of_sales - s.expenses }));
  const daily = o.daily.map((p) => ({ day: p.day.slice(8), revenue: p.revenue }));
  const topExpenses = o.expenses.slice(0, 8);

  return (
    <div>
      {header}
      <OverviewMeta overview={o} stationName={stationName} />

      {o.meta.journal_count === 0 && (
        <div className="mb-4">
          <EmptyState
            title="No posted journals in this period"
            description="Figures appear here as soon as transactions are posted to the ledger. Daily station operations arrive with Phase 2; meanwhile you can open the demonstration organization to see a complete example."
            action={<Link to="/onboarding" className="text-sm font-semibold text-gold-deep underline-offset-4 hover:underline">Open the demonstration organization</Link>}
          />
        </div>
      )}

      <div className="grid grid-cols-2 gap-3 md:grid-cols-3 xl:grid-cols-4">
        <KpiCard label="Total revenue" value={formatCompact(o.kpis.revenue, cur)} icon={TrendingUp} to={{ type: "revenue", ...range }} footer={<Trend value={pctChange(o.kpis.revenue, o.previous.revenue)} />} />
        <KpiCard label="Gross profit" value={formatCompact(d.grossProfit, cur)} icon={Coins} to={{ type: "cost_of_sales", ...range }} footer={<Trend value={pctChange(d.grossProfit, d.previousGrossProfit)} />} />
        <KpiCard label="Operating profit" value={formatCompact(d.operatingProfit, cur)} icon={LineChart} to={{ type: "expense", ...range }} footer={<span className="text-xs text-muted-foreground">Before financing costs</span>} />
        <KpiCard label="Net profit" value={formatCompact(d.netProfit, cur)} icon={Banknote} to={{ type: "expense", ...range }} footer={<Trend value={pctChange(d.netProfit, d.previousNetProfit)} />} />
        <KpiCard label="Fuel litres sold" value={`${formatNumber(o.kpis.litres_sold)} L`} icon={Droplets} to={{ type: "revenue", ...range }} footer={<span className="text-xs text-muted-foreground">Margin {d.marginPerLitre === null ? "—" : `${cur} ${formatNumber(d.marginPerLitre, 0)}`} per litre</span>} />
        <KpiCard label="Fuel inventory value" value={formatCompact(o.balances.inventory, cur)} icon={Fuel} to={{ subtype: "inventory", ...asOf }} footer={<span className="text-xs text-muted-foreground">Book value at period end</span>} />
        <KpiCard label="Cash and bank" value={formatCompact(o.balances.cash + o.balances.bank, cur)} icon={Landmark} to={{ subtype: "cash,bank", ...asOf }} footer={<span className="text-xs text-muted-foreground">Cash {formatCompact(o.balances.cash, "")} · Bank {formatCompact(o.balances.bank, "")}</span>} />
        <KpiCard label="Corporate receivables" value={formatCompact(o.balances.receivables, cur)} icon={HandCoins} to={{ subtype: "receivable", ...asOf }} footer={<span className="text-xs text-muted-foreground">Owed by customers</span>} />
        <KpiCard label="Supplier payables" value={formatCompact(o.balances.payables, cur)} icon={Truck} to={{ subtype: "payable", ...asOf }} footer={<span className="text-xs text-muted-foreground">Owed to suppliers</span>} />
        <PendingCard label="Unresolved cash shortages" icon={Wallet} note="Available with Fuel Operations (Phase 2)" />
        <PendingCard label="Unexplained fuel variances" icon={AlertTriangle} note="Available with Fuel Operations (Phase 2)" />
        <PendingCard label="Reports submitted" icon={ClipboardCheck} note="Available with Fuel Operations (Phase 2)" />
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-2">
        <Panel title="Revenue trend" description={`Daily revenue, ${monthLabel(month)}`}>
          <div className="h-60">
            <ResponsiveContainer>
              <AreaChart data={daily} margin={{ left: 0, right: 8, top: 8 }}>
                <defs>
                  <linearGradient id="rev" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="0%" stopColor="var(--chart-1)" stopOpacity={0.55} />
                    <stop offset="100%" stopColor="var(--chart-1)" stopOpacity={0.05} />
                  </linearGradient>
                </defs>
                <CartesianGrid vertical={false} stroke="var(--border)" />
                <XAxis dataKey="day" tick={axis} tickLine={false} axisLine={false} />
                <YAxis tick={axis} tickLine={false} axisLine={false} tickFormatter={compactTick} width={48} />
                <Tooltip formatter={(v: number) => formatMoney(v, cur)} labelFormatter={(l) => `Day ${l}`} />
                <Area isAnimationActive={false} type="monotone" dataKey="revenue" name="Revenue" stroke="var(--gold-deep)" strokeWidth={2} fill="url(#rev)" />
              </AreaChart>
            </ResponsiveContainer>
          </div>
        </Panel>

        <Panel title="Profitability trend" description="Net profit, last six months">
          <div className="h-60">
            <ResponsiveContainer>
              <BarChart data={monthly} margin={{ left: 0, right: 8, top: 8 }}>
                <CartesianGrid vertical={false} stroke="var(--border)" />
                <XAxis dataKey="label" tick={axis} tickLine={false} axisLine={false} />
                <YAxis tick={axis} tickLine={false} axisLine={false} tickFormatter={compactTick} width={48} />
                <Tooltip formatter={(v: number) => formatMoney(v, cur)} cursor={{ fill: "var(--accent)" }} />
                <Bar isAnimationActive={false} dataKey="net_profit" name="Net profit" fill="var(--chart-1)" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </Panel>

        <Panel title="Sales by station" description="Revenue and profit after station expenses">
          <div className="h-60">
            <ResponsiveContainer>
              <BarChart data={stationBars} margin={{ left: 0, right: 8, top: 8 }}>
                <CartesianGrid vertical={false} stroke="var(--border)" />
                <XAxis dataKey="name" tick={axis} tickLine={false} axisLine={false} />
                <YAxis tick={axis} tickLine={false} axisLine={false} tickFormatter={compactTick} width={48} />
                <Tooltip formatter={(v: number) => formatMoney(v, cur)} cursor={{ fill: "var(--accent)" }} />
                <Bar isAnimationActive={false} dataKey="revenue" name="Revenue" fill="var(--chart-1)" radius={[4, 4, 0, 0]} />
                <Bar isAnimationActive={false} dataKey="profit" name="Station profit" fill="var(--chart-2)" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </Panel>

        <Panel title="Petrol versus diesel" description="Share of fuel revenue and litres">
          <div className="grid h-60 grid-cols-2 items-center gap-2">
            <ResponsiveContainer>
              <PieChart>
                <Pie isAnimationActive={false} data={o.products} dataKey="revenue" nameKey="name" innerRadius={52} outerRadius={84} paddingAngle={2} stroke="none">
                  {o.products.map((p, i) => <Cell key={p.id} fill={PIE_COLORS[i % PIE_COLORS.length] ?? "var(--chart-1)"} />)}
                </Pie>
                <Tooltip formatter={(v: number) => formatMoney(v, cur)} />
              </PieChart>
            </ResponsiveContainer>
            <ul className="space-y-3 text-sm">
              {o.products.map((p, i) => (
                <li key={p.id}>
                  <div className="flex items-center gap-2 font-semibold">
                    <span className="size-2.5 rounded-full" style={{ background: PIE_COLORS[i % PIE_COLORS.length] }} />
                    {p.name}
                    <span className="ml-auto tabular-nums">{formatPct(o.kpis.revenue ? (p.revenue / o.kpis.revenue) * 100 : null)}</span>
                  </div>
                  <div className="pl-[18px] text-xs text-muted-foreground tabular-nums">{formatCompact(p.revenue, cur)} · {formatNumber(p.litres)} L</div>
                </li>
              ))}
              {o.products.length === 0 && <li className="text-muted-foreground">No fuel sales in this period.</li>}
            </ul>
          </div>
        </Panel>

        <Panel title="Operating expenses" description="Largest expense accounts in the period">
          {topExpenses.length === 0 ? <p className="py-8 text-center text-sm text-muted-foreground">No expenses posted in this period.</p> : (
            <ul className="space-y-2.5">
              {topExpenses.map((e) => {
                const max = topExpenses[0]?.amount ?? 1;
                return (
                  <li key={e.code} className="text-sm">
                    <div className="flex justify-between gap-3">
                      <span className="truncate">{e.name}</span>
                      <span className="shrink-0 font-semibold tabular-nums">{formatCompact(e.amount, cur)}</span>
                    </div>
                    <div className="mt-1 h-1.5 rounded-full bg-secondary">
                      <div className="h-full rounded-full bg-primary" style={{ width: `${Math.max(2, (e.amount / max) * 100)}%` }} />
                    </div>
                  </li>
                );
              })}
            </ul>
          )}
        </Panel>

        <Panel title="AI executive briefing" description="Daily summary, risks and recommended actions">
          <div className="flex h-full min-h-40 flex-col items-center justify-center rounded-lg border border-dashed px-6 py-8 text-center">
            <Sparkles className="size-6 text-gold-deep" />
            <p className="mt-2 text-sm font-semibold">Not available yet</p>
            <p className="mt-1 max-w-sm text-xs text-muted-foreground">The briefing is written by GoFuel Intelligence from verified records. It arrives in Phase 5 and is never simulated.</p>
          </div>
        </Panel>
      </div>
    </div>
  );
}
