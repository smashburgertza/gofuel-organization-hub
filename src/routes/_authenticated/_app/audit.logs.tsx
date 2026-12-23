import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ChevronLeft, ChevronRight } from "lucide-react";

import { supabase } from "@/integrations/supabase/client";
import { useWorkspace } from "@/lib/workspace";
import { formatDateTime } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, ErrorState, errorMessage, PageHeader, Panel } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { AuditorDashboard } from "@/components/app/auditor-dashboard";

const PAGE_SIZE = 50;

export const Route = createFileRoute("/_authenticated/_app/audit/logs")({
  validateSearch: (s: Record<string, unknown>): { page?: number; view?: "auditor" } => {
    if (s["view"] === "auditor") return { view: "auditor" };
    const page = Number(s["page"]);
    return Number.isInteger(page) && page > 1 ? { page } : {};
  },
  head: () => pageHead("Audit Logs", "Append-only record of sensitive changes: who changed what, and when."),
  component: AuditLogsPage,
});

function changedFields(oldValue: unknown, newValue: unknown): string {
  const o = (oldValue ?? {}) as Record<string, unknown>;
  const n = (newValue ?? {}) as Record<string, unknown>;
  if (!oldValue || !newValue) return "";
  return Object.keys(n).filter((k) => k !== "updated_at" && JSON.stringify(o[k]) !== JSON.stringify(n[k])).join(", ");
}

function AuditLogsPage() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const page = search.page ?? 1;
  const allowed = ws.can("audit.view");
  const auditor = search.view === "auditor";

  const query = useQuery({
    queryKey: ["audit-logs", ws.org.id, page],
    enabled: allowed && !auditor,
    queryFn: async () => {
      const { data, error, count } = await supabase.from("audit_logs").select("*", { count: "exact" }).eq("organization_id", ws.org.id)
        .order("created_at", { ascending: false }).order("id").range((page - 1) * PAGE_SIZE, page * PAGE_SIZE - 1);
      if (error) throw error;
      const actorIds = [...new Set((data ?? []).flatMap((r) => (r.actor_id ? [r.actor_id] : [])))];
      const actors = actorIds.length ? await supabase.from("profiles").select("id, full_name, email").in("id", actorIds) : { data: [], error: null };
      const names = new Map((actors.data ?? []).map((a) => [a.id, a.full_name || a.email]));
      return { rows: data ?? [], count: count ?? 0, names };
    },
  });

  const header = <PageHeader section={auditor ? "GoFuel Intelligence" : "Audit and Assurance"}
    title={auditor ? "Auditor Dashboard" : "Audit Logs"}
    description={auditor ? "Review recorded audit activity, priority discrepancies and ledger posting status." : "Every sensitive change is recorded here. Entries cannot be edited or deleted by anyone."}
    actions={allowed && <Button asChild variant="outline"><Link to="/audit/logs" search={auditor ? {} : { view: "auditor" }}>
      {auditor ? "Audit logs" : "Auditor dashboard"}
    </Link></Button>} />;
  if (!allowed) return <div>{header}<EmptyState title="The audit trail is not part of your role" description="Ask an organization owner for a role that includes audit viewing." /></div>;
  if (auditor) return <div>{header}<AuditorDashboard /></div>;
  if (query.isError) return <div>{header}<ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} /></div>;
  if (!query.data) return <div>{header}<div className="space-y-2">{Array.from({ length: 8 }, (_, i) => <Skeleton key={i} className="h-9" />)}</div></div>;
  const pageCount = Math.max(1, Math.ceil(query.data.count / PAGE_SIZE));

  return (
    <div>
      {header}
      {query.data.rows.length === 0 ? <EmptyState title="No audit entries yet" description="Changes to stations, people, roles and settings will appear here." /> : (
        <Panel>
          <div className="-m-4 overflow-x-auto">
            <table className="w-full min-w-[760px] text-sm">
              <thead>
                <tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
                  <th className="px-4 py-2">When</th><th className="px-4 py-2">Who</th><th className="px-4 py-2">Action</th><th className="px-4 py-2">Record</th><th className="px-4 py-2">Changed</th><th className="px-4 py-2">Source</th>
                </tr>
              </thead>
              <tbody>
                {query.data.rows.map((r) => (
                  <tr key={r.id} className="border-b last:border-0">
                    <td className="whitespace-nowrap px-4 py-2 tabular-nums">{formatDateTime(r.created_at)}</td>
                    <td className="px-4 py-2">{r.actor_id ? (query.data.names.get(r.actor_id) ?? "A member") : "System"}</td>
                    <td className="px-4 py-2 capitalize">{r.action}</td>
                    <td className="px-4 py-2">{r.table_name.replace(/_/g, " ")}</td>
                    <td className="max-w-[280px] truncate px-4 py-2 text-muted-foreground">{changedFields(r.old_value, r.new_value).replace(/_/g, " ") || "—"}</td>
                    <td className="px-4 py-2 text-muted-foreground">{r.source.replace(/_/g, " ")}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <div className="mt-8 flex items-center justify-between text-sm">
            <span className="text-muted-foreground tabular-nums">Page {page} of {pageCount}</span>
            <div className="flex gap-2">
              <Button variant="outline" size="sm" disabled={page <= 1} onClick={() => void navigate({ search: page - 1 > 1 ? { page: page - 1 } : {} })}><ChevronLeft /> Previous</Button>
              <Button variant="outline" size="sm" disabled={page >= pageCount} onClick={() => void navigate({ search: { page: page + 1 } })}>Next <ChevronRight /></Button>
            </div>
          </div>
        </Panel>
      )}
    </div>
  );
}
