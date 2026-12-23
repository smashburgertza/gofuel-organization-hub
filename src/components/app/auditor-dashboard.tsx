import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ArrowRight } from "lucide-react";

import { supabase } from "@/integrations/supabase/client";
import { Loadable, stationScope } from "@/components/app/ops";
import { Panel, StatusPill } from "@/components/app/page";
import { scopeArgs, type Queue } from "@/lib/finance";
import { formatCount, formatDateTime } from "@/lib/format";
import { CASE_STATUS, rpc } from "@/lib/ops";
import { useWorkspace } from "@/lib/workspace";

const activityLink = "inline-flex min-h-10 items-center gap-1 text-sm font-semibold text-gold-deep underline-offset-4 hover:underline";

export function AuditorDashboard() {
  const ws = useWorkspace();
  const canViewCases = ["assurance.view", "operations.view", "inventory.view", "cash.view", "sales.view"].some(ws.canAnywhere);
  return (
    <div className="grid gap-4 xl:grid-cols-2">
      <AuditActivity />
      {canViewCases && <PriorityCases />}
      {ws.canAnywhere("ledger.view") && <PostingControls />}
    </div>
  );
}

function AuditActivity() {
  const { org } = useWorkspace();
  const query = useQuery({
    queryKey: ["audit-dashboard", "activity", org.id],
    queryFn: async () => {
      const { data, error } = await supabase.from("audit_logs")
        .select("id, action, table_name, source, created_at")
        .eq("organization_id", org.id).order("created_at", { ascending: false }).order("id").limit(6);
      if (error) throw error;
      return data ?? [];
    },
  });
  return (
    <Panel title="Recent audit activity" description="Latest entries for the organization across its companies and stations.">
      <Loadable query={query}>
        {(rows) => rows.length === 0 ? <p className="text-sm text-muted-foreground">No audit activity recorded.</p> : (
          <ul className="divide-y">
            {rows.map((row) => (
              <li key={row.id} className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 py-2 text-sm">
                <div className="min-w-0 [overflow-wrap:anywhere]">
                  <p className="font-medium capitalize">{row.action.replace(/_/g, " ")} · {row.table_name.replace(/_/g, " ")}</p>
                  <p className="text-xs text-muted-foreground">{row.source.replace(/_/g, " ")}</p>
                </div>
                <time dateTime={row.created_at} className="text-xs text-muted-foreground">{formatDateTime(row.created_at, org.timezone)}</time>
              </li>
            ))}
          </ul>
        )}
      </Loadable>
      <Link to="/audit/logs" className={activityLink}>Open audit logs <ArrowRight aria-hidden className="size-4" /></Link>
    </Panel>
  );
}

function PriorityCases() {
  const ws = useWorkspace();
  const ids = stationScope(ws);
  const query = useQuery({
    queryKey: ["audit-dashboard", "priority-cases", ws.org.id, ids],
    enabled: ids.length > 0,
    queryFn: async () => {
      const { data, error, count } = await supabase.from("discrepancy_cases")
        .select("id, title, severity, status, station_id", { count: "exact" })
        .eq("organization_id", ws.org.id).in("station_id", ids)
        .in("status", ["open", "assigned", "awaiting_closure"]).in("severity", ["critical", "high"])
        .order("severity").order("opened_at", { ascending: false }).order("id").limit(6);
      if (error) throw error;
      return { rows: data ?? [], count };
    },
  });
  return (
    <Panel title="Priority discrepancy cases" description="Unclosed critical and high-severity cases in the selected company and station scope.">
      {ids.length === 0 ? <p className="text-sm text-muted-foreground">No stations in the selected scope.</p> : (
        <Loadable query={query}>
          {({ rows, count }) => rows.length === 0 ? <p className="text-sm text-muted-foreground">No priority cases in this scope.</p> : (
            <>
              {count !== null && <p className="text-xs text-muted-foreground">Showing {formatCount(rows.length)} of {formatCount(count)} cases</p>}
              <ul className="divide-y">
                {rows.map((row) => (
                  <li key={row.id} className="flex flex-wrap items-start justify-between gap-2 py-2 text-sm">
                    <div className="min-w-0 [overflow-wrap:anywhere]">
                      <Link to="/assurance/cases/$caseId" params={{ caseId: row.id }} className="font-semibold text-gold-deep hover:underline">{row.title}</Link>
                      <p className="text-xs text-muted-foreground">{ws.stations.find((station) => station.id === row.station_id)?.name ?? "Station"} · {CASE_STATUS[row.status]?.label ?? row.status}</p>
                    </div>
                    <StatusPill tone={row.severity === "critical" ? "danger" : "warning"}>{row.severity === "critical" ? "Critical" : "High"}</StatusPill>
                  </li>
                ))}
              </ul>
            </>
          )}
        </Loadable>
      )}
      <Link to="/assurance/cases" className={activityLink}>Open discrepancy cases <ArrowRight aria-hidden className="size-4" /></Link>
    </Panel>
  );
}

function PostingControls() {
  const { org, entityId, stationId } = useWorkspace();
  const query = useQuery({
    queryKey: ["ops", "fin", "auditor-posting-counts", org.id, entityId, stationId],
    queryFn: () => rpc<Queue>("posting_queue", { _org: org.id, ...scopeArgs(entityId, stationId), _limit: 1 }),
  });
  return (
    <Panel title="Ledger posting controls" description="Operational posting records in the selected scope, across all dates.">
      <Loadable query={query}>
        {({ counts }) => (
          <ul className="space-y-2">
            {([["awaiting_accounting", "Awaiting posting"], ["posted", "Posted"], ["reversed", "Reversed"], ["superseded", "Replaced"]] as const).map(([status, label]) => (
              <li key={status}>
                <Link to="/finance/postings" search={{ status }} className="flex min-h-11 items-center justify-between gap-2 rounded-lg border px-3 py-2 text-sm hover:border-gold">
                  <span>{label}</span>
                  <span className="font-semibold tabular-nums">{counts[status] === undefined ? "—" : formatCount(counts[status])}</span>
                </Link>
              </li>
            ))}
          </ul>
        )}
      </Loadable>
    </Panel>
  );
}
