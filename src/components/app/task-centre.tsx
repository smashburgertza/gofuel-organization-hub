import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ChevronRight, ClipboardList } from "lucide-react";
import { useWorkspace } from "@/lib/workspace";
import { useLanguage } from "@/lib/language-context";
import { addDays, opsDashboardQuery, rpc } from "@/lib/ops";
import type { Pending } from "@/lib/money";
import { canDecideItem, canPostItem, type ApprovalFilter } from "@/lib/approval-queue";
import type { LivePath } from "@/lib/nav";
import { businessToday } from "@/lib/dates";
import { formatCount } from "@/lib/format";
import { Loadable } from "@/components/app/ops";
import { Panel } from "@/components/app/page";

function TaskRow({
  label,
  count,
  to,
  queue,
}: {
  label: string;
  count?: number;
  to: LivePath;
  queue?: ApprovalFilter;
}) {
  const body = (
    <>
      <span className="flex-1 font-medium">{label}</span>
      {count !== undefined && (
        <span
          className={
            count > 0
              ? "rounded-full bg-accent px-2.5 py-1 font-semibold tabular-nums"
              : "text-muted-foreground tabular-nums"
          }
        >
          {formatCount(count)}
        </span>
      )}
      <ChevronRight aria-hidden="true" className="size-4 shrink-0 text-muted-foreground" />
    </>
  );
  const className =
    "flex min-h-12 items-center gap-3 rounded-lg border px-3 py-2 text-sm hover:border-gold focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";
  if (queue)
    return (
      <Link to="/finance/approvals" search={{ queue }} className={className}>
        {body}
      </Link>
    );
  return (
    <Link to={to} className={className}>
      {body}
    </Link>
  );
}

/** Read-only task index. Counts come from existing permission-checked RPCs. */
export function TaskCentre() {
  const ws = useWorkspace();
  const { t } = useLanguage();
  const ops = ws.canAnywhere("operations.view");
  const finance = ws.canAnywhere("finance.view");
  if (!ops && !finance) return null;
  return (
    <section id="tasks" className="scroll-mt-20 space-y-3" aria-label={t("taskCentre")}>
      <div className="flex items-center gap-2">
        <ClipboardList aria-hidden="true" className="size-5 text-gold-deep" />
        <h2 className="text-lg font-semibold">{t("taskCentre")}</h2>
      </div>
      <div className="grid gap-3 xl:grid-cols-2">
        {ops && <OperationalTasks />}
        {finance && <FinancialTasks />}
      </div>
    </section>
  );
}

function OperationalTasks() {
  const ws = useWorkspace();
  const { t } = useLanguage();
  const today = businessToday(new Date(), ws.org.timezone);
  const from = addDays(today, -6);
  const query = useQuery(opsDashboardQuery(ws.org.id, from, today, ws.entityId, ws.stationId));
  return (
    <Panel title={t("stationTasks")} description={t("sevenDayTasks")}>
      <Loadable query={query}>
        {(d) => (
          <div className="space-y-2">
            <TaskRow
              label={t("openShiftTasks")}
              count={d.shifts.open}
              to="/operations/close-shift"
            />
            <TaskRow
              label={t("correctionTasks")}
              count={d.shifts.correction_requested}
              to="/operations/close-shift"
            />
            <TaskRow label={t("reviewTasks")} count={d.shifts.submitted} to="/operations/shifts" />
            <TaskRow
              label={t("reconcileTasks")}
              count={d.shifts.needs_rereconciliation}
              to="/operations/reconciliation"
            />
            <TaskRow label={t("caseTasks")} count={d.cases.open} to="/assurance/cases" />
          </div>
        )}
      </Loadable>
    </Panel>
  );
}

function FinancialTasks() {
  const ws = useWorkspace();
  const { t } = useLanguage();
  // The existing financial queue is legal-entity-wide, not station-filtered.
  const entity = ws.stationId
    ? undefined
    : (ws.entities.find((e) => e.id === ws.entityId) ??
      (ws.entities.length === 1 ? ws.entities[0] : undefined));
  const query = useQuery({
    queryKey: ["ops", "money", "pending", ws.org.id, entity?.id],
    enabled: !!entity,
    queryFn: () => rpc<Pending>("pending_approvals", { _org: ws.org.id, _entity: entity!.id }),
  });
  return (
    <Panel title={t("financeTasks")} description={entity?.name ?? t("entityQueue")}>
      {!entity ? (
        <TaskRow label={t("openApprovalQueue")} to="/finance/approvals" />
      ) : (
        <Loadable query={query}>
          {(d) => (
            <div className="space-y-2">
              <TaskRow
                label={t("approvalTasks")}
                count={d.rows.filter(canDecideItem).length}
                to="/finance/approvals"
                queue="decision"
              />
              <TaskRow
                label={t("postingTasks")}
                count={d.rows.filter(canPostItem).length}
                to="/finance/approvals"
                queue="posting"
              />
              {ws.canAnywhere("ledger.view") && (
                <TaskRow
                  label={t("operationsPostingTasks")}
                  count={d.operations_waiting}
                  to="/finance/postings"
                />
              )}
            </div>
          )}
        </Loadable>
      )}
    </Panel>
  );
}
