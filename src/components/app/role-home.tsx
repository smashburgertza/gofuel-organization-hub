import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ArrowRight, ClipboardList } from "lucide-react";
import { useWorkspace } from "@/lib/workspace";
import { homeActions, type HomeProfile } from "@/lib/home";
import { opsDashboardQuery } from "@/lib/ops";
import { businessToday } from "@/lib/dates";
import { formatCount, formatMoney, formatQuantity } from "@/lib/format";
import { ErrorState, errorMessage, Panel } from "@/components/app/page";
import { Skeleton } from "@/components/ui/skeleton";
import { TaskCentre } from "@/components/app/task-centre";

const copy: Record<HomeProfile, { title: string; detail: string }> = {
  owner: { title: "Your business at a glance", detail: "Review performance and jump to the work that needs your attention." },
  manager: { title: "Station workspace", detail: "Manage shifts, fuel stock and daily station work." },
  attendant: { title: "Your shift workspace", detail: "Choose the next task. Your available stations and actions depend on your access." },
  accountant: { title: "Accounting workspace", detail: "Review operational postings, expenses, cash and financial reports." },
  member: { title: "Your workspace", detail: "Choose an available task to get started." },
};

export function RoleHome({ profile }: { profile: HomeProfile }) {
  const ws = useWorkspace();
  const actions = homeActions(profile, ws.canAnywhere);
  const scope = ws.stations.find((s) => s.id === ws.stationId)?.name ?? ws.entities.find((e) => e.id === ws.entityId)?.name ?? "All accessible stations";
  return (
    <section className="mb-5 space-y-4">
      <div className="rounded-xl border bg-card p-4 shadow-card sm:p-5">
        <p className="text-xs font-semibold uppercase tracking-wide text-gold-deep">{scope}</p>
        <h2 className="mt-1 text-xl font-bold tracking-tight">{copy[profile].title}</h2>
        <p className="mt-1 text-sm text-muted-foreground">{copy[profile].detail}</p>
      </div>
      {(profile === "manager" || profile === "owner") && ws.canAnywhere("operations.view") && <ManagerSnapshot />}
      <TaskCentre />
      <Panel title="Quick actions" description="Only actions available to your role are listed here.">
        {actions.length === 0 ? <p className="text-sm text-muted-foreground">No shortcuts are available for your current role. Use the navigation to find other permitted screens.</p> : (
          <div className="grid grid-cols-1 gap-2 min-[360px]:grid-cols-2 lg:grid-cols-3">
            {actions.map((a) => (
              <Link key={a.to} to={a.to} className="flex min-h-20 items-start gap-3 rounded-lg border p-3 hover:border-gold focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring">
                <ClipboardList aria-hidden="true" className="mt-0.5 size-5 shrink-0 text-gold-deep" />
                <div className="min-w-0 flex-1"><span className="block text-sm font-semibold">{a.title}</span><span className="mt-1 block text-xs text-muted-foreground">{a.description}</span></div>
                <ArrowRight aria-hidden="true" className="mt-0.5 size-4 shrink-0 text-muted-foreground" />
              </Link>
            ))}
          </div>
        )}
      </Panel>
    </section>
  );
}

function ManagerSnapshot() {
  const ws = useWorkspace();
  const today = businessToday(new Date(), ws.org.timezone);
  const query = useQuery(opsDashboardQuery(ws.org.id, today, today, ws.entityId, ws.stationId));
  if (query.isError) return <ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} />;
  if (!query.data) return <Skeleton className="h-32 rounded-xl" />;
  const d = query.data;
  const metrics = [
    { label: "Open shifts", value: formatCount(d.shifts.open) },
    { label: "Reports awaiting review", value: formatCount(d.shifts.submitted) },
    ...(d.can.operations ? [{ label: "Saleable litres", value: formatQuantity(d.totals.saleable_litres) + " L" }] : []),
    ...(d.can.cash ? [{ label: "Cash variance", value: formatMoney(d.totals.cash_variance, ws.org.currency) }] : []),
  ];
  return (
    <Panel title="Today's station work" description={d.basis}>
      <div className="grid grid-cols-2 gap-2 lg:grid-cols-4">
        {metrics.map((m) => <div key={m.label} className="rounded-lg border p-3"><p className="text-xs text-muted-foreground">{m.label}</p><p className="mt-1 break-words text-lg font-semibold tabular-nums">{m.value}</p></div>)}
      </div>
    </Panel>
  );
}
