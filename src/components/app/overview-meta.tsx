import { BASIS_LABEL, type Overview } from "@/lib/overview";
import { formatCount, formatDate, formatDateTime } from "@/lib/format";
import { StatusPill } from "@/components/app/page";

export function OverviewMeta({ overview, scopeName }: { overview: Overview; scopeName: string }) {
  const finalized = overview.meta.status === "finalized";
  return (
    <div className="mb-4 flex flex-wrap items-center gap-x-4 gap-y-1.5 rounded-lg border bg-card px-3 py-2 text-xs text-muted-foreground">
      <StatusPill tone={finalized ? "success" : "warning"}>{finalized ? "Finalized period" : "Provisional — period still open"}</StatusPill>
      {!overview.pl.income_tax_recorded && overview.scope.includes_unallocated && <StatusPill tone="neutral">Pre-tax — no income tax recorded</StatusPill>}
      <span>Period: <b className="font-semibold text-foreground">{formatDate(overview.scope.from)} – {formatDate(overview.scope.to)}</b></span>
      <span>
        Compared with: <b className="font-semibold text-foreground">{formatDate(overview.comparison.from)} – {formatDate(overview.comparison.to)}</b>{" "}
        ({BASIS_LABEL[overview.comparison.basis]})
      </span>
      <span>Scope: <b className="font-semibold text-foreground">{scopeName}</b></span>
      <span>Currency: <b className="font-semibold text-foreground">{overview.scope.currency}</b></span>
      <span>Source: <b className="font-semibold text-foreground tabular-nums">{formatCount(overview.meta.journal_count)}</b> posted journals in this scope</span>
      <span>Last posting: <b className="font-semibold text-foreground">{formatDateTime(overview.meta.last_posted_at)}</b></span>
      <span>Not audited financial statements</span>
    </div>
  );
}

export function scopeName(ws: { stationId: string | null; entityId: string | null; stations: { id: string; name: string; legal_entity_id: string }[]; entities: { id: string; name: string }[] }): string {
  if (ws.stationId) return ws.stations.find((s) => s.id === ws.stationId)?.name ?? "Station";
  if (ws.entityId) return ws.entities.find((e) => e.id === ws.entityId)?.name ?? "Legal entity";
  return `All stations you can access (${ws.stations.length})`;
}
