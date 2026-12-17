import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { toast } from "sonner";

import { supabase } from "@/integrations/supabase/client";
import type { Database } from "@/integrations/supabase/types";
import { platformAdminQuery } from "@/lib/workspace";
import { formatDate, formatDateTime, formatMoney } from "@/lib/format";
import { cn } from "@/lib/utils";
import { pageHead } from "@/lib/head";
import { Brand } from "@/components/app/brand";
import { useSignOut } from "@/components/app/app-shell";
import { ErrorState, errorMessage, Panel, StatusPill } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";

const TABS = ["organizations", "plans", "features", "audit"] as const;
type Tab = (typeof TABS)[number];
const TAB_LABEL: Record<Tab, string> = { organizations: "Organizations", plans: "Plans and prices", features: "Feature switches", audit: "Platform audit log" };
type Plan = Database["public"]["Tables"]["subscription_plans"]["Row"];

export const Route = createFileRoute("/_authenticated/platform")({
  validateSearch: (s: Record<string, unknown>): { tab?: Tab } => {
    const tab = s["tab"];
    return typeof tab === "string" && (TABS as readonly string[]).includes(tab) ? { tab: tab as Tab } : {};
  },
  head: () => pageHead("Platform administration", "GoFuel AI platform administration: organizations, plans and feature switches."),
  component: PlatformPage,
});

function PlatformPage() {
  const { user } = Route.useRouteContext();
  const search = Route.useSearch();
  const signOut = useSignOut();
  const admin = useQuery(platformAdminQuery(user.id));
  const tab = search.tab ?? "organizations";

  return (
    <div className="min-h-screen bg-background">
      <header className="flex items-center justify-between bg-ink px-5 py-3">
        <div className="flex items-center gap-3"><Brand /><span className="rounded bg-primary px-2 py-0.5 text-xs font-bold text-primary-foreground">Super Admin</span></div>
        <div className="flex gap-2">
          <Button asChild variant="ghost" className="text-white hover:bg-white/10 hover:text-white"><Link to="/dashboard">Back to app</Link></Button>
          <Button variant="ghost" className="text-white hover:bg-white/10 hover:text-white" onClick={() => void signOut()}>Sign out</Button>
        </div>
      </header>
      <main className="mx-auto max-w-6xl px-5 py-6">
        {admin.isPending ? <Skeleton className="h-64 rounded-xl" /> : admin.data !== true ? (
          <div className="mx-auto mt-10 max-w-md rounded-xl border bg-card p-8 text-center">
            <h1 className="text-lg font-semibold">Platform administrators only</h1>
            <p className="mt-2 text-sm text-muted-foreground">Your account does not have platform administration access.</p>
            <Button asChild className="mt-5"><Link to="/dashboard">Back to app</Link></Button>
          </div>
        ) : (
          <>
            <h1 className="border-l-4 border-primary pl-3 text-2xl font-bold tracking-tight">Platform administration</h1>
            <p className="mt-1 pl-4 text-sm text-muted-foreground">Customer organizations, plans and platform settings. Customer business records are not visible here.</p>
            <nav className="mt-5 flex flex-wrap gap-1 border-b" aria-label="Platform sections">
              {TABS.map((t) => (
                <Link key={t} to="/platform" search={{ tab: t }} className={cn("-mb-px border-b-2 px-3 py-2 text-sm font-medium", t === tab ? "border-primary text-foreground" : "border-transparent text-muted-foreground hover:text-foreground")}>
                  {TAB_LABEL[t]}
                </Link>
              ))}
            </nav>
            <div className="mt-5">
              {tab === "organizations" && <Organizations />}
              {tab === "plans" && <Plans />}
              {tab === "features" && <Features />}
              {tab === "audit" && <PlatformAudit />}
            </div>
          </>
        )}
      </main>
    </div>
  );
}

function Organizations() {
  const query = useQuery({
    queryKey: ["platform", "organizations"],
    queryFn: async () => {
      const { data, error } = await supabase.rpc("platform_organizations");
      if (error) throw error;
      return data ?? [];
    },
  });
  if (query.isError) return <ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} />;
  if (!query.data) return <Skeleton className="h-48 rounded-xl" />;
  const real = query.data.filter((o) => !o.is_demo);
  const stats: [string, number][] = [
    ["Customer organizations", real.length],
    ["Active subscriptions", real.filter((o) => o.subscription_status === "active").length],
    ["On trial", real.filter((o) => o.subscription_status === "trial").length],
    ["Stations", real.reduce((a, o) => a + Number(o.station_count), 0)],
  ];
  return (
    <>
      <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
        {stats.map(([label, value]) => (
          <div key={label} className="rounded-xl border bg-card p-4 shadow-card">
            <div className="text-xs font-medium text-muted-foreground">{label}</div>
            <div className="mt-1 text-2xl font-bold tabular-nums">{value}</div>
          </div>
        ))}
      </div>
      <p className="mt-2 text-xs text-muted-foreground">Counts exclude the demonstration organization. Recurring revenue, churn and billing appear with subscription billing in Phase 9.</p>
      <Panel className="mt-4" title="Organizations">
        <div className="-mx-4 overflow-x-auto">
          <table className="w-full min-w-[720px] text-sm">
            <thead>
              <tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
                <th className="px-4 py-2">Organization</th><th className="px-4 py-2">Plan</th><th className="px-4 py-2">Subscription</th>
                <th className="px-4 py-2 text-right">Stations</th><th className="px-4 py-2 text-right">People</th><th className="px-4 py-2">Created</th>
              </tr>
            </thead>
            <tbody>
              {query.data.map((o) => (
                <tr key={o.id} className="border-b last:border-0">
                  <td className="px-4 py-2.5 font-semibold">{o.name}{o.is_demo && <span className="ml-2 rounded bg-accent px-1.5 text-[10px] font-semibold text-gold-deep">DEMO</span>}</td>
                  <td className="px-4 py-2.5">{o.plan_name ?? "—"}</td>
                  <td className="px-4 py-2.5">{o.subscription_status ? <StatusPill tone={o.subscription_status === "active" ? "success" : o.subscription_status === "trial" ? "gold" : "warning"}>{o.subscription_status}</StatusPill> : "—"}
                    {o.subscription_status === "trial" && o.trial_ends_at && <span className="ml-2 text-xs text-muted-foreground">until {formatDate(o.trial_ends_at)}</span>}</td>
                  <td className="px-4 py-2.5 text-right tabular-nums">{Number(o.station_count)}</td>
                  <td className="px-4 py-2.5 text-right tabular-nums">{Number(o.member_count)}</td>
                  <td className="whitespace-nowrap px-4 py-2.5 tabular-nums">{formatDate(o.created_at)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </Panel>
    </>
  );
}

function Plans() {
  const query = useQuery({
    queryKey: ["platform", "plans"],
    queryFn: async () => {
      const { data, error } = await supabase.from("subscription_plans").select("*").order("sort_order");
      if (error) throw error;
      return data ?? [];
    },
  });
  if (query.isError) return <ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} />;
  if (!query.data) return <Skeleton className="h-48 rounded-xl" />;
  return (
    <Panel title="Plans and prices" description="Prices are per station per month. Leave the price empty for custom pricing.">
      <ul className="divide-y">{query.data.map((p) => <PlanRow key={p.id} plan={p} />)}</ul>
    </Panel>
  );
}

function PlanRow({ plan }: { plan: Plan }) {
  const queryClient = useQueryClient();
  const [price, setPrice] = useState(plan.price_per_station_monthly === null ? "" : String(Number(plan.price_per_station_monthly)));
  const save = useMutation({
    mutationFn: async (patch: { price_per_station_monthly?: number | null; is_active?: boolean; price_is_minimum?: boolean }) => {
      const { error } = await supabase.from("subscription_plans").update(patch).eq("id", plan.id);
      if (error) throw error;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["platform", "plans"] });
      toast.success(`${plan.name} updated`);
    },
    onError: (err) => toast.error(errorMessage(err)),
  });
  const savePrice = () => {
    const trimmed = price.trim();
    if (trimmed === "") return save.mutate({ price_per_station_monthly: null });
    const value = Number(trimmed);
    if (!Number.isFinite(value) || value < 0 || value > 1e12) return void toast.error("Enter a valid price");
    save.mutate({ price_per_station_monthly: value });
  };
  const current = plan.price_per_station_monthly === null ? "" : String(Number(plan.price_per_station_monthly));
  return (
    <li className="grid gap-3 py-3 md:grid-cols-[minmax(0,1fr)_auto_auto_auto] md:items-center">
      <div>
        <p className="text-sm font-semibold">{plan.name}</p>
        <p className="text-xs text-muted-foreground">{plan.price_per_station_monthly === null ? "Custom pricing" : `${plan.price_is_minimum ? "From " : ""}${formatMoney(String(plan.price_per_station_monthly), plan.currency_code)}`}</p>
      </div>
      <div className="flex items-center gap-2">
        <span className="text-xs text-muted-foreground">{plan.currency_code}</span>
        <Input className="h-9 w-36 tabular-nums" inputMode="numeric" value={price} onChange={(e) => setPrice(e.target.value)} aria-label={`${plan.name} price per station per month`} />
        <Button size="sm" variant="outline" disabled={save.isPending || price.trim() === current} onClick={savePrice}>Save</Button>
      </div>
      <label className="flex items-center gap-2 text-xs"><Switch checked={plan.price_is_minimum} onCheckedChange={(v) => save.mutate({ price_is_minimum: v })} aria-label={`${plan.name} price is a starting price`} /> Starting price</label>
      <label className="flex items-center gap-2 text-xs"><Switch checked={plan.is_active} onCheckedChange={(v) => save.mutate({ is_active: v })} aria-label={`${plan.name} is offered`} /> Offered</label>
    </li>
  );
}

function Features() {
  const queryClient = useQueryClient();
  const query = useQuery({
    queryKey: ["platform", "features"],
    queryFn: async () => {
      const { data, error } = await supabase.from("feature_flags").select("*").order("key");
      if (error) throw error;
      return data ?? [];
    },
  });
  const toggle = useMutation({
    mutationFn: async (v: { key: string; enabled: boolean }) => {
      const { error } = await supabase.from("feature_flags").update({ enabled: v.enabled }).eq("key", v.key);
      if (error) throw error;
    },
    onSuccess: async () => { await queryClient.invalidateQueries({ queryKey: ["platform", "features"] }); toast.success("Saved"); },
    onError: (err) => toast.error(errorMessage(err)),
  });
  if (query.isError) return <ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} />;
  if (!query.data) return <Skeleton className="h-32 rounded-xl" />;
  return (
    <Panel title="Feature switches" description="These take effect immediately and are enforced on the server.">
      <ul className="divide-y">
        {query.data.map((f) => (
          <li key={f.key} className="flex items-center justify-between gap-4 py-3">
            <div><p className="text-sm font-semibold">{f.key.replace(/_/g, " ")}</p><p className="text-xs text-muted-foreground">{f.description}</p></div>
            <Switch checked={f.enabled} onCheckedChange={(v) => toggle.mutate({ key: f.key, enabled: v })} aria-label={f.key.replace(/_/g, " ")} />
          </li>
        ))}
      </ul>
    </Panel>
  );
}

function PlatformAudit() {
  const query = useQuery({
    queryKey: ["platform", "audit"],
    queryFn: async () => {
      const { data, error } = await supabase.from("audit_logs").select("id, created_at, action, table_name, record_id, source")
        .in("table_name", ["subscription_plans", "subscriptions", "feature_flags", "platform_admins", "organizations"])
        .order("created_at", { ascending: false }).limit(100);
      if (error) throw error;
      return data ?? [];
    },
  });
  if (query.isError) return <ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} />;
  if (!query.data) return <Skeleton className="h-48 rounded-xl" />;
  return (
    <Panel title="Platform audit log" description="The 100 most recent platform-level changes. Entries cannot be edited or deleted.">
      {query.data.length === 0 ? <p className="py-6 text-center text-sm text-muted-foreground">No platform changes recorded yet.</p> : (
        <ul className="divide-y text-sm">
          {query.data.map((r) => (
            <li key={r.id} className="flex flex-wrap justify-between gap-2 py-2">
              <span><b className="font-semibold capitalize">{r.action}</b> {r.table_name.replace(/_/g, " ")} <span className="text-muted-foreground">· {r.source.replace(/_/g, " ")}</span></span>
              <span className="tabular-nums text-muted-foreground">{formatDateTime(r.created_at)}</span>
            </li>
          ))}
        </ul>
      )}
    </Panel>
  );
}
