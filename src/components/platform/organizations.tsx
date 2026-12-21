import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { X } from "lucide-react";

import { supabase } from "@/integrations/supabase/client";
import { rpc } from "@/lib/ops";
import { formatCount, formatDate, formatMoney } from "@/lib/format";
import { label, platformQuery, SUBSCRIPTION_STATUS_OPTIONS, type OrgDetail, type OrgRow, type Overview } from "@/lib/platform";
import { DataTable, FormDialog, Loadable, Notice, type Column } from "@/components/app/ops";
import { Panel, StatusPill } from "@/components/app/page";
import { Figure, InviteLinkDialog, usePlatformAct } from "@/components/platform/shared";
import { Button } from "@/components/ui/button";

type Invite = { email: string; token: string };
const SUB_TONE: Record<string, "success" | "gold" | "warning" | "danger" | "neutral"> = { active: "success", trial: "gold", grace: "warning", expired: "danger", cancelled: "neutral" };

const plansQuery = {
  queryKey: ["platform", "plan-options"] as const,
  queryFn: async () => {
    const { data, error } = await supabase.from("subscription_plans").select("key, name, is_active").order("sort_order");
    if (error) throw error;
    return data ?? [];
  },
};

export function OrganizationsTab() {
  const overview = useQuery(platformQuery<Overview>("overview", "platform_overview"));
  const orgs = useQuery(platformQuery<OrgRow[]>("orgs", "platform_org_list"));
  const plans = useQuery(plansQuery);
  const [creating, setCreating] = useState(false);
  const [invite, setInvite] = useState<Invite | null>(null);
  const [selected, setSelected] = useState<string | null>(null);
  const planOptions = (plans.data ?? []).filter((p) => p.is_active).map((p) => ({ value: p.key, label: p.name }));

  const create = usePlatformAct(
    async (v: Record<string, string>) => {
      const res = await rpc<{ organization_id: string; invite_token: string }>("platform_create_organization", {
        _name: v["name"], _legal_entity_name: v["entity"] || null, _plan_key: v["plan"], _trial_days: Number(v["trial_days"]),
        _station_limit: v["station_limit"] ? Number(v["station_limit"]) : null, _owner_email: v["owner_email"],
      });
      return { ...res, email: v["owner_email"] ?? "" };
    },
    "Organization created",
    (res) => { setCreating(false); setSelected(res.organization_id); setInvite({ email: res.email, token: res.invite_token }); },
  );

  const columns: Column<OrgRow>[] = [
    { header: "Organization", cell: (o) => (
      <div>
        <span className="font-semibold">{o.name}</span>
        {o.is_demo && <span className="ml-2 rounded bg-accent px-1.5 text-[10px] font-semibold text-gold-deep">DEMO</span>}
        <div className="text-xs text-muted-foreground">{o.owners || (o.pending_invitations > 0 ? "Owner invited, not yet joined" : "No owner yet")}</div>
      </div>) },
    { header: "Status", cell: (o) => o.status === "suspended" ? <StatusPill tone="danger">Suspended</StatusPill> : <StatusPill tone="success">Active</StatusPill> },
    { header: "Plan", cell: (o) => o.plan_name ?? "—" },
    { header: "Subscription", cell: (o) => o.subscription_status ? (
      <>
        <StatusPill tone={SUB_TONE[o.subscription_status] ?? "neutral"}>{label(o.subscription_status)}</StatusPill>
        {o.subscription_status === "trial" && o.trial_ends_at && <span className="ml-2 text-xs text-muted-foreground">until {formatDate(o.trial_ends_at.slice(0, 10))}</span>}
      </>) : "—" },
    { header: "Stations", align: "right", cell: (o) => `${formatCount(o.stations)}${o.station_limit ? ` of ${formatCount(o.station_limit)}` : ""}` },
    { header: "People", align: "right", cell: (o) => formatCount(o.people) },
    { header: "Owed to GoFuel", align: "right", cell: (o) => formatMoney(o.outstanding) },
    { header: "", cell: (o) => <Button size="sm" variant="outline" onClick={() => setSelected(o.id)} aria-label={`Manage ${o.name}`}>Manage</Button> },
  ];

  return (
    <>
      <Loadable query={overview} height="h-24">
        {(k) => (
          <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
            <Figure label="Customer organizations" value={formatCount(k.organizations)} note={`${formatCount(k.active)} paying · ${formatCount(k.trial)} on trial · ${formatCount(k.suspended)} suspended`} />
            <Figure label="Active stations" value={formatCount(k.stations)} note={`${formatCount(k.billable_stations)} on a paying plan`} />
            <Figure label="Recurring revenue per month" value={formatMoney(k.mrr, k.currency)} note={k.custom_priced > 0 ? `${formatCount(k.custom_priced)} custom-priced not included` : "Paying organizations × stations × plan price"} />
            <Figure label="Open support requests" value={formatCount(k.open_tickets)} />
          </div>
        )}
      </Loadable>
      <p className="mt-2 text-xs text-muted-foreground">Figures exclude the demonstration organization. Recurring revenue is what the plans would bill, not money received.</p>

      {selected && (
        <Loadable query={orgs} height="h-40">
          {(rows) => {
            const org = rows.find((o) => o.id === selected);
            return org ? <OrgPanel org={org} plans={(plans.data ?? []).map((p) => ({ value: p.key, label: p.name }))} onClose={() => setSelected(null)} onInvite={setInvite} /> : null;
          }}
        </Loadable>
      )}

      <Panel className="mt-4" title="Organizations" description="Create a customer, then manage its stations, plan, access and owner invitations."
        action={<Button size="sm" onClick={() => setCreating(true)}>New organization</Button>}>
        <Loadable query={orgs}>{(rows) => <DataTable columns={columns} rows={rows} rowKey={(o) => o.id} empty="No organizations yet." minWidth={980} />}</Loadable>
      </Panel>

      <FormDialog open={creating} onOpenChange={setCreating} pending={create.isPending} wide title="New customer organization"
        description="Creates the organization with its first legal entity, chart of accounts and fuel products, and an invitation for its owner. You do not become a member and cannot see its business records."
        submitLabel="Create organization" initial={{ plan: "core", trial_days: "14" }} onSubmit={(v) => create.mutate(v)}
        fields={[
          { name: "name", label: "Organization name", required: true },
          { name: "entity", label: "Legal entity name", hint: "Leave empty to use the organization name." },
          { name: "plan", label: "Plan", type: "select", options: planOptions, required: true },
          { name: "trial_days", label: "Trial length", unit: "days", type: "integer", required: true, hint: "0 starts the subscription as active." },
          { name: "station_limit", label: "Station limit", type: "integer", hint: "Leave empty for no limit." },
          { name: "owner_email", label: "Owner's email address", required: true },
        ]} />
      <InviteLinkDialog invite={invite} onClose={() => setInvite(null)} />
    </>
  );
}

function OrgPanel({ org, plans, onClose, onInvite }: {
  org: OrgRow; plans: { value: string; label: string }[]; onClose: () => void; onInvite: (invite: Invite) => void;
}) {
  const detail = useQuery(platformQuery<OrgDetail>("org-detail", "platform_org_detail", { _org: org.id }));
  const [dialog, setDialog] = useState<null | "subscription" | "suspend" | "station" | "invite">(null);
  const close = () => setDialog(null);
  const locked = org.is_demo;

  const subscription = usePlatformAct((v: Record<string, string>) => rpc("platform_set_subscription", {
    _org: org.id, _plan_key: v["plan"], _status: v["status"], _trial_ends: v["trial_ends"] || null, _period_end: v["period_end"] || null,
    _station_limit: v["station_limit"] ? Number(v["station_limit"]) : null,
  }), "Subscription updated", close);
  const suspend = usePlatformAct((v: Record<string, string>) => rpc("platform_set_org_status", { _org: org.id, _status: "suspended", _reason: v["reason"] }), "Organization suspended", close);
  const reactivate = usePlatformAct(() => rpc("platform_set_org_status", { _org: org.id, _status: "active", _reason: null }), "Organization reactivated");
  const station = usePlatformAct((v: Record<string, string>) => rpc("platform_add_station", {
    _org: org.id, _entity: v["entity"] || null, _code: v["code"], _name: v["name"], _region: v["region"] || null,
  }), "Station added", close);
  const invite = usePlatformAct(
    async (v: Record<string, string>) => ({ email: v["email"] ?? "", token: await rpc<string>("platform_invite_owner", { _org: org.id, _email: v["email"] }) }),
    "Invitation created", (res) => { close(); onInvite(res); });
  const revoke = usePlatformAct((id: string) => rpc("platform_revoke_invitation", { _id: id }), "Invitation cancelled");

  return (
    <Panel className="mt-4 border-primary" title={org.name}
      description={`Created ${formatDate(org.created_at.slice(0, 10))} · ${org.plan_name ?? "No plan"}${org.subscription_status ? ` · ${label(org.subscription_status)}` : ""}${org.station_limit ? ` · limit ${org.station_limit} stations` : " · no station limit"}`}
      action={<Button size="icon" variant="ghost" onClick={onClose} aria-label="Close organization"><X /></Button>}>
      {locked && <Notice>The demonstration organization cannot be changed here.</Notice>}
      {org.status === "suspended" && <Notice tone="warning">Suspended: {org.suspended_reason}. Its people can view and export, but cannot add or change anything.</Notice>}
      {!locked && (
        <div className="mt-3 flex flex-wrap gap-2">
          <Button size="sm" variant="outline" onClick={() => setDialog("subscription")}>Change plan or subscription</Button>
          <Button size="sm" variant="outline" onClick={() => setDialog("station")}>Add station</Button>
          <Button size="sm" variant="outline" onClick={() => setDialog("invite")}>Invite an owner</Button>
          {org.status === "suspended"
            ? <Button size="sm" disabled={reactivate.isPending} onClick={() => reactivate.mutate(undefined)}>Reactivate</Button>
            : <Button size="sm" variant="destructive" onClick={() => setDialog("suspend")}>Suspend</Button>}
        </div>
      )}
      <Loadable query={detail} height="h-32">
        {(d) => (
          <div className="mt-4 grid gap-5 lg:grid-cols-2">
            <div>
              <h3 className="text-sm font-semibold">Stations ({d.stations.length})</h3>
              {d.stations.length === 0 ? <p className="mt-1 text-sm text-muted-foreground">No stations yet.</p> : (
                <ul className="mt-1 divide-y text-sm">
                  {d.stations.map((s) => (
                    <li key={s.id} className="flex justify-between gap-3 py-1.5">
                      <span><b className="font-semibold">{s.code}</b> {s.name}<span className="text-muted-foreground">{s.region ? ` · ${s.region}` : ""}{d.entities.length > 1 ? ` · ${s.entity}` : ""}</span></span>
                      <StatusPill tone={s.status === "active" ? "success" : "neutral"}>{label(s.status)}</StatusPill>
                    </li>
                  ))}
                </ul>
              )}
            </div>
            <div>
              <h3 className="text-sm font-semibold">People ({d.people.length})</h3>
              {d.people.length === 0 ? <p className="mt-1 text-sm text-muted-foreground">Nobody has joined yet.</p> : (
                <ul className="mt-1 divide-y text-sm">
                  {d.people.map((p) => (
                    <li key={p.id} className="py-1.5">
                      <span className="font-semibold">{p.name || p.email}</span> <span className="text-muted-foreground">{p.name ? `${p.email} · ` : "· "}{p.roles || "No role"}</span>
                      {(p.suspended || p.status !== "active") && <span className="ml-2"><StatusPill tone="warning">{p.suspended ? "Account suspended" : label(p.status)}</StatusPill></span>}
                    </li>
                  ))}
                </ul>
              )}
              <h3 className="mt-4 text-sm font-semibold">Invitations waiting ({d.invitations.length})</h3>
              {d.invitations.length === 0 ? <p className="mt-1 text-sm text-muted-foreground">None.</p> : (
                <ul className="mt-1 divide-y text-sm">
                  {d.invitations.map((i) => (
                    <li key={i.id} className="flex items-center justify-between gap-3 py-1.5">
                      <span>{i.email} <span className="text-muted-foreground">· {i.role} · {i.expired ? "expired" : `until ${formatDate(i.expires_at.slice(0, 10))}`}</span></span>
                      {!locked && <Button size="sm" variant="ghost" disabled={revoke.isPending} onClick={() => revoke.mutate(i.id)}>Cancel</Button>}
                    </li>
                  ))}
                </ul>
              )}
            </div>
          </div>
        )}
      </Loadable>

      <FormDialog open={dialog === "subscription"} onOpenChange={(o) => { if (!o) close(); }} pending={subscription.isPending} title="Plan and subscription"
        description="Changes take effect at once and are recorded in the audit log. No invoice is raised from here." onSubmit={(v) => subscription.mutate(v)}
        initial={{ plan: org.plan_key ?? "core", status: org.subscription_status ?? "trial", trial_ends: org.trial_ends_at?.slice(0, 10) ?? "",
          period_end: org.current_period_end?.slice(0, 10) ?? "", station_limit: org.station_limit ? String(org.station_limit) : "" }}
        fields={[
          { name: "plan", label: "Plan", type: "select", options: plans, required: true },
          { name: "status", label: "Subscription status", type: "select", options: SUBSCRIPTION_STATUS_OPTIONS, required: true },
          { name: "trial_ends", label: "Trial ends on", type: "date", required: true, show: (v) => v["status"] === "trial" },
          { name: "period_end", label: "Paid up to", type: "date", show: (v) => v["status"] !== "trial" },
          { name: "station_limit", label: "Station limit", type: "integer", hint: "Leave empty for no limit." },
        ]} />
      <FormDialog open={dialog === "suspend"} onOpenChange={(o) => { if (!o) close(); }} pending={suspend.isPending} title={`Suspend ${org.name}`} submitLabel="Suspend"
        description="Its people keep read-only access and exports, and cannot add or change anything until you reactivate it. They see the reason." onSubmit={(v) => suspend.mutate(v)}
        fields={[{ name: "reason", label: "Reason", type: "textarea", required: true }]} />
      <FormDialog open={dialog === "station"} onOpenChange={(o) => { if (!o) close(); }} pending={station.isPending} title="Add station" submitLabel="Add station"
        description="Tanks, pumps and prices are set up afterwards by the organization's own people." onSubmit={(v) => station.mutate(v)}
        initial={{ entity: detail.data?.entities[0]?.id ?? "" }}
        fields={[
          ...((detail.data?.entities.length ?? 0) > 1 ? [{ name: "entity", label: "Legal entity", type: "select" as const, required: true, options: (detail.data?.entities ?? []).map((e) => ({ value: e.id, label: e.name })) }] : []),
          { name: "code", label: "Station code", required: true, placeholder: "MKC" },
          { name: "name", label: "Station name", required: true },
          { name: "region", label: "Region" },
        ]} />
      <FormDialog open={dialog === "invite"} onOpenChange={(o) => { if (!o) close(); }} pending={invite.isPending} title="Invite an owner" submitLabel="Create invitation"
        description="Creates a link that makes this person an owner of the organization. An earlier unused invitation to the same address is cancelled." onSubmit={(v) => invite.mutate(v)}
        fields={[{ name: "email", label: "Email address", required: true }]} />
    </Panel>
  );
}
