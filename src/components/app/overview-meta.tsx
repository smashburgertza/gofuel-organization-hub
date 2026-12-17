import type { Overview } from "@/lib/overview";
import { formatDate, formatDateTime } from "@/lib/format";
import { StatusPill } from "@/components/app/page";

export function OverviewMeta({ overview, stationName }: { overview: Overview; stationName: string }) {
  const finalized = overview.meta.status === "finalized";
  return (
    <div className="mb-4 flex flex-wrap items-center gap-x-4 gap-y-1.5 rounded-lg border bg-card px-3 py-2 text-xs text-muted-foreground">
      <StatusPill tone={finalized ? "success" : "warning"}>{finalized ? "Finalized period" : "Provisional — period still open"}</StatusPill>
      <span>Period: <b className="font-semibold text-foreground">{formatDate(overview.scope.from)} – {formatDate(overview.scope.to)}</b></span>
      <span>Scope: <b className="font-semibold text-foreground">{stationName}</b></span>
      <span>Source: <b className="font-semibold text-foreground tabular-nums">{overview.meta.journal_count.toLocaleString("en-US")}</b> posted journals</span>
      <span>Last posting: <b className="font-semibold text-foreground">{formatDateTime(overview.meta.last_posted_at)}</b></span>
      <span>Not audited financial statements</span>
    </div>
  );
}
