import type { ReactNode } from "react";
import { useQuery } from "@tanstack/react-query";
import {
  Area, Bar, BarChart, CartesianGrid, Cell, ComposedChart, Legend, Line, Pie, PieChart, ResponsiveContainer, Tooltip, XAxis, YAxis,
} from "recharts";
import { Building2, Fuel, HandCoins, LifeBuoy, ReceiptText, Users, type LucideIcon } from "lucide-react";

import { monthLabel } from "@/lib/dates";
import { chartValue, formatCompact, formatCount, formatDate, formatMoney } from "@/lib/format";
import { label, platformQuery, type Health, type Overview, type Trends } from "@/lib/platform";
import { cn } from "@/lib/utils";
import { Loadable } from "@/components/app/ops";
import { Panel } from "@/components/app/page";

const axis = { fontSize: 11, fill: "var(--muted-foreground)" } as const;
const darkAxis = { fontSize: 11, fill: "var(--sidebar-foreground)", opacity: 0.6 } as const;
// Axis ticks are approximate scale marks, not figures.
const moneyTick = (v: number) => formatCompact(String(Math.round(v)), "");
const STATUS_COLOR: Record<string, string> = {
  active: "var(--chart-1)", trial: "var(--chart-5)", grace: "var(--chart-3)", expired: "var(--chart-4)", cancelled: "var(--chart-4)",
  suspended: "var(--destructive)", no_plan: "var(--border)",
};
const STATUS_NAME: Record<string, string> = { active: "Paying", trial: "On trial", grace: "Grace period", expired: "Expired", cancelled: "Cancelled", suspended: "Suspended", no_plan: "No plan" };

function Tile({ icon: Icon, label: text, value, note, tone }: { icon: LucideIcon; label: string; value: ReactNode; note?: string; tone?: "danger" }) {
  return (
    <div className="grid grid-cols-[auto_minmax(0,1fr)] items-start gap-3 rounded-xl border bg-card p-4 shadow-card">
      <span className={cn("inline-flex size-9 shrink-0 items-center justify-center rounded-lg", tone === "danger" ? "bg-destructive/10 text-destructive" : "bg-gold-muted text-gold-deep")}>
        <Icon className="size-[18px]" />
      </span>
      <div className="min-w-0">
        <div className="truncate text-xs font-medium text-muted-foreground">{text}</div>
        <div className="mt-0.5 text-xl font-bold tabular-nums">{value}</div>
        {note && <div className="mt-0.5 text-xs text-muted-foreground">{note}</div>}
      </div>
    </div>
  );
}

function DarkStat({ label: text, value }: { label: string; value: string }) {
  return (
    <div className="min-w-0">
      <div className="text-[11px] text-sidebar-foreground/60">{text}</div>
      <div className="truncate text-sm font-semibold tabular-nums">{value}</div>
    </div>
  );
}

function Bars({ rows, empty }: { rows: { name: string; value: number; note?: string }[]; empty: string }) {
  if (rows.length === 0) return <p className="text-sm text-muted-foreground">{empty}</p>;
  const max = Math.max(1, ...rows.map((r) => r.value));
  return (
    <ul className="space-y-3">
      {rows.map((r) => (
        <li key={r.name} className="text-sm">
          <div className="flex justify-between gap-3">
            <span className="truncate">{r.name}{r.note && <span className="text-xs text-muted-foreground"> · {r.note}</span>}</span>
            <span className="shrink-0 font-semibold tabular-nums">{formatCount(r.value)}</span>
          </div>
          <div className="mt-1 h-2 rounded-full bg-secondary"><div className="h-full rounded-full bg-primary" style={{ width: `${Math.max(r.value > 0 ? 3 : 0, (r.value / max) * 100)}%` }} /></div>
        </li>
      ))}
    </ul>
  );
}

/** The headline band and tiles. Every figure is read from the database as it is. */
export function Snapshot() {
  const overview = useQuery(platformQuery<Overview>("overview", "platform_overview"));
  const trends = useQuery(platformQuery<Trends>("trends", "platform_trends"));
  const health = useQuery(platformQuery<Health>("health", "platform_health"));
  const growth = (trends.data?.months ?? []).map((m) => ({ label: monthLabel(m.month, true), customers: m.organizations, stations: m.stations }));
  return (
    <Loadable query={overview} height="h-72">
      {(k) => (
        <>
          <div className="grid gap-5 rounded-xl bg-sidebar p-5 text-sidebar-foreground shadow-card lg:grid-cols-[minmax(0,1fr)_minmax(0,1.3fr)]">
            <div className="min-w-0">
              <div className="text-xs font-medium text-sidebar-foreground/70">Recurring revenue per month</div>
              <div className="mt-1 truncate text-3xl font-bold tracking-tight text-primary tabular-nums md:text-4xl">{formatMoney(k.mrr, k.currency)}</div>
              <div className="mt-1 text-xs text-sidebar-foreground/60">
                {k.custom_priced > 0 ? `${formatCount(k.custom_priced)} custom-priced not included. ` : ""}What the plans would bill for {formatCount(k.billable_stations)} stations on a paying plan, not money received.
              </div>
              <div className="mt-5 grid grid-cols-3 gap-3 border-t border-sidebar-border pt-4">
                <DarkStat label="Per year" value={formatCompact(k.arr, k.currency)} />
                <DarkStat label="Owed to GoFuel" value={formatCompact(k.outstanding, k.currency)} />
                <DarkStat label="Overdue invoices" value={formatCount(k.overdue_invoices)} />
              </div>
            </div>
            <div className="min-w-0">
              <div className="flex flex-wrap items-center justify-between gap-2 text-xs text-sidebar-foreground/70">
                <span className="font-medium">Customers and stations, last 12 months</span>
                <span className="flex gap-3">
                  <span className="flex items-center gap-1.5"><span className="size-2 rounded-full bg-primary" />Stations</span>
                  <span className="flex items-center gap-1.5"><span className="size-2 rounded-full bg-sidebar-foreground" />Customers</span>
                </span>
              </div>
              <div className="mt-2 h-40">
                {trends.data && (
                  <ResponsiveContainer>
                    <ComposedChart data={growth} margin={{ left: 0, right: 8, top: 8, bottom: 0 }}>
                      <defs>
                        <linearGradient id="pfStations" x1="0" y1="0" x2="0" y2="1">
                          <stop offset="0%" stopColor="var(--primary)" stopOpacity={0.5} />
                          <stop offset="100%" stopColor="var(--primary)" stopOpacity={0.03} />
                        </linearGradient>
                      </defs>
                      <CartesianGrid vertical={false} stroke="var(--sidebar-border)" />
                      <XAxis dataKey="label" tick={darkAxis} tickLine={false} axisLine={false} />
                      <YAxis tick={darkAxis} tickLine={false} axisLine={false} allowDecimals={false} width={28} />
                      <Tooltip />
                      <Area isAnimationActive={false} type="monotone" dataKey="stations" name="Stations" stroke="var(--primary)" strokeWidth={2} fill="url(#pfStations)" />
                      <Line isAnimationActive={false} type="monotone" dataKey="customers" name="Customers" stroke="var(--sidebar-foreground)" strokeWidth={2} dot={false} />
                    </ComposedChart>
                  </ResponsiveContainer>
                )}
              </div>
            </div>
          </div>

          <div className="mt-3 grid grid-cols-2 gap-3 lg:grid-cols-3">
            <Tile icon={Building2} label="Customers" value={formatCount(k.organizations)} note={`${formatCount(k.active)} paying · ${formatCount(k.trial)} on trial`} />
            <Tile icon={Fuel} label="Active stations" value={formatCount(k.stations)} note={`${formatCount(k.billable_stations)} on a paying plan`} />
            <Tile icon={HandCoins} label="Owed to GoFuel" value={formatCompact(k.outstanding, k.currency)} note="Invoices not fully paid" />
            <Tile icon={ReceiptText} label="Overdue invoices" value={formatCount(k.overdue_invoices)} {...(k.overdue_invoices > 0 ? { tone: "danger" as const } : {})} />
            <Tile icon={LifeBuoy} label="Open requests" value={formatCount(k.open_tickets)} note={`${formatCount(k.suspended)} customers suspended`} />
            <Tile icon={Users} label="People" value={health.data ? formatCount(health.data.people) : "…"} note={health.data ? `${formatCount(health.data.signups_7d)} new in 7 days` : "Loading"} />
          </div>
          <p className="mt-2 text-xs text-muted-foreground">Figures exclude the demonstration organization.</p>
        </>
      )}
    </Loadable>
  );
}

export function TrendCharts() {
  const trends = useQuery(platformQuery<Trends>("trends", "platform_trends"));
  const overview = useQuery(platformQuery<Overview>("overview", "platform_overview"));
  return (
    <Loadable query={trends} height="h-96">
      {(t) => {
        const money = t.months.map((m) => ({ label: monthLabel(m.month, true), invoiced: chartValue(m.invoiced), received: chartValue(m.received), invoicedText: m.invoiced, receivedText: m.received }));
        const anyMoney = money.some((m) => m.invoiced > 0 || m.received > 0);
        const joined = t.months.map((m) => ({ label: monthLabel(m.month, true), joined: m.new_organizations }));
        const days = t.days.map((d) => ({ ...d, label: d.day.slice(8) }));
        return (
          <div className="grid gap-4 xl:grid-cols-2">
            <Panel title="Activity in the last 30 days" description="Records made by customers each day. Counts only." className="xl:col-span-2">
              <div className="h-64">
                <ResponsiveContainer>
                  <ComposedChart data={days} margin={{ left: 0, right: 0, top: 8 }}>
                    <CartesianGrid vertical={false} stroke="var(--border)" />
                    <XAxis dataKey="label" tick={axis} tickLine={false} axisLine={false} />
                    <YAxis yAxisId="left" tick={axis} tickLine={false} axisLine={false} allowDecimals={false} width={32} />
                    <YAxis yAxisId="right" orientation="right" tick={axis} tickLine={false} axisLine={false} allowDecimals={false} width={36} />
                    <Tooltip labelFormatter={(_l, items) => formatDate((items[0]?.payload as { day?: string } | undefined)?.day)} cursor={{ fill: "var(--accent)" }} />
                    <Legend iconType="circle" wrapperStyle={{ fontSize: 12 }} />
                    <Bar isAnimationActive={false} yAxisId="left" stackId="a" dataKey="shifts" name="Shifts" fill="var(--chart-1)" />
                    <Bar isAnimationActive={false} yAxisId="left" stackId="a" dataKey="journals" name="Journals posted" fill="var(--chart-2)" />
                    <Bar isAnimationActive={false} yAxisId="left" stackId="a" dataKey="requests" name="Support requests" fill="var(--chart-4)" radius={[3, 3, 0, 0]} />
                    <Line isAnimationActive={false} yAxisId="right" type="monotone" dataKey="changes" name="All recorded changes (right scale)" stroke="var(--gold-deep)" strokeWidth={2} dot={false} />
                  </ComposedChart>
                </ResponsiveContainer>
              </div>
            </Panel>

            <Panel title="Invoiced and received" description="GoFuel invoices raised and payments received each month. Cancelled invoices are left out.">
              {anyMoney ? (
                <div className="h-60">
                  <ResponsiveContainer>
                    <BarChart data={money} margin={{ left: 0, right: 8, top: 8 }}>
                      <CartesianGrid vertical={false} stroke="var(--border)" />
                      <XAxis dataKey="label" tick={axis} tickLine={false} axisLine={false} />
                      <YAxis tick={axis} tickLine={false} axisLine={false} tickFormatter={moneyTick} width={48} />
                      <Tooltip cursor={{ fill: "var(--accent)" }}
                        formatter={(_v, name, item: { payload?: { invoicedText?: string; receivedText?: string } }) => [formatMoney(name === "Invoiced" ? item.payload?.invoicedText : item.payload?.receivedText, t.currency), name]} />
                      <Legend iconType="circle" wrapperStyle={{ fontSize: 12 }} />
                      <Bar isAnimationActive={false} dataKey="invoiced" name="Invoiced" fill="var(--chart-2)" radius={[4, 4, 0, 0]} />
                      <Bar isAnimationActive={false} dataKey="received" name="Received" fill="var(--chart-1)" radius={[4, 4, 0, 0]} />
                    </BarChart>
                  </ResponsiveContainer>
                </div>
              ) : <p className="flex h-60 items-center justify-center text-center text-sm text-muted-foreground">No invoice has been raised in the last 12 months.<br />The chart appears with the first invoice under Billing.</p>}
            </Panel>

            <Panel title="New customers per month" description="Organizations created in each of the last 12 months.">
              <div className="h-60">
                <ResponsiveContainer>
                  <BarChart data={joined} margin={{ left: 0, right: 8, top: 8 }}>
                    <CartesianGrid vertical={false} stroke="var(--border)" />
                    <XAxis dataKey="label" tick={axis} tickLine={false} axisLine={false} />
                    <YAxis tick={axis} tickLine={false} axisLine={false} allowDecimals={false} width={28} />
                    <Tooltip cursor={{ fill: "var(--accent)" }} />
                    <Bar isAnimationActive={false} dataKey="joined" name="New customers" fill="var(--chart-1)" radius={[4, 4, 0, 0]} />
                  </BarChart>
                </ResponsiveContainer>
              </div>
            </Panel>

            <Panel title="Customers by subscription" description="Where every customer stands today.">
              {t.statuses.length === 0 ? <p className="text-sm text-muted-foreground">No customer organizations yet.</p> : (
                <div className="grid items-center gap-4 sm:grid-cols-2">
                  <div className="relative h-52">
                    <ResponsiveContainer>
                      <PieChart>
                        <Pie isAnimationActive={false} data={t.statuses} dataKey="organizations" nameKey="status" innerRadius={58} outerRadius={86} paddingAngle={2} stroke="none">
                          {t.statuses.map((s) => <Cell key={s.status} fill={STATUS_COLOR[s.status] ?? "var(--chart-4)"} />)}
                        </Pie>
                        <Tooltip formatter={(v, name) => [formatCount(Number(v)), STATUS_NAME[String(name)] ?? label(String(name))]} />
                      </PieChart>
                    </ResponsiveContainer>
                    <div className="pointer-events-none absolute inset-0 flex flex-col items-center justify-center">
                      <span className="text-2xl font-bold tabular-nums">{overview.data ? formatCount(overview.data.organizations) : "…"}</span>
                      <span className="text-xs text-muted-foreground">customers</span>
                    </div>
                  </div>
                  <ul className="space-y-2 text-sm">
                    {t.statuses.map((s) => (
                      <li key={s.status} className="flex items-center gap-2">
                        <span className="size-2.5 shrink-0 rounded-full" style={{ background: STATUS_COLOR[s.status] ?? "var(--chart-4)" }} />
                        <span className="truncate">{STATUS_NAME[s.status] ?? label(s.status)}</span>
                        <span className="ml-auto font-semibold tabular-nums">{formatCount(s.organizations)}</span>
                      </li>
                    ))}
                  </ul>
                </div>
              )}
            </Panel>

            <div className="grid gap-4 sm:grid-cols-2">
              <Panel title="Stations by plan" description="Active stations on each plan.">
                <Bars rows={t.plans.map((p) => ({ name: p.plan, value: p.stations, note: `${formatCount(p.organizations)} customers` }))} empty="No customer has a plan yet." />
              </Panel>
              <Panel title="Stations by region" description="Active stations.">
                <Bars rows={t.regions.slice(0, 6).map((r) => ({ name: r.region, value: r.stations }))} empty="No active stations yet." />
              </Panel>
            </div>
          </div>
        );
      }}
    </Loadable>
  );
}
