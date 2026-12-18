import { Link } from "@tanstack/react-router";

import { formatDate, formatDateTime, formatPct, formatQuantity, isNegative } from "@/lib/format";
import { GAP_READING_KIND, GAP_VALIDITY, type GapTank, type GapTotals } from "@/lib/ops";
import { cn } from "@/lib/utils";
import { DataTable, Stat } from "@/components/app/ops";
import { StatusPill } from "@/components/app/page";

const litres = (v: string | null | undefined) => (v == null ? "Not known" : `${formatQuantity(v)} L`);

/** The four stock-gap figures. Each is a balance or a movement of that balance; none is a sum of shift gaps. */
export function GapStats({ g, timeZone }: { g: GapTotals; timeZone: string }) {
  const unknown = g.tanks_change_unknown;
  return (
    <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
      <Stat label="Outstanding shortage now" value={litres(g.outstanding_shortage_litres)} {...(isNegative(g.outstanding_shortage_litres) ? { tone: "danger" as const } : {})}
        note={`${g.tanks_short} of ${g.tanks} tanks short at their latest usable reading${g.last_reading_at ? `, latest ${formatDateTime(g.last_reading_at, timeZone)}` : ""}`} />
      <Stat label="Outstanding surplus now" value={litres(g.outstanding_surplus_litres)} note={`${g.tanks_over} tanks over. Kept apart from shortages so one cannot hide the other`} />
      <Stat label="Change in the period" value={`${formatQuantity(g.net_change_worse_litres)} L worse`} {...(isNegative(g.net_change_worse_litres) ? { tone: "danger" as const } : {})}
        note={`${formatQuantity(g.net_change_better_litres)} L better. ${unknown > 0 ? `Not known for ${unknown} ${unknown === 1 ? "tank" : "tanks"} with no reading before the period` : "Against the last reading before the period"}`} />
      <Stat label="Readings" value={`${g.readings_usable} usable`}
        note={`${g.readings_not_comparable} not comparable, ${g.readings_approximate} approximate, ${g.readings_with_evidence} with evidence. ${g.tanks_unknown} tanks never compared, ${g.tanks_stale} without a reading at the end, ${g.tank_days_without_reading} tank-days without a reading`} />
    </div>
  );
}

export function GapState({ t }: { t: GapTank }) {
  if (t.outstanding_state === "unknown") return <StatusPill tone="neutral">No usable reading</StatusPill>;
  if (t.outstanding_state === "stale") return <StatusPill tone="warning">Last read {t.days_since_reading} {t.days_since_reading === 1 ? "day" : "days"} before the end</StatusPill>;
  return <StatusPill tone="success">Read on the last day</StatusPill>;
}

/** One row per tank. Figures are per tank before any total is made. */
export function GapTankTable({ tanks, onOpen }: { tanks: GapTank[]; onOpen?: (t: GapTank) => void }) {
  const red = (v: string | null) => cn(isNegative(v) && "font-semibold text-destructive");
  return (
    <DataTable rows={tanks} rowKey={(r) => r.tank_id} empty="No tanks in the stations you can see." minWidth={1180}
      columns={[
        { header: "Tank", cell: (r) => (onOpen ? <button type="button" className="text-left font-semibold text-gold-deep hover:underline" onClick={() => onOpen(r)}>{r.station_code} {r.code} <span className="font-normal text-muted-foreground">{r.product_code}</span></button> : <span className="font-medium">{r.station_code} {r.code} <span className="text-muted-foreground">{r.product_code}</span></span>) },
        { header: "Gap at start L", align: "right", cell: (r) => (r.baseline ? <span className={red(r.baseline.gap)}>{formatQuantity(r.baseline.gap)}</span> : <span className="text-muted-foreground">Not known</span>) },
        { header: "Outstanding gap L", align: "right", cell: (r) => (r.outstanding_gap != null ? <span className={red(r.outstanding_gap)}>{formatQuantity(r.outstanding_gap)}</span> : <span className="text-muted-foreground">Not known</span>) },
        { header: "As at", cell: (r) => (r.ending ? <>{formatDate(r.ending.business_date)}<div className="text-xs text-muted-foreground">{GAP_READING_KIND[r.ending.kind] ?? r.ending.kind}</div></> : "—") },
        { header: "Net change L", align: "right", cell: (r) => (r.net_change != null ? <span className={red(r.net_change)}>{formatQuantity(r.net_change)}</span> : <span className="text-muted-foreground">Not known{r.change_since_first_reading != null ? ` (${formatQuantity(r.change_since_first_reading)} since first reading)` : ""}</span>) },
        { header: "Towards shortage L", align: "right", cell: (r) => <span className={red(r.adverse_movement)}>{formatQuantity(r.adverse_movement)}</span> },
        { header: "Towards surplus L", align: "right", cell: (r) => formatQuantity(r.recovery) },
        { header: "Dispensed L", align: "right", cell: (r) => formatQuantity(r.throughput_litres) },
        { header: "Change % of dispensed", align: "right", cell: (r) => (r.net_change_pct_of_throughput != null ? formatPct(r.net_change_pct_of_throughput) : "—") },
        { header: "Readings", cell: (r) => <><GapState t={r} /><div className="mt-0.5 text-xs text-muted-foreground">{r.observations.usable} usable, {r.observations.not_comparable} not comparable, {r.days_without_reading} days without</div></> },
      ]} />
  );
}

/** Every reading behind a tank's figures, in time order, with the reason a reading was not used. */
export function GapSeries({ t, timeZone }: { t: GapTank; timeZone: string }) {
  return (
    <DataTable rows={t.series} rowKey={(r) => r.reading_id + r.kind} empty="No readings in this period." minWidth={860}
      columns={[
        { header: "When", cell: (r) => <>{formatDateTime(r.at, timeZone)}<div className="text-xs text-muted-foreground">Business date {formatDate(r.business_date)}</div></> },
        { header: "Reading", cell: (r) => (r.shift_id ? <Link to="/operations/shifts/$shiftId" params={{ shiftId: r.shift_id }} className="font-medium text-gold-deep hover:underline">{GAP_READING_KIND[r.kind] ?? r.kind}</Link> : (GAP_READING_KIND[r.kind] ?? r.kind)) },
        { header: "Physical L", align: "right", cell: (r) => formatQuantity(r.physical) },
        { header: "Book L", align: "right", cell: (r) => formatQuantity(r.book) },
        { header: "Gap L", align: "right", cell: (r) => <span className={cn(!r.usable && "text-muted-foreground line-through", r.usable && isNegative(r.gap) && "font-semibold text-destructive")}>{formatQuantity(r.gap)}</span> },
        { header: "Step L", align: "right", cell: (r) => (r.change != null ? <span className={cn(isNegative(r.change) && "text-destructive")}>{formatQuantity(r.change)}</span> : "—") },
        { header: "Use", cell: (r) => <span className="text-xs">{GAP_VALIDITY[r.validity] ?? r.validity}</span> },
        { header: "Verification", cell: (r) => <span className="text-xs">{r.verification === "evidence_attached" ? "Evidence attached to this reading" : "Entered by station staff"}</span> },
      ]} />
  );
}
