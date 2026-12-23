import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Bar, BarChart, CartesianGrid, LabelList, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import { ArrowRight, BarChart3, ChevronRight, Coins, Fuel, Landmark, Layers, Scale, Truck, Users } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { BASIS_LABEL, currentMonth, headline, overviewQuery, validateMonthSearch, type Overview } from "@/lib/overview";
import { businessToday, monthLabel, monthRange, recentMonths } from "@/lib/dates";
import { forecastReferenceMonth } from "@/lib/forecast-plan";
import { chartValue, formatCompact, formatMoney, formatPct, isNegative } from "@/lib/format";
import { cn } from "@/lib/utils";
import { pageHead } from "@/lib/head";
import { EmptyState, ErrorState, errorMessage, KpiCard, KpiSkeleton, PageHeader, Panel, Trend } from "@/components/app/page";
import { MonthPicker } from "@/components/app/month-picker";
import { OverviewMeta, scopeName } from "@/components/app/overview-meta";
import { Skeleton } from "@/components/ui/skeleton";
import { CfoDashboard } from "@/components/app/cfo-dashboard";
import { ForecastPlan } from "@/components/app/forecast-plan";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/finance/")({
  validateSearch: (search: Record<string, unknown>): { month?: string; view?: "cfo" | "forecast" } => ({
    ...validateMonthSearch(search),
    ...(search["view"] === "cfo" || search["view"] === "forecast" ? { view: search["view"] } : {}),
  }),
  head: () => pageHead("Finance Dashboard", "Consolidated financial performance from the general ledger: profit, cash, debts and station results."),
  component: FinancePage,
});

const axis = { fontSize: 11, fill: "var(--muted-foreground)" } as const;
const P_AND_L_SECTIONS = "revenue,cost_of_sales,operating_expense,other_income,other_expense,financing_expense,income_tax";

function FinancePage() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const tz = ws.org.timezone;
  const today = businessToday(new Date(), tz);
  const forecast = search.view === "forecast";
  const month = forecast ? forecastReferenceMonth(search.month, today) : search.month ?? currentMonth(tz);
  const { from, to } = monthRange(month, today);
  const allowed = ws.canAnywhere("finance.view");
  const cfo = search.view === "cfo";
  const query = useQuery({ ...overviewQuery(ws.org.id, from, to, ws.entityId, ws.stationId), enabled: allowed });
  const scope = scopeName(ws);

  const header = (
    <PageHeader
      section={cfo || forecast ? "GoFuel Intelligence" : "Finance and Accounting"}
      title={forecast ? "Forecast Planning" : cfo ? "CFO Dashboard" : "Finance Dashboard"}
      description={forecast ? `Plan revenue and fuel volume for ${scope} using a completed calendar month as a reference.` : cfo
        ? `Profit, cash and outstanding balances for ${scope}, based on posted journals.`
        : `Financial performance for ${scope}. Every figure is calculated in the ledger.`}
      actions={allowed && <>
        <Button asChild variant="outline">
          <Link to="/finance" search={{ ...validateMonthSearch(search), ...(cfo ? {} : { view: "cfo" }) }}>
            {cfo ? "Finance dashboard" : "CFO dashboard"}
          </Link>
        </Button>
        {!forecast && <Button asChild variant="outline">
          <Link to="/finance" search={{ ...validateMonthSearch(search), view: "forecast" }}>Forecast planning</Link>
        </Button>}
        {cfo && ws.can("audit.view") && <Button asChild variant="outline">
          <Link to="/audit/logs" search={{ view: "auditor" }}>Auditor dashboard</Link>
        </Button>}
        <MonthPicker value={month} onChange={(m) => void navigate({ search: (prev) => ({ ...prev, month: m }) })}
          {...(forecast ? { months: recentMonths(13, today).slice(1), label: "Reference month" } : {})} />
      </>}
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
  if (forecast) return (
    <div>
      {header}
      <OverviewMeta overview={o} scopeName={scope} />
      <ForecastPlan key={JSON.stringify([ws.org.id, ws.entityId, ws.stationId, month])} overview={o} currentMonth={today.slice(0, 7)} />
    </div>
  );
  if (cfo) return <div>{header}<OverviewMeta overview={o} scopeName={scope} /><CfoDashboard overview={o} canViewLedger={ws.canAnywhere("ledger.view")} /></div>;
  const cur = o.scope.currency;
  const head = headline(o);
  const range = { from, to };
  const monthly = o.monthly.map((m) => ({
    label: `${monthLabel(m.month, true)}${m.partial ? "*" : ""}`, h: chartValue(m.profit_before_tax), text: m.profit_before_tax, short: formatCompact(m.profit_before_tax, ""),
  }));
  const anyPartial = o.monthly.some((m) => m.partial);
  const t = o.station_total;

  return (
    <div>
      {header}
      <OverviewMeta overview={o} scopeName={scope} />

      <div className="grid grid-cols-2 gap-3 xl:grid-cols-6">
        <div className="relative col-span-2 overflow-hidden rounded-xl bg-primary p-5 text-primary-foreground shadow-card">
          <div className="flex items-center gap-3">
            <span className="inline-flex size-11 items-center justify-center rounded-full bg-ink text-primary"><Coins className="size-5" /></span>
            <span className="text-sm font-semibold">{head.label}</span>
          </div>
          <div className="mt-3 text-2xl font-bold tabular-nums tracking-tight 2xl:text-3xl">{formatMoney(head.value, cur)}</div>
          <div className="mt-2 text-sm">
            {head.change === null ? "No earlier figure to compare" : (
              <><b className="tabular-nums">{head.change.startsWith("-") ? "▼" : "▲"} {head.change.replace(/^-/, "")}%</b> against the {BASIS_LABEL[o.comparison.basis]}</>
            )}
          </div>
          <div className="mt-1 text-xs opacity-80">{head.note}</div>
          <Fuel className="pointer-events-none absolute -bottom-4 -right-2 size-28 opacity-15" strokeWidth={1.5} />
        </div>
        <KpiCard label="Revenue" value={formatCompact(o.pl.revenue, cur)} icon={BarChart3} to={{ section: "revenue", ...range }} footer={<Trend value={o.change.revenue_pct} />} />
        <KpiCard label="Gross profit" value={formatCompact(o.pl.gross_profit, cur)} icon={Layers} to={{ section: "revenue,cost_of_sales", ...range }} footer={<Trend value={o.change.gross_profit_pct} />} />
        <KpiCard label="Cash and bank" value={formatCompact(o.balances.cash_and_bank, cur)} icon={Landmark} to={{ subtype: "cash,bank", to }} footer={<span className="text-xs text-muted-foreground">Balance at period end</span>} />
        <KpiCard label="Fuel inventory" value={formatCompact(o.balances.inventory, cur)} icon={Fuel} to={{ subtype: "inventory", to }} footer={<span className="text-xs text-muted-foreground">Book value at period end</span>} />
      </div>

      <div className="mt-3 grid gap-3 md:grid-cols-2 xl:grid-cols-4">
        <BalanceCard icon={Users} label="Customer debts" value={formatCompact(o.balances.receivables, cur)} search={{ subtype: "receivable", to }} />
        <BalanceCard icon={Truck} label="Supplier debts" value={formatCompact(o.balances.payables, cur)} search={{ subtype: "payable", to }} />
        <BalanceCard icon={Layers} label="Total assets" value={formatCompact(o.balances.total_assets, cur)} search={{ type: "asset", to }} />
        <BalanceCard icon={Scale} label="Total liabilities" value={formatCompact(o.balances.total_liabilities, cur)} search={{ type: "liability", to }} />
      </div>
      {!o.scope.includes_unallocated && (
        <p className="mt-2 text-xs text-muted-foreground">Station view: only amounts recorded against the selected station are included. Head-office items such as loans, income tax and central bank movements are excluded.</p>
      )}

      <div className="mt-4 grid gap-4 xl:grid-cols-[minmax(0,1.5fr)_minmax(0,1fr)]">
        <Panel
          title="Monthly profitability"
          description={`${o.scope.includes_unallocated ? "Profit before tax" : "Station operating contribution before head-office items"}, six months to ${monthLabel(month)}${anyPartial ? " (* month to date)" : ""}`}
          action={<Link to="/finance/general-ledger" search={{ section: P_AND_L_SECTIONS, ...range }} className="inline-flex shrink-0 items-center gap-1 text-xs font-semibold text-gold-deep hover:underline">Open ledger <ArrowRight className="size-3.5" /></Link>}
        >
          <div className="h-64">
            <ResponsiveContainer>
              <BarChart data={monthly} margin={{ top: 24, left: 0, right: 8 }}>
                <CartesianGrid vertical={false} stroke="var(--border)" />
                <XAxis dataKey="label" tick={axis} tickLine={false} axisLine={false} />
                <YAxis tick={axis} tickLine={false} axisLine={false} tickFormatter={(v: number) => formatCompact(String(Math.round(v)), "")} width={48} />
                <Tooltip formatter={(_v, _n, item: { payload?: { text?: string } }) => [formatMoney(item.payload?.text, cur), "Profit before tax"]} cursor={{ fill: "var(--accent)" }} />
                <Bar isAnimationActive={false} dataKey="h" name="Profit before tax" fill="var(--chart-1)" radius={[4, 4, 0, 0]}>
                  <LabelList dataKey="short" position="top" style={{ fontSize: 11, fontWeight: 600, fill: "var(--foreground)" }} />
                </Bar>
              </BarChart>
            </ResponsiveContainer>
          </div>
        </Panel>

        <ProfitAndLoss o={o} range={range} />
      </div>

      <Panel className="mt-4" title="Station performance" description={`${monthLabel(month)} — operating profit is revenue less fuel cost and operating expenses; financing, tax and other items are never charged to stations`}>
        {o.stations.length === 0 ? <p className="py-8 text-center text-sm text-muted-foreground">No stations to show.</p> : (
          <div className="overflow-x-auto">
            <table className="w-full min-w-[720px] text-sm">
              <thead>
                <tr className="bg-secondary text-left text-xs font-semibold text-muted-foreground">
                  <th className="rounded-l-md px-3 py-2">Station</th>
                  {["Revenue", "Fuel cost", "Gross profit", "Operating expenses", "Operating profit", "Margin"].map((h) => <th key={h} className="px-3 py-2 text-right last:rounded-r-md">{h}</th>)}
                </tr>
              </thead>
              <tbody className="tabular-nums">
                {o.stations.map((r) => (
                  <tr key={r.id ?? "unallocated"} className="border-b last:border-0">
                    <td className="px-3 py-2 font-semibold">
                      {r.unallocated ? <span className="text-muted-foreground">{r.name}</span> : <><Fuel className="mr-2 inline size-4 text-gold-deep" />{r.code} – {r.name}</>}
                    </td>
                    <td className="px-3 py-2 text-right">{formatCompact(r.revenue, cur)}</td>
                    <td className="px-3 py-2 text-right">{formatCompact(r.cost_of_sales, cur)}</td>
                    <td className="px-3 py-2 text-right">{formatCompact(r.gross_profit, cur)}</td>
                    <td className="px-3 py-2 text-right">{formatCompact(r.operating_expenses, cur)}</td>
                    <td className={cn("px-3 py-2 text-right font-bold", isNegative(r.operating_profit) ? "text-destructive" : "text-gold-deep")}>{formatCompact(r.operating_profit, cur)}</td>
                    <td className="px-3 py-2 text-right"><span className="rounded-full bg-accent px-2 py-0.5 text-xs font-semibold">{formatPct(r.operating_margin_pct)}</span></td>
                  </tr>
                ))}
              </tbody>
              <tfoot className="tabular-nums">
                <tr className="bg-accent font-bold">
                  <td className="rounded-l-md px-3 py-2">Total ({t.station_count} {t.station_count === 1 ? "station" : "stations"})</td>
                  <td className="px-3 py-2 text-right">{formatCompact(t.revenue, cur)}</td>
                  <td className="px-3 py-2 text-right">{formatCompact(t.cost_of_sales, cur)}</td>
                  <td className="px-3 py-2 text-right">{formatCompact(t.gross_profit, cur)}</td>
                  <td className="px-3 py-2 text-right">{formatCompact(t.operating_expenses, cur)}</td>
                  <td className="px-3 py-2 text-right">{formatCompact(t.operating_profit, cur)}</td>
                  <td className="rounded-r-md px-3 py-2 text-right">{formatPct(t.operating_margin_pct)}</td>
                </tr>
              </tfoot>
            </table>
          </div>
        )}
      </Panel>
    </div>
  );
}

function ProfitAndLoss({ o, range }: { o: Overview; range: { from: string; to: string } }) {
  const cur = o.scope.currency;
  const full = o.scope.includes_unallocated;
  const rows: { label: string; value: string; section?: string; strong?: boolean; minus?: boolean }[] = [
    { label: "Revenue", value: o.pl.revenue, section: "revenue" },
    { label: "Cost of sales", value: o.pl.cost_of_sales, section: "cost_of_sales", minus: true },
    { label: "Gross profit", value: o.pl.gross_profit, strong: true },
    { label: "Operating expenses", value: o.pl.operating_expenses, section: "operating_expense", minus: true },
    { label: "Operating profit", value: o.pl.operating_profit, strong: true },
    ...(full ? [
      { label: "Other income", value: o.pl.other_income, section: "other_income" },
      { label: "Other expenses", value: o.pl.other_expenses, section: "other_expense", minus: true },
      { label: "Financing expenses", value: o.pl.financing_expenses, section: "financing_expense", minus: true },
      { label: "Profit before tax", value: o.pl.profit_before_tax, strong: true },
    ] : []),
  ];
  return (
    <Panel title="Profit and loss summary" description={`Gross margin ${formatPct(o.pl.gross_margin_pct)} · amounts in ${cur}`}>
      <ul className="text-sm">
        {rows.map((r) => (
          <li key={r.label} className={cn("flex items-center justify-between gap-3 border-b py-1.5 last:border-0", r.strong && "bg-secondary/60 px-2 font-bold")}>
            {r.section ? (
              <Link to="/finance/general-ledger" search={{ section: r.section, ...range }} className="truncate underline-offset-4 hover:underline">{r.minus ? "Less: " : ""}{r.label}</Link>
            ) : <span>{r.label}</span>}
            <span className={cn("shrink-0 tabular-nums", isNegative(r.value) && "text-destructive")}>{formatMoney(r.value, "")}</span>
          </li>
        ))}
        {full && (o.pl.income_tax_recorded ? (
          <>
            <li className="flex items-center justify-between gap-3 border-b py-1.5">
              <Link to="/finance/general-ledger" search={{ section: "income_tax", ...range }} className="underline-offset-4 hover:underline">Less: Income tax expense</Link>
              <span className="tabular-nums">{formatMoney(o.pl.income_tax_expense, "")}</span>
            </li>
            <li className="flex items-center justify-between gap-3 bg-accent px-2 py-1.5 font-bold">
              <span>Net profit after tax</span>
              <span className={cn("tabular-nums", isNegative(o.pl.net_profit_after_tax) && "text-destructive")}>{formatMoney(o.pl.net_profit_after_tax, "")}</span>
            </li>
          </>
        ) : (
          <li className="mt-2 rounded-md border border-dashed px-2 py-2 text-xs text-muted-foreground">
            Income tax has not been recorded for this period, so net profit after tax is not shown. No tax rate is assumed.
          </li>
        ))}
        {!full && (
          <li className="mt-2 rounded-md border border-dashed px-2 py-2 text-xs text-muted-foreground">
            Other income and expenses, financing and income tax belong to the legal entity and are not shown for a single station.
          </li>
        )}
      </ul>
    </Panel>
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
