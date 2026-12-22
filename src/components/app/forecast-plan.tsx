import { useState } from "react";
import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { Loadable, Notice, Stat } from "@/components/app/ops";
import { Panel } from "@/components/app/page";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { isMonth, monthLabel } from "@/lib/dates";
import { formatCount, formatMoney, formatQuantity } from "@/lib/format";
import { forecastBaseline } from "@/lib/forecast-plan";
import { DECIMAL, opsDashboardQuery, SIGNED_DECIMAL } from "@/lib/ops";
import type { Overview } from "@/lib/overview";
import { useWorkspace } from "@/lib/workspace";

export function ForecastPlan({ overview, currentMonth }: { overview: Overview; currentMonth: string }) {
  const ws = useWorkspace();
  const [planMonth, setPlanMonth] = useState(currentMonth);
  const [revenue, setRevenue] = useState("");
  const [volume, setVolume] = useState("");
  const base = forecastBaseline(overview);
  const { currency, from, to } = overview.scope;
  const validMonth = isMonth(planMonth) && planMonth >= currentMonth;
  const cleanRevenue = revenue.trim();
  const cleanVolume = volume.trim();
  const badRevenue = !!cleanRevenue && !SIGNED_DECIMAL.test(cleanRevenue);
  const badVolume = !!cleanVolume && !DECIMAL.test(cleanVolume);
  const plannedRevenue = validMonth && !badRevenue ? cleanRevenue || base?.revenue : undefined;
  const plannedVolume = validMonth && !badVolume ? cleanVolume || base?.volume : undefined;

  return (
    <div className="space-y-4">
      <Panel title="Monthly planning scenario" description="Use the reference month’s posted totals as a flat baseline, or enter your own assumptions. The baseline carries the whole month forward without adjusting for its length.">
        {!base && <Notice>The reference month has no posted journals. Choose an earlier month with records or enter your own assumptions.</Notice>}
        <div className="mt-3 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <div className="space-y-1">
            <Label htmlFor="forecast-plan-month">Planning month</Label>
            <Input id="forecast-plan-month" type="month" min={currentMonth} value={planMonth} onChange={(event) => setPlanMonth(event.target.value)}
              aria-invalid={!validMonth} aria-describedby={!validMonth ? "forecast-month-error" : undefined} className="h-11" />
            {!validMonth && <p id="forecast-month-error" className="text-xs text-destructive">Choose the current month or a later month.</p>}
          </div>
          <div className="space-y-1">
            <Label htmlFor="forecast-plan-revenue">Revenue assumption ({currency})</Label>
            <Input id="forecast-plan-revenue" inputMode="decimal" value={revenue} onChange={(event) => setRevenue(event.target.value)}
              placeholder={base?.revenue ?? "Enter an amount"} aria-invalid={badRevenue} aria-describedby={badRevenue ? "forecast-revenue-error" : undefined} className="h-11" />
            {badRevenue && <p id="forecast-revenue-error" className="text-xs text-destructive">Enter a number without commas, such as 1250.50.</p>}
          </div>
          <div className="space-y-1">
            <Label htmlFor="forecast-plan-volume">Fuel volume assumption (L)</Label>
            <Input id="forecast-plan-volume" inputMode="decimal" value={volume} onChange={(event) => setVolume(event.target.value)}
              placeholder={base?.volume ?? "Enter litres"} aria-invalid={badVolume} aria-describedby={badVolume ? "forecast-volume-error" : undefined} className="h-11" />
            {badVolume && <p id="forecast-volume-error" className="text-xs text-destructive">Enter zero or a positive quantity without commas.</p>}
          </div>
        </div>
        <div className="mt-4 grid gap-3 sm:grid-cols-2" aria-label="Scenario figures">
          <Stat label={validMonth ? `Planned revenue · ${monthLabel(planMonth)}` : "Planned revenue"}
            value={formatMoney(plannedRevenue, currency)} note={plannedRevenue === undefined ? "No projection entered" : cleanRevenue ? "Your assumption" : "Reference month’s posted revenue"} />
          <Stat label={validMonth ? `Planned fuel volume · ${monthLabel(planMonth)}` : "Planned fuel volume"}
            value={plannedVolume === undefined ? "—" : `${formatQuantity(plannedVolume)} L`} note={plannedVolume === undefined ? "No projection entered" : cleanVolume ? "Your assumption" : "Reference month’s posted litres"} />
        </div>
        <p className="mt-3 text-xs text-muted-foreground">This worksheet is temporary. Changing the reference month or scope clears your assumptions.</p>
      </Panel>
      <Panel title="Ledger history" description="Posted revenue and operating profit for the six months ending in the reference month.">
        <div className="overflow-x-auto">
          <table className="w-full text-left text-sm">
            <thead><tr className="border-b text-muted-foreground">
              <th scope="col" className="p-2">Period</th>
              <th scope="col" className="p-2">Revenue</th>
              <th scope="col" className="p-2">Operating profit</th>
            </tr></thead>
            <tbody>{overview.monthly.map((row) => (
              <tr key={row.month} className="border-b last:border-0">
                <th scope="row" className="p-2 font-medium">{monthLabel(row.month)}{row.partial && " (partial)"}</th>
                <td className="p-2 tabular-nums [overflow-wrap:anywhere]">{formatMoney(row.revenue, currency)}</td>
                <td className="p-2 tabular-nums [overflow-wrap:anywhere]">{formatMoney(row.operating_profit, currency)}</td>
              </tr>
            ))}</tbody>
          </table>
        </div>
        {ws.canAnywhere("ledger.view") && <Link to="/finance/general-ledger" search={{ section: "revenue", from, to }}
          className="mt-3 inline-flex min-h-10 items-center text-sm font-semibold text-gold-deep hover:underline">Open reference month’s revenue entries</Link>}
      </Panel>
      {ws.canAnywhere("sales.view") && <MeterSales from={from} to={to} />}
    </div>
  );
}

function MeterSales({ from, to }: { from: string; to: string }) {
  const ws = useWorkspace();
  const query = useQuery(opsDashboardQuery(ws.org.id, from, to, ws.entityId, ws.stationId));
  return (
    <Panel title="Meter-reported fuel sales" description="Operational figures for the reference month. The scenario baseline comes from posted journals.">
      <Loadable query={query}>
        {(data) => data.can.sales && data.totals.reports_in_figures > 0 ? (
          <>
            <div className="grid gap-3 sm:grid-cols-2">
              <Stat label="Saleable volume" value={`${formatQuantity(data.totals.saleable_litres)} L`} />
              <Stat label="Handed-in reports" value={formatCount(data.totals.reports_in_figures)} />
            </div>
            <Link to="/sales" search={{ from, to }} className="mt-3 inline-flex min-h-10 items-center text-sm font-semibold text-gold-deep hover:underline">Open sales records</Link>
          </>
        ) : <p className="text-sm text-muted-foreground">No meter sales figures available in this scope and period.</p>}
      </Loadable>
    </Panel>
  );
}
