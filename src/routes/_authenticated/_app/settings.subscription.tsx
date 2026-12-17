import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Check } from "lucide-react";

import { supabase } from "@/integrations/supabase/client";
import { useWorkspace } from "@/lib/workspace";
import { formatDate, formatMoney } from "@/lib/format";
import { cn } from "@/lib/utils";
import { pageHead } from "@/lib/head";
import { ErrorState, errorMessage, PageHeader, StatusPill } from "@/components/app/page";
import { Skeleton } from "@/components/ui/skeleton";

export const Route = createFileRoute("/_authenticated/_app/settings/subscription")({
  head: () => pageHead("Subscription and Billing", "Your GoFuel AI plan and the plans available."),
  component: SubscriptionPage,
});

function SubscriptionPage() {
  const ws = useWorkspace();
  const query = useQuery({
    queryKey: ["subscription", ws.org.id],
    queryFn: async () => {
      const [plans, sub] = await Promise.all([
        supabase.from("subscription_plans").select("*").eq("is_active", true).order("sort_order"),
        supabase.from("subscriptions").select("plan_id, status, trial_ends_at, current_period_end").eq("organization_id", ws.org.id).maybeSingle(),
      ]);
      if (plans.error) throw plans.error;
      if (sub.error) throw sub.error;
      return { plans: plans.data ?? [], sub: sub.data };
    },
  });

  const header = <PageHeader section="Settings" title="Subscription and Billing" description="Plans are priced per station per month." />;
  if (query.isError) return <div>{header}<ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} /></div>;
  if (!query.data) return <div>{header}<div className="grid gap-4 md:grid-cols-4">{[0, 1, 2, 3].map((i) => <Skeleton key={i} className="h-72 rounded-xl" />)}</div></div>;
  const { plans, sub } = query.data;

  return (
    <div>
      {header}
      {sub && (
        <div className="mb-4 flex flex-wrap items-center gap-3 rounded-xl border bg-card px-4 py-3 text-sm">
          <span>Current plan: <b>{plans.find((p) => p.id === sub.plan_id)?.name ?? "—"}</b></span>
          <StatusPill tone={sub.status === "active" ? "success" : sub.status === "trial" ? "gold" : "warning"}>{sub.status === "trial" ? "Free trial" : sub.status}</StatusPill>
          {sub.status === "trial" && sub.trial_ends_at && <span className="text-muted-foreground">Trial ends {formatDate(sub.trial_ends_at)}</span>}
          <span className="text-muted-foreground">{ws.stations.length} {ws.stations.length === 1 ? "station" : "stations"}</span>
        </div>
      )}
      <div className="grid gap-4 md:grid-cols-2 xl:grid-cols-4">
        {plans.map((p) => {
          const current = sub?.plan_id === p.id;
          return (
            <section key={p.id} className={cn("rounded-xl border bg-card p-5 shadow-card", current && "border-gold ring-1 ring-gold")}>
              <div className="flex items-center justify-between">
                <h2 className="text-base font-bold">{p.name}</h2>
                {current && <StatusPill tone="gold">Current</StatusPill>}
              </div>
              <p className="mt-3 text-xl font-bold tabular-nums">
                {p.price_per_station_monthly === null ? "Custom pricing" : `${p.price_is_minimum ? "From " : ""}${formatMoney(String(p.price_per_station_monthly), p.currency_code)}`}
              </p>
              {p.price_per_station_monthly !== null && <p className="text-xs text-muted-foreground">per station per month</p>}
              <p className="mt-3 text-sm text-muted-foreground">{p.description}</p>
              <ul className="mt-3 space-y-1.5 text-sm">
                {p.features.map((f) => <li key={f} className="flex gap-2"><Check className="mt-0.5 size-4 shrink-0 text-gold-deep" />{f}</li>)}
              </ul>
            </section>
          );
        })}
      </div>
      <p className="mt-4 text-xs text-muted-foreground">Changing plan, invoices and online payment arrive in Phase 9 — Commercial Launch Readiness. Features listed for a plan are delivered phase by phase.</p>
    </div>
  );
}
