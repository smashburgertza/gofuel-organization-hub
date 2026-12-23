import { useState, type ReactNode } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  ArrowLeft, Building2, CreditCard, FileClock, LayoutDashboard, LifeBuoy, LogOut, Menu, PanelLeftClose, PanelLeftOpen, Scale, Server, Tags, ToggleRight,
  TrendingUp, Users, type LucideIcon,
} from "lucide-react";
import { toast } from "sonner";

import { supabase } from "@/integrations/supabase/client";
import type { Database } from "@/integrations/supabase/types";
import { platformAdminQuery } from "@/lib/workspace";
import { formatDateTime, formatMoney } from "@/lib/format";
import { cn } from "@/lib/utils";
import { pageHead } from "@/lib/head";
import { Brand } from "@/components/app/brand";
import { BillingTab } from "@/components/platform/billing";
import { DashboardTab } from "@/components/platform/dashboard";
import { ComplianceTab, HealthTab, TeamTab, UsageTab } from "@/components/platform/operations";
import { OrganizationsTab } from "@/components/platform/organizations";
import { SupportTab } from "@/components/platform/support";
import { useSignOut } from "@/components/app/app-shell";
import { ErrorState, errorMessage, Panel } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";

const TABS = ["dashboard", "organizations", "billing", "plans", "usage", "support", "compliance", "health", "team", "features", "audit"] as const;
type Tab = (typeof TABS)[number];
const TAB_LABEL: Record<Tab, string> = {
  dashboard: "Dashboard", organizations: "Organizations", billing: "Billing", plans: "Plans and prices", usage: "Usage", support: "Support",
  compliance: "Prices and connections", health: "System", team: "Team", features: "Feature switches", audit: "Audit log",
};
const TAB_ICON: Record<Tab, LucideIcon> = {
  dashboard: LayoutDashboard, organizations: Building2, billing: CreditCard, plans: Tags, usage: TrendingUp, support: LifeBuoy,
  compliance: Scale, health: Server, team: Users, features: ToggleRight, audit: FileClock,
};
const TAB_NOTE: Record<Tab, string> = {
  dashboard: "The whole GoFuel business at a glance: customers, stations, revenue, money owed, support and station activity.",
  organizations: "Create a customer, then manage its stations, plan, access and owner invitations.",
  billing: "Invoices to customers and the payments received for them.",
  plans: "What each plan costs per station per month.",
  usage: "How much each customer uses the system.",
  support: "Requests from customers, and looking up any person with an account.",
  compliance: "Published maximum fuel prices and the outside services that are not connected yet.",
  health: "Size and counts of what the system holds.",
  team: "Who on the GoFuel team can open this area.",
  features: "Turn parts of the product on or off for everyone.",
  audit: "Every change made in this area.",
};
const GROUPS: { title: string; tabs: Tab[] }[] = [
  { title: "Overview", tabs: ["dashboard"] },
  { title: "Customers", tabs: ["organizations", "billing", "plans", "usage", "support"] },
  { title: "Platform", tabs: ["compliance", "health", "features"] },
  { title: "Control", tabs: ["team", "audit"] },
];
type Plan = Database["public"]["Tables"]["subscription_plans"]["Row"];

export const Route = createFileRoute("/_authenticated/platform")({
  validateSearch: (s: Record<string, unknown>): { tab?: Tab } => {
    const tab = s["tab"];
    return typeof tab === "string" && (TABS as readonly string[]).includes(tab) ? { tab: tab as Tab } : {};
  },
  head: () => pageHead("Platform administration", "GoFuel AI platform administration: organizations, billing, support, prices, system figures and the team."),
  component: PlatformPage,
});

function SideMenu({ tab, collapsed, onNavigate }: { tab: Tab; collapsed: boolean; onNavigate?: () => void }) {
  return (
    <nav aria-label="Platform sections" className="flex-1 overflow-y-auto px-2 py-3 [scrollbar-width:thin]">
      {GROUPS.map((group) => (
        <div key={group.title} className="mb-3">
          {!collapsed && <div className="px-2.5 pb-1 text-[11px] font-semibold uppercase tracking-wide text-sidebar-foreground/50">{group.title}</div>}
          <ul className="space-y-0.5">
            {group.tabs.map((t) => {
              const Icon = TAB_ICON[t];
              const active = t === tab;
              return (
                <li key={t}>
                  <Link
                    to="/platform" search={{ tab: t }} title={collapsed ? TAB_LABEL[t] : undefined} aria-label={TAB_LABEL[t]}
                    {...(active ? { "aria-current": "page" as const } : {})} {...(onNavigate ? { onClick: onNavigate } : {})}
                    className={cn(
                      "flex h-9 items-center gap-2.5 rounded-md text-[13.5px] font-medium transition-colors",
                      collapsed ? "justify-center" : "px-2.5",
                      active ? "bg-sidebar-primary font-semibold text-sidebar-primary-foreground" : "text-sidebar-foreground/80 hover:bg-sidebar-accent hover:text-white",
                    )}
                  >
                    <Icon className="size-[18px] shrink-0" />
                    {!collapsed && <span className="truncate">{TAB_LABEL[t]}</span>}
                  </Link>
                </li>
              );
            })}
          </ul>
        </div>
      ))}
    </nav>
  );
}

function SideFooter({ collapsed, onSignOut }: { collapsed: boolean; onSignOut: () => void }) {
  const cls = cn("flex h-9 w-full items-center gap-2.5 rounded-md text-[13.5px] font-medium text-sidebar-foreground/80 transition-colors hover:bg-sidebar-accent hover:text-white", collapsed ? "justify-center" : "px-2.5");
  return (
    <div className="space-y-0.5 border-t border-sidebar-border p-2">
      <Link to="/dashboard" className={cls} aria-label="Back to app" title={collapsed ? "Back to app" : undefined}><ArrowLeft className="size-[18px] shrink-0" />{!collapsed && <span>Back to app</span>}</Link>
      <button type="button" className={cls} aria-label="Sign out" title={collapsed ? "Sign out" : undefined} onClick={onSignOut}><LogOut className="size-[18px] shrink-0" />{!collapsed && <span>Sign out</span>}</button>
    </div>
  );
}

function Badge() {
  return <span className="rounded bg-primary px-2 py-0.5 text-xs font-bold text-primary-foreground">Super Admin</span>;
}

function PlatformPage() {
  const { user } = Route.useRouteContext();
  const search = Route.useSearch();
  const signOut = useSignOut();
  const admin = useQuery(platformAdminQuery(user.id));
  const tab = search.tab ?? "dashboard";
  const [collapsed, setCollapsed] = useState(false);
  const [mobileOpen, setMobileOpen] = useState(false);
  const allowed = admin.isSuccess && admin.data === true;
  const leave = () => void signOut();

  let body: ReactNode;
  if (admin.isPending) body = <Skeleton className="h-64 rounded-xl" />;
  else if (admin.isError) body = <ErrorState message="We could not verify platform access." onRetry={() => void admin.refetch()} />;
  else if (!allowed) {
    body = (
      <div className="mx-auto mt-10 max-w-md rounded-xl border bg-card p-8 text-center">
        <h1 className="text-lg font-semibold">Platform administrators only</h1>
        <p className="mt-2 text-sm text-muted-foreground">Your account does not have platform administration access.</p>
        <Button asChild className="mt-5"><Link to="/dashboard">Back to app</Link></Button>
      </div>
    );
  } else {
    body = (
      <>
        <h1 className="border-l-4 border-primary pl-3 text-2xl font-bold tracking-tight">{TAB_LABEL[tab]}</h1>
        <p className="mt-1 pl-4 text-sm text-muted-foreground">{TAB_NOTE[tab]} Customer business records are not visible here.</p>
        <div className="mt-5">
          {tab === "dashboard" && <DashboardTab />}
          {tab === "organizations" && <OrganizationsTab />}
          {tab === "billing" && <BillingTab />}
          {tab === "usage" && <UsageTab />}
          {tab === "support" && <SupportTab />}
          {tab === "compliance" && <ComplianceTab />}
          {tab === "health" && <HealthTab />}
          {tab === "team" && <TeamTab />}
          {tab === "plans" && <Plans />}
          {tab === "features" && <Features />}
          {tab === "audit" && <PlatformAudit />}
        </div>
      </>
    );
  }

  return (
    <div className="flex min-h-screen bg-background">
      <aside className={cn("sticky top-0 hidden h-screen shrink-0 flex-col border-r border-sidebar-border bg-sidebar transition-[width] duration-200 lg:flex", collapsed ? "w-16" : "w-[248px]")}>
        <div className={cn("flex h-14 items-center border-b border-sidebar-border", collapsed ? "justify-center" : "justify-between px-4")}>
          <Link to="/platform" search={{}} aria-label="Platform administration home"><Brand collapsed={collapsed} /></Link>
          {!collapsed && (
            <button type="button" onClick={() => setCollapsed(true)} aria-label="Collapse menu" className="rounded-md p-1.5 text-sidebar-foreground/70 hover:bg-sidebar-accent hover:text-white">
              <PanelLeftClose className="size-4" />
            </button>
          )}
        </div>
        {!collapsed && allowed && <div className="px-4 pt-3"><Badge /></div>}
        {allowed ? <SideMenu tab={tab} collapsed={collapsed} /> : <div className="flex-1" />}
        {collapsed && (
          <button type="button" onClick={() => setCollapsed(false)} aria-label="Expand menu" className="m-2 flex h-9 items-center justify-center rounded-md text-sidebar-foreground/70 hover:bg-sidebar-accent hover:text-white">
            <PanelLeftOpen className="size-4" />
          </button>
        )}
        <SideFooter collapsed={collapsed} onSignOut={leave} />
      </aside>

      <Sheet open={mobileOpen} onOpenChange={setMobileOpen}>
        <SheetContent side="left" className="flex w-[280px] flex-col gap-0 border-sidebar-border bg-sidebar p-0 text-sidebar-foreground [&>button]:text-white">
          <SheetHeader className="h-14 justify-center border-b border-sidebar-border px-4 text-left">
            <SheetTitle asChild><div><Brand /></div></SheetTitle>
            <SheetDescription className="sr-only">Platform sections</SheetDescription>
          </SheetHeader>
          {allowed ? <SideMenu tab={tab} collapsed={false} onNavigate={() => setMobileOpen(false)} /> : <div className="flex-1" />}
          <SideFooter collapsed={false} onSignOut={leave} />
        </SheetContent>
      </Sheet>

      <div className="flex min-w-0 flex-1 flex-col">
        <header className="sticky top-0 z-30 flex h-14 items-center gap-3 bg-ink px-3 lg:hidden">
          <Button variant="ghost" size="icon" className="text-white hover:bg-white/10 hover:text-white" aria-label="Open menu" onClick={() => setMobileOpen(true)}><Menu /></Button>
          <Brand />{allowed && <Badge />}
        </header>
        <main className="mx-auto w-full max-w-7xl px-4 py-6 md:px-6">{body}</main>
      </div>
    </div>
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
        .in("table_name", ["subscription_plans", "subscriptions", "feature_flags", "platform_admins", "platform_admin_grants", "organizations", "platform_invoices", "platform_payments",
          "support_tickets", "support_ticket_notes", "platform_price_caps", "platform_people"])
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
