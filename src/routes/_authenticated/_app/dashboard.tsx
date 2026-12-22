import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import {
  Area, AreaChart, Bar, BarChart, CartesianGrid, Cell, Pie, PieChart, ResponsiveContainer, Tooltip, XAxis, YAxis,
} from "recharts";
import {
  Banknote, Coins, Droplets, Fuel, HandCoins, Landmark, LineChart, Sparkles, TrendingUp,
  Truck, ListChecks,
} from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { homeProfile } from "@/lib/home";
import { RoleHome } from "@/components/app/role-home";
import { currentMonth, headline, overviewQuery, validateMonthSearch } from "@/lib/overview";
import { monthLabel, monthRange, businessToday } from "@/lib/dates";
import { chartValue, formatCompact, formatMoney, formatPct, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, ErrorState, errorMessage, KpiCard, KpiSkeleton, PageHeader, Panel, Trend } from "@/components/app/page";
import { MonthPicker } from "@/components/app/month-picker";
import { OverviewMeta, scopeName } from "@/components/app/overview-meta";
import { Skeleton } from "@/components/ui/skeleton";

export const Route = createFileRoute("/_authenticated/_app/dashboard")({
  validateSearch: validateMonthSearch,
  head: () => pageHead("Executive Dashboard", "Consolidated performance of your petrol stations, calculated from the general ledger."),
  component: DashboardPage,
});

const PIE_COLORS = ["var(--chart-1)", "var(--chart-2)", "var(--chart-3)", "var(--chart-4)"];
const axis = { fontSize: 11, fill: "var(--muted-foreground)" } as const;
// Axis ticks are approximate scale marks, not figures.
const tick = (v: number) => formatCompact(String(Math.round(v)), "");

function SetupGuidance() {
  const ws = useWorkspace();
  if (ws.stations.length > 0 || !ws.canAnywhere("stations.view")) return null;
  return (
    <div className="mb-4 rounded-xl border border-gold/40 bg-accent/50 p-4 sm:p-5">
      <div className="flex items-start gap-3">
        <ListChecks className="mt-0.5 size-5 shrink-0 text-gold-deep" />
        <div className="min-w-0">
          <h2 className="font-semibold">Finish setting up your first station</h2>
          <p className="mt-1 text-sm text-muted-foreground">Add the station first, then confirm its products, tanks, pumps and operating settings before recording a shift.</p>
          <div className="mt-3 flex flex-col gap-2 sm:flex-row">
            <Link to="/stations" className="inline-flex min-h-11 items-center justify-center rounded-md bg-primary px-4 text-sm font-semibold text-primary-foreground">Add or review stations</Link>
            {ws.canAnywhere("inventory.view") && <Link to="/settings/products" className="inline-flex min-h-11 items-center justify-center rounded-md border bg-background px-4 text-sm font-semibold">Review fuel products</Link>}
          </div>
        </div>
      </div>
    </div>
  );
}

function DashboardPage() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const tz = ws.org.timezone;
  const month = search.month ?? currentMonth(tz);
  const { from, to } = monthRange(month, businessToday(new Date(), tz));
  const profile = homeProfile(ws.grants);
  const taskHome = profile === "manager" || profile === "attendant";
  const allowed = !taskHome && ws.canAnywhere("finance.view");
  const query = useQuery({ ...overviewQuery(ws.org.id, from, to, ws.entityId, ws.stationId), enabled: allowed });
  const scope = scopeName(ws);

  const header = (
    <PageHeader
      section="Overview"
      title={profile === "accountant" ? "Accounting Dashboard" : "Executive Dashboard"}
      description={`Business performance for ${scope}, calculated in the ledger from posted journals.`}
      actions={<MonthPicker value={month} onChange={(m) => void navigate({ search: { month: m } })} />}
    />
  );

  if (!allowed) {
    return (
      <div>
        <PageHeader section="Overview" title="Home" description="Your role-specific tasks and accessible station information." />
        <SetupGuidance />
        <RoleHome profile={profile} />
      </div>
    );
  }
  if (query.isError) return <div>{header}<SetupGuidance /><RoleHome profile={profile} /><ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} /></div>;
  if (!query.data) {
    return (
      <div>
        {header}
        <SetupGuidance />
        <RoleHome profile={profile} />
        <div className="grid grid-cols-2 gap-3 md:grid-cols-3 xl:grid-cols-4"><KpiSkeleton count={9} /></div>
        <div className="mt-4 grid gap-4 xl:grid-cols-2"><Skeleton className="h-72 rounded-xl" /><Skeleton className="h-72 rounded-xl" /></div>
      </div>
    );
  }

  const o = query.data;
  const cur = o.scope.currency;
  const head = headline(o);
  const range = { from, to };
  const asOf = { to };
  const monthly = o.monthly.map((m) => ({ label: `${monthLabel(m.month, true)}${m.partial ? "*" : ""}`, h: chartValue(m.profit_before_tax), text: m.profit_before_tax }));
  const stationBars = o.stations.filter((s) => !s.unallocated).map((s) => ({ name: s.name, revenue: chartValue(s.revenue), profit: chartValue(s.operating_profit), revenueText: s.revenue, profitText: s.operating_profit }));
  const daily = o.daily.map((p) => ({ day: p.day.slice(8), h: chartValue(p.revenue), text: p.revenue }));
  const pie = o.products.map((p) => ({ ...p, h: chartValue(p.revenue) }));
  const topExpenses = o.expenses.slice(0, 8);
  const maxExpense = Math.max(1, ...topExpenses.map((e) => chartValue(e.amount)));
  const anyPartial = o.monthly.some((m) => m.partial);

  return (
    <div>
      {header}
      <SetupGuidance />
      {profile !== "owner" && <RoleHome profile={profile} />}
      <OverviewMeta overview={o} scopeName={scope} />

      {o.meta.journal_count === 0 && (
        <div className="mb-4">
          <EmptyState
            title="No posted journals in this period"
            description="Figures appear here as soon as transactions are posted to the ledger. Use Fuel Operations to review unposted station activity, or open the demonstration organization to see a complete example."
            action={<Link to="/onboarding" className="text-sm font-semibold text-gold-deep underline-offset-4 hover:underline">Open the demonstration organization</Link>}
          />
        </div>
      )}

      <div className="grid grid-cols-2 gap-3 md:grid-cols-3 xl:grid-cols-4">
        <KpiCard label="Total revenue" value={formatCompact(o.pl.revenue, cur)} icon={TrendingUp} to={{ section: "revenue", ...range }} footer={<Trend value={o.change.revenue_pct} />} />
        <KpiCard label="Gross profit" value={formatCompact(o.pl.gross_profit, cur)} icon={Coins} to={{ section: "revenue,cost_of_sales", ...range }} footer={<Trend value={o.change.gross_profit_pct} />} />
        <KpiCard label="Operating profit" value={formatCompact(o.pl.operating_profit, cur)} icon={LineChart} to={{ section: "revenue,cost_of_sales,operating_expense", ...range }} footer={<Trend value={o.change.operating_profit_pct} />} />
        <KpiCard label={head.label} value={formatCompact(head.value, cur)} icon={Banknote}
          to={{ section: o.scope.includes_unallocated ? "revenue,cost_of_sales,operating_expense,other_income,other_expense,financing_expense,income_tax" : "revenue,cost_of_sales,operating_expense", ...range }}
          footer={<Trend value={head.change} />} />
        <KpiCard label="Fuel litres sold" value={`${formatQuantity(o.pl.litres_sold)} L`} icon={Droplets} to={{ section: "revenue", ...range }} footer={<span className="text-xs text-muted-foreground">Fuel margin {o.pl.fuel_margin_per_litre === null ? "—" : formatMoney(o.pl.fuel_margin_per_litre, cur)} per litre</span>} />
        <KpiCard label="Fuel inventory value" value={formatCompact(o.balances.inventory, cur)} icon={Fuel} to={{ subtype: "inventory", ...asOf }} footer={<span className="text-xs text-muted-foreground">Book value at period end</span>} />
        <KpiCard label="Cash and bank" value={formatCompact(o.balances.cash_and_bank, cur)} icon={Landmark} to={{ subtype: "cash,bank", ...asOf }} footer={<span className="text-xs text-muted-foreground">Cash {formatCompact(o.balances.cash, "")} · Bank {formatCompact(o.balances.bank, "")}</span>} />
        <KpiCard label="Corporate receivables" value={formatCompact(o.balances.receivables, cur)} icon={HandCoins} to={{ subtype: "receivable", ...asOf }} footer={<span className="text-xs text-muted-foreground">Owed by customers</span>} />
        <KpiCard label="Supplier payables" value={formatCompact(o.balances.payables, cur)} icon={Truck} to={{ subtype: "payable", ...asOf }} footer={<span className="text-xs text-muted-foreground">Owed to suppliers</span>} />
      </div>
      <p className="mt-2 text-xs text-muted-foreground">{head.note}.</p>
      {profile === "owner" && <div className="mt-4"><RoleHome profile={profile} /></div>}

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
                <YAxis tick={axis} tickLine={false} axisLine={false} tickFormatter={tick} width={48} />
                <Tooltip formatter={(_v, _n, item: { payload?: { text?: string } }) => [formatMoney(item.payload?.text, cur), "Revenue"]} labelFormatter={(l) => `Day ${l}`} />
                <Area isAnimationActive={false} type="monotone" dataKey="h" name="Revenue" stroke="var(--gold-deep)" strokeWidth={2} fill="url(#rev)" />
              </AreaChart>
            </ResponsiveContainer>
          </div>
        </Panel>

        <Panel title="Profitability trend" description={`${o.scope.includes_unallocated ? "Profit before tax" : "Station operating contribution before head-office items"}, six months to ${monthLabel(month)}${anyPartial ? " (* month to date)" : ""}`}>
          <div className="h-60">
            <ResponsiveContainer>
              <BarChart data={monthly} margin={{ left: 0, right: 8, top: 8 }}>
                <CartesianGrid vertical={false} stroke="var(--border)" />
                <XAxis dataKey="label" tick={axis} tickLine={false} axisLine={false} />
                <YAxis tick={axis} tickLine={false} axisLine={false} tickFormatter={tick} width={48} />
                <Tooltip formatter={(_v, _n, item: { payload?: { text?: string } }) => [formatMoney(item.payload?.text, cur), "Profit before tax"]} cursor={{ fill: "var(--accent)" }} />
                <Bar isAnimationActive={false} dataKey="h" name="Profit before tax" fill="var(--chart-1)" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </Panel>

        <Panel title="Sales by station" description="Revenue and operating profit (revenue less fuel cost and station operating expenses)">
          <div className="h-60">
            <ResponsiveContainer>
              <BarChart data={stationBars} margin={{ left: 0, right: 8, top: 8 }}>
                <CartesianGrid vertical={false} stroke="var(--border)" />
                <XAxis dataKey="name" tick={axis} tickLine={false} axisLine={false} />
                <YAxis tick={axis} tickLine={false} axisLine={false} tickFormatter={tick} width={48} />
                <Tooltip
                  formatter={(_v, name, item: { payload?: { revenueText?: string; profitText?: string } }) =>
                    [formatMoney(name === "Revenue" ? item.payload?.revenueText : item.payload?.profitText, cur), name]}
                  cursor={{ fill: "var(--accent)" }}
                />
                <Bar isAnimationActive={false} dataKey="revenue" name="Revenue" fill="var(--chart-1)" radius={[4, 4, 0, 0]} />
                <Bar isAnimationActive={false} dataKey="profit" name="Operating profit" fill="var(--chart-2)" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </Panel>

        <Panel title="Petrol versus diesel" description="Share of product revenue and litres">
          <div className="grid h-60 grid-cols-2 items-center gap-2">
            <ResponsiveContainer>
              <PieChart>
                <Pie isAnimationActive={false} data={pie} dataKey="h" nameKey="name" innerRadius={52} outerRadius={84} paddingAngle={2} stroke="none">
                  {pie.map((p, i) => <Cell key={p.id} fill={PIE_COLORS[i % PIE_COLORS.length] ?? "var(--chart-1)"} />)}
                </Pie>
                <Tooltip formatter={(_v, name, item: { payload?: { revenue?: string } }) => [formatMoney(item.payload?.revenue, cur), name]} />
              </PieChart>
            </ResponsiveContainer>
            <ul className="space-y-3 text-sm">
              {o.products.map((p, i) => (
                <li key={p.id}>
                  <div className="flex items-center gap-2 font-semibold">
                    <span className="size-2.5 rounded-full" style={{ background: PIE_COLORS[i % PIE_COLORS.length] }} />
                    {p.name}
                    <span className="ml-auto tabular-nums">{formatPct(p.revenue_share_pct)}</span>
                  </div>
                  <div className="pl-[18px] text-xs text-muted-foreground tabular-nums">{formatCompact(p.revenue, cur)} · {formatQuantity(p.litres)} L</div>
                </li>
              ))}
              {o.products.length === 0 && <li className="text-muted-foreground">No fuel sales in this period.</li>}
            </ul>
          </div>
        </Panel>

        <Panel title="Expenses by account" description="Largest expense accounts in the period, with their profit-and-loss section">
          {topExpenses.length === 0 ? <p className="py-8 text-center text-sm text-muted-foreground">No expenses posted in this period.</p> : (
            <ul className="space-y-2.5">
              {topExpenses.map((e) => (
                <li key={e.code} className="text-sm">
                  <div className="flex justify-between gap-3">
                    <span className="truncate">{e.name} <span className="text-xs text-muted-foreground">· {e.section.replace(/_/g, " ")}</span></span>
                    <span className="shrink-0 font-semibold tabular-nums">{formatCompact(e.amount, cur)}</span>
                  </div>
                  <div className="mt-1 h-1.5 rounded-full bg-secondary">
                    <div className="h-full rounded-full bg-primary" style={{ width: `${Math.min(100, Math.max(2, (chartValue(e.amount) / maxExpense) * 100))}%` }} />
                  </div>
                </li>
              ))}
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
