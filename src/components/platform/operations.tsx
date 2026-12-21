import { useState } from "react";
import { useQuery } from "@tanstack/react-query";

import { rpc } from "@/lib/ops";
import { formatCount, formatDate, formatDateTime, formatMoney } from "@/lib/format";
import { formatBytes, label, platformQuery, PRODUCT_NAME, type Health, type PriceCapRow, type TeamRow, type UsageRow } from "@/lib/platform";
import { DataTable, FormDialog, Loadable, Notice, type Column } from "@/components/app/ops";
import { Panel, StatusPill } from "@/components/app/page";
import { Figure, usePlatformAct } from "@/components/platform/shared";
import { Button } from "@/components/ui/button";

export function UsageTab() {
  const usage = useQuery(platformQuery<UsageRow[]>("usage", "platform_usage"));
  const columns: Column<UsageRow>[] = [
    { header: "Organization", cell: (u) => <span className="font-semibold">{u.name}</span> },
    { header: "Stations", align: "right", cell: (u) => formatCount(u.stations) },
    { header: "People", align: "right", cell: (u) => formatCount(u.people) },
    { header: "Shifts", align: "right", cell: (u) => formatCount(u.shifts) },
    { header: "Journals", align: "right", cell: (u) => formatCount(u.journals) },
    { header: "Evidence files", align: "right", cell: (u) => `${formatCount(u.evidence_files)} · ${formatBytes(u.evidence_bytes)}` },
    { header: "Changes in 30 days", align: "right", cell: (u) => formatCount(u.changes_30d) },
    { header: "Last activity", cell: (u) => u.last_activity ? <span className="whitespace-nowrap">{formatDateTime(u.last_activity)}</span> : <span className="text-muted-foreground">None</span> },
  ];
  return (
    <>
      <Notice>
        AI CFO, AI Auditor, Smart Scan and Ask GoFuel are not built yet (Phase 5), so there is no AI usage to show and no AI allowance per plan.
        This table counts what each organization has really recorded. Only counts are shown, never a customer's figures.
      </Notice>
      <Panel className="mt-4" title="Use of the system by organization" description="The demonstration organization is left out.">
        <Loadable query={usage}>{(rows) => <DataTable columns={columns} rows={rows} rowKey={(u) => u.id} empty="No customer organizations yet." minWidth={980} />}</Loadable>
      </Panel>
    </>
  );
}

const INTEGRATIONS: [string, string][] = [
  ["SMS and WhatsApp messages", "Not connected. Shift alerts and sign-in codes by message are not sent."],
  ["Mobile money (M-Pesa, Mixx by Yas, Airtel Money, HaloPesa)", "Not connected. Mobile money amounts are typed in by station staff."],
  ["Bank feeds", "Not connected. Bank statements are imported as files by each organization."],
  ["Fiscal devices (EFD / VFD)", "Not connected. Fiscal totals are typed in for comparison only."],
  ["Automatic tank gauges and pump controllers", "Not connected. Dips and meter readings are entered by hand."],
  ["Online payment of GoFuel subscriptions", "Not connected. Invoices and payments are recorded by hand under Billing."],
];

export function ComplianceTab() {
  const caps = useQuery(platformQuery<PriceCapRow[]>("caps", "platform_price_caps_list"));
  const [adding, setAdding] = useState(false);
  const [withdrawing, setWithdrawing] = useState<PriceCapRow | null>(null);
  const save = usePlatformAct((v: Record<string, string>) => rpc("platform_save_price_cap", {
    _region: v["region"], _product: v["product"], _price: v["price"], _from: v["from"], _source: v["source"],
  }), "Price saved", () => setAdding(false));
  const withdraw = usePlatformAct((v: Record<string, string>) => rpc("platform_withdraw_price_cap", { _id: withdrawing?.id, _reason: v["reason"] }), "Price withdrawn", () => setWithdrawing(null));

  const columns: Column<PriceCapRow>[] = [
    { header: "Region", cell: (c) => <span className="font-semibold">{c.region}</span> },
    { header: "Product", cell: (c) => PRODUCT_NAME[c.product_code] ?? c.product_code },
    { header: "Maximum price per litre", align: "right", cell: (c) => formatMoney(c.cap_price, c.currency) },
    { header: "From", cell: (c) => <span className="whitespace-nowrap">{formatDate(c.effective_from)}</span> },
    { header: "To", cell: (c) => c.effective_to ? <span className="whitespace-nowrap">{formatDate(c.effective_to)}</span> : "Open" },
    { header: "Source", cell: (c) => c.source_reference },
    { header: "Status", cell: (c) => c.withdrawn ? <span title={c.withdrawn_reason ?? ""}><StatusPill tone="neutral">Withdrawn</StatusPill></span>
      : c.current ? <StatusPill tone="success">In force</StatusPill> : <StatusPill tone="gold">{c.effective_to ? "Past" : "Upcoming"}</StatusPill> },
    { header: "", cell: (c) => c.withdrawn ? null : <Button size="sm" variant="ghost" onClick={() => setWithdrawing(c)} aria-label={`Withdraw ${c.region} ${c.product_code} from ${c.effective_from}`}>Withdraw</Button> },
  ];

  return (
    <>
      <Notice tone="warning">
        These prices are typed in by the GoFuel team from published notices. They are not fetched from or checked against EWURA, and stations do not use this list yet:
        each organization still compares its prices with the caps it enters itself.
      </Notice>
      <Panel className="mt-4" title="Published maximum fuel prices" description="One price per region, product and start date. A later price closes the earlier one the day before."
        action={<Button size="sm" onClick={() => setAdding(true)}>Add price</Button>}>
        <Loadable query={caps}>{(rows) => <DataTable columns={columns} rows={rows} rowKey={(c) => c.id} empty="No published prices entered yet." minWidth={920} />}</Loadable>
      </Panel>
      <Panel className="mt-4" title="Connections to outside services" description="What is and is not connected today. Connections are planned for Phase 8.">
        <ul className="divide-y text-sm">
          {INTEGRATIONS.map(([name, note]) => (
            <li key={name} className="grid gap-1 py-2.5 sm:grid-cols-[minmax(0,1fr)_auto] sm:items-center">
              <div className="min-w-0"><p className="font-semibold">{name}</p><p className="text-xs text-muted-foreground">{note}</p></div>
              <StatusPill tone="neutral">Not connected</StatusPill>
            </li>
          ))}
        </ul>
      </Panel>

      <FormDialog open={adding} onOpenChange={setAdding} pending={save.isPending} wide title="Add a published price" submitLabel="Save price"
        description="Enter the price exactly as published and say where it was published." initial={{ product: "PMS" }} onSubmit={(v) => save.mutate(v)}
        fields={[
          { name: "region", label: "Region", required: true, placeholder: "Dar es Salaam" },
          { name: "product", label: "Product", type: "select", required: true, options: Object.entries(PRODUCT_NAME).map(([value, name]) => ({ value, label: name })) },
          { name: "price", label: "Maximum price per litre", unit: "TZS", type: "decimal", required: true },
          { name: "from", label: "In force from", type: "date", required: true },
          { name: "source", label: "Where it was published", type: "textarea", required: true, placeholder: "Notice name, number and date" },
        ]} />
      <FormDialog open={!!withdrawing} onOpenChange={(o) => { if (!o) setWithdrawing(null); }} pending={withdraw.isPending} title="Withdraw this price" submitLabel="Withdraw"
        description="Use this for a price entered by mistake. It stays on record as withdrawn. The earlier price is not reopened." onSubmit={(v) => withdraw.mutate(v)}
        fields={[{ name: "reason", label: "Reason", type: "textarea", required: true }]} />
    </>
  );
}

export function Counts({ title, counts, empty }: { title: string; counts: Record<string, number>; empty: string }) {
  const rows = Object.entries(counts).sort(([a], [b]) => a.localeCompare(b));
  return (
    <Panel title={title}>
      {rows.length === 0 ? <p className="text-sm text-muted-foreground">{empty}</p> : (
        <ul className="divide-y text-sm">
          {rows.map(([status, n]) => <li key={status} className="flex justify-between py-1.5"><span>{label(status)}</span><span className="font-semibold tabular-nums">{formatCount(n)}</span></li>)}
        </ul>
      )}
    </Panel>
  );
}

export function HealthTab() {
  const health = useQuery(platformQuery<Health>("health", "platform_health"));
  return (
    <Loadable query={health}>
      {(h) => (
        <>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <p className="text-sm text-muted-foreground">Read from the database at {formatDateTime(h.checked_at)}.</p>
            <Button size="sm" variant="outline" disabled={health.isFetching} onClick={() => void health.refetch()}>Refresh</Button>
          </div>
          <div className="mt-3 grid grid-cols-2 gap-3 md:grid-cols-4">
            <Figure label="Database size" value={formatBytes(h.database_bytes)} note={`${formatCount(h.tables)} tables`} />
            <Figure label="Evidence storage" value={formatBytes(h.evidence_bytes)} note={`${formatCount(h.evidence_files)} files`} />
            <Figure label="Organizations and stations" value={`${formatCount(h.organizations)} · ${formatCount(h.stations)}`} note="Including the demonstration and test organizations" />
            <Figure label="Journals in the ledger" value={formatCount(h.journals)} />
            <Figure label="Accounts" value={formatCount(h.people)} note={`${formatCount(h.signups_7d)} new in 7 days`} />
            <Figure label="Suspended accounts" value={formatCount(h.people_suspended)} />
            <Figure label="Email not confirmed" value={formatCount(h.people_unconfirmed)} />
            <Figure label="Invitations" value={formatCount(h.invitations_pending)} note={`${formatCount(h.invitations_expired)} expired and unused`} />
            <Figure label="Recorded changes" value={formatCount(h.audit_entries)} note={`${formatCount(h.audit_entries_24h)} in the last 24 hours`} />
          </div>
          <div className="mt-4 grid gap-4 md:grid-cols-3">
            <Counts title="Records waiting for accounting" counts={h.posting_queue} empty="Nothing in the queue." />
            <Counts title="Shifts by status" counts={h.shifts} empty="No shifts recorded." />
            <Counts title="Discrepancy cases by status" counts={h.cases} empty="No cases recorded." />
          </div>
          <Panel className="mt-4" title="Suspended accounts" description="Restore an account under Support.">
            {h.suspended_people.length === 0 ? <p className="text-sm text-muted-foreground">No account is suspended.</p> : (
              <ul className="divide-y text-sm">{h.suspended_people.map((p) => <li key={p.id} className="py-1.5"><span className="font-semibold">{p.name || p.email}</span> <span className="text-muted-foreground">{p.email}</span></li>)}</ul>
            )}
          </Panel>
          <div className="mt-4">
            <Notice>
              Not measured here: failed sign-in attempts, server response times, backups and offline sync queues. Offline sync is not built (Phase 8).
              These figures are counts read when the page loads, not a live monitor.
            </Notice>
          </div>
        </>
      )}
    </Loadable>
  );
}

export function TeamTab() {
  const team = useQuery(platformQuery<TeamRow[]>("team", "platform_admin_list"));
  const [adding, setAdding] = useState(false);
  const [removing, setRemoving] = useState<TeamRow | null>(null);
  const add = usePlatformAct((v: Record<string, string>) => rpc("platform_grant_admin", { _email: v["email"] }), "Added to the team", () => setAdding(false));
  const remove = usePlatformAct((v: Record<string, string>) => rpc("platform_revoke_admin", { _email: removing?.email, _reason: v["reason"] }), "Removed from the team", () => setRemoving(null));

  const columns: Column<TeamRow>[] = [
    { header: "Email address", cell: (t) => <span className="font-semibold">{t.email}{t.is_self && <span className="ml-2 text-xs font-normal text-muted-foreground">you</span>}</span> },
    { header: "Name", cell: (t) => t.name || "—" },
    { header: "Access", cell: (t) => t.active ? <StatusPill tone="success">Active</StatusPill> : <StatusPill tone="warning">Waiting for a confirmed sign-in</StatusPill> },
    { header: "Added", cell: (t) => <span className="whitespace-nowrap">{formatDate(t.added_at.slice(0, 10))}</span> },
    { header: "", cell: (t) => t.is_self ? null : <Button size="sm" variant="ghost" onClick={() => setRemoving(t)} aria-label={`Remove ${t.email}`}>Remove</Button> },
  ];

  return (
    <>
      <Panel title="Super Admin team" description="People who can open this area. Everyone here has the same full access; there is no limited support role yet."
        action={<Button size="sm" onClick={() => setAdding(true)}>Add a person</Button>}>
        <Loadable query={team}>{(rows) => <DataTable columns={columns} rows={rows} rowKey={(t) => t.email} empty="Nobody on the team." minWidth={720} />}</Loadable>
      </Panel>
      <div className="mt-3">
        <Notice>Access starts once the person signs in with exactly this address and the address is confirmed. A Super Admin cannot read a customer's business records and cannot remove themselves.</Notice>
      </div>
      <FormDialog open={adding} onOpenChange={setAdding} pending={add.isPending} title="Add a Super Admin" submitLabel="Add to the team"
        description="This person will be able to create and suspend organizations, change plans and prices, and add or remove Super Admins." onSubmit={(v) => add.mutate(v)}
        fields={[{ name: "email", label: "Email address", required: true }]} />
      <FormDialog open={!!removing} onOpenChange={(o) => { if (!o) setRemoving(null); }} pending={remove.isPending} title={`Remove ${removing?.email ?? ""}`} submitLabel="Remove"
        description="The person loses access to this area at once." onSubmit={(v) => remove.mutate(v)} fields={[{ name: "reason", label: "Reason", type: "textarea", required: true }]} />
    </>
  );
}
