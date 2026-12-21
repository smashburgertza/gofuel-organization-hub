import type { ReactNode } from "react";
import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { ArrowRight } from "lucide-react";

import { formatCount, formatDate, formatDateTime, formatMoney } from "@/lib/format";
import { formatBytes, label, platformQuery, type Health, type InvoiceRow, type OrgRow, type Overview, type TicketRow, type UsageRow } from "@/lib/platform";
import { Loadable } from "@/components/app/ops";
import { Panel, StatusPill } from "@/components/app/page";
import { Counts } from "@/components/platform/operations";
import { Figure } from "@/components/platform/shared";
import { Button } from "@/components/ui/button";

type Section = "organizations" | "billing" | "usage" | "support" | "health";
const TRIAL_WARNING_DAYS = 7;
const OPEN_TICKET = new Set(["open", "in_progress", "waiting_customer"]);

function Open({ to, children }: { to: Section; children: ReactNode }) {
  return (
    <Link to="/platform" search={{ tab: to }} className="inline-flex items-center gap-1 whitespace-nowrap text-sm font-semibold text-gold-deep underline-offset-4 hover:underline">
      {children}<ArrowRight className="size-3.5" />
    </Link>
  );
}

/** Things that need someone on the GoFuel team to act, each read from the lists the other screens use. */
export function attention(orgs: OrgRow[], invoices: InvoiceRow[], tickets: TicketRow[], now: number): { key: string; tone: "danger" | "warning"; text: string; to: Section }[] {
  const items: { key: string; tone: "danger" | "warning"; text: string; to: Section }[] = [];
  for (const i of invoices) if (i.status === "issued" && i.overdue) items.push({ key: `i${i.id}`, tone: "danger", text: `Invoice ${i.invoice_no} for ${i.organization} is overdue: ${formatMoney(i.outstanding, i.currency)} still owed since ${formatDate(i.due_date)}`, to: "billing" });
  for (const t of tickets) if (OPEN_TICKET.has(t.status) && (t.priority === "urgent" || t.priority === "high")) items.push({ key: `t${t.id}`, tone: "danger", text: `${label(t.priority)} support request ${t.ticket_no}: ${t.subject}`, to: "support" });
  for (const o of orgs) {
    if (o.is_demo) continue;
    if (o.status === "suspended") items.push({ key: `s${o.id}`, tone: "warning", text: `${o.name} is suspended${o.suspended_reason ? `: ${o.suspended_reason}` : ""}`, to: "organizations" });
    if (o.subscription_status === "trial" && o.trial_ends_at) {
      const ends = Date.parse(o.trial_ends_at);
      if (ends < now) items.push({ key: `e${o.id}`, tone: "danger", text: `${o.name}: trial ended on ${formatDate(o.trial_ends_at.slice(0, 10))} and no plan has started`, to: "organizations" });
      else if (ends - now <= TRIAL_WARNING_DAYS * 86_400_000) items.push({ key: `e${o.id}`, tone: "warning", text: `${o.name}: trial ends on ${formatDate(o.trial_ends_at.slice(0, 10))}`, to: "organizations" });
    }
    if (o.subscription_status === "grace" || o.subscription_status === "expired") items.push({ key: `g${o.id}`, tone: "warning", text: `${o.name}: subscription is ${o.subscription_status === "grace" ? "in its grace period" : "expired"}`, to: "organizations" });
    if (!o.owners) items.push({ key: `o${o.id}`, tone: "warning", text: `${o.name} has no owner yet${o.pending_invitations > 0 ? " (invitation sent, not accepted)" : ""}`, to: "organizations" });
    if (o.active_stations === 0) items.push({ key: `n${o.id}`, tone: "warning", text: `${o.name} has no active station`, to: "organizations" });
  }
  return items;
}

export function DashboardTab() {
  const overview = useQuery(platformQuery<Overview>("overview", "platform_overview"));
  const orgs = useQuery(platformQuery<OrgRow[]>("orgs", "platform_org_list"));
  const invoices = useQuery(platformQuery<InvoiceRow[]>("invoices", "platform_invoices_list"));
  const tickets = useQuery(platformQuery<TicketRow[]>("tickets", "platform_tickets"));
  const usage = useQuery(platformQuery<UsageRow[]>("usage", "platform_usage"));
  const health = useQuery(platformQuery<Health>("health", "platform_health"));

  return (
    <>
      <div className="flex flex-wrap gap-2">
        <Button asChild size="sm"><Link to="/platform" search={{ tab: "organizations" }}>Add a customer</Link></Button>
        <Button asChild size="sm" variant="outline"><Link to="/platform" search={{ tab: "billing" }}>Issue an invoice</Link></Button>
        <Button asChild size="sm" variant="outline"><Link to="/platform" search={{ tab: "support" }}>Support requests</Link></Button>
      </div>

      <div className="mt-4">
        <Loadable query={overview} height="h-44">
          {(k) => (
            <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
              <Figure label="Customer organizations" value={formatCount(k.organizations)} note={`${formatCount(k.active)} paying · ${formatCount(k.trial)} on trial · ${formatCount(k.suspended)} suspended`} />
              <Figure label="Active stations" value={formatCount(k.stations)} note={`${formatCount(k.billable_stations)} on a paying plan`} />
              <Figure label="Recurring revenue per month" value={formatMoney(k.mrr, k.currency)} note={k.custom_priced > 0 ? `${formatCount(k.custom_priced)} custom-priced not included` : "Paying organizations × stations × plan price"} />
              <Figure label="Recurring revenue per year" value={formatMoney(k.arr, k.currency)} note="Twelve months at today's plans" />
              <Figure label="Owed to GoFuel" value={formatMoney(k.outstanding, k.currency)} note="Invoices issued and not fully paid" />
              <Figure label="Overdue invoices" value={formatCount(k.overdue_invoices)} />
              <Figure label="Open support requests" value={formatCount(k.open_tickets)} />
              <Figure label="People with an account" value={health.data ? formatCount(health.data.people) : "…"} note={health.data ? `${formatCount(health.data.signups_7d)} new in 7 days` : "Loading"} />
            </div>
          )}
        </Loadable>
        <p className="mt-2 text-xs text-muted-foreground">Figures exclude the demonstration organization. Recurring revenue is what the plans would bill, not money received.</p>
      </div>

      <Panel className="mt-4" title="Needs attention" description="Overdue invoices, urgent requests, and customers that are suspended, ending a trial, or not fully set up.">
        <Loadable query={orgs} height="h-24">
          {(o) => (
            <Loadable query={invoices} height="h-24">
              {(i) => (
                <Loadable query={tickets} height="h-24">
                  {(t) => {
                    const items = attention(o, i, t, Date.now());
                    return items.length === 0 ? <p className="text-sm text-muted-foreground">Nothing needs attention right now.</p> : (
                      <ul className="divide-y text-sm">
                        {items.map((item) => (
                          <li key={item.key} className="grid grid-cols-[auto_minmax(0,1fr)_auto] items-start gap-3 py-2">
                            <StatusPill tone={item.tone}>{item.tone === "danger" ? "Act now" : "Check"}</StatusPill>
                            <span className="min-w-0">{item.text}</span>
                            <Open to={item.to}>Open</Open>
                          </li>
                        ))}
                      </ul>
                    );
                  }}
                </Loadable>
              )}
            </Loadable>
          )}
        </Loadable>
      </Panel>

      <div className="mt-4 grid gap-4 xl:grid-cols-2">
        <Panel title="Customers" description="Every customer organization, with its plan and what it owes." action={<Open to="organizations">Manage</Open>}>
          <Loadable query={orgs}>
            {(rows) => {
              const real = rows.filter((o) => !o.is_demo);
              return real.length === 0 ? <p className="text-sm text-muted-foreground">No customer organizations yet.</p> : (
                <ul className="divide-y text-sm">
                  {real.slice(0, 8).map((o) => (
                    <li key={o.id} className="grid grid-cols-[minmax(0,1fr)_auto] gap-3 py-2">
                      <span className="min-w-0">
                        <span className="block truncate font-semibold">{o.name}</span>
                        <span className="block truncate text-xs text-muted-foreground">{o.plan_name ?? "No plan"} · {formatCount(o.active_stations)} active stations · {formatCount(o.people)} people</span>
                      </span>
                      <span className="text-right">
                        {o.status === "suspended" ? <StatusPill tone="danger">Suspended</StatusPill> : <StatusPill tone={o.subscription_status === "active" ? "success" : "gold"}>{label(o.subscription_status ?? "no plan")}</StatusPill>}
                        <span className="mt-0.5 block text-xs tabular-nums text-muted-foreground">Owes {formatMoney(o.outstanding)}</span>
                      </span>
                    </li>
                  ))}
                  {real.length > 8 && <li className="py-2 text-xs text-muted-foreground">{formatCount(real.length - 8)} more under Organizations.</li>}
                </ul>
              );
            }}
          </Loadable>
        </Panel>

        <Panel title="Most active customers" description="Recorded changes in the last 30 days. Counts only, never a customer's figures." action={<Open to="usage">All usage</Open>}>
          <Loadable query={usage}>
            {(rows) => rows.length === 0 ? <p className="text-sm text-muted-foreground">No customer organizations yet.</p> : (
              <ul className="divide-y text-sm">
                {[...rows].sort((a, b) => b.changes_30d - a.changes_30d).slice(0, 8).map((u) => (
                  <li key={u.id} className="grid grid-cols-[minmax(0,1fr)_auto] gap-3 py-2">
                    <span className="min-w-0">
                      <span className="block truncate font-semibold">{u.name}</span>
                      <span className="block truncate text-xs text-muted-foreground">{formatCount(u.shifts)} shifts · {formatCount(u.journals)} journals · last active {u.last_activity ? formatDateTime(u.last_activity) : "never"}</span>
                    </span>
                    <span className="font-semibold tabular-nums">{formatCount(u.changes_30d)}</span>
                  </li>
                ))}
              </ul>
            )}
          </Loadable>
        </Panel>

        <Panel title="Invoices waiting for payment" action={<Open to="billing">Billing</Open>}>
          <Loadable query={invoices}>
            {(rows) => {
              const due = rows.filter((i) => i.status === "issued");
              return due.length === 0 ? <p className="text-sm text-muted-foreground">No invoice is waiting for payment.</p> : (
                <ul className="divide-y text-sm">
                  {due.slice(0, 6).map((i) => (
                    <li key={i.id} className="grid grid-cols-[minmax(0,1fr)_auto] gap-3 py-2">
                      <span className="min-w-0">
                        <span className="block truncate"><span className="font-semibold">{i.invoice_no}</span> {i.organization}</span>
                        <span className="block text-xs text-muted-foreground">Due {formatDate(i.due_date)}{i.overdue ? " · overdue" : ""}</span>
                      </span>
                      <span className="font-semibold tabular-nums">{formatMoney(i.outstanding, i.currency)}</span>
                    </li>
                  ))}
                  {due.length > 6 && <li className="py-2 text-xs text-muted-foreground">{formatCount(due.length - 6)} more under Billing.</li>}
                </ul>
              );
            }}
          </Loadable>
        </Panel>

        <Panel title="Open support requests" action={<Open to="support">Support</Open>}>
          <Loadable query={tickets}>
            {(rows) => {
              const open = rows.filter((t) => OPEN_TICKET.has(t.status));
              return open.length === 0 ? <p className="text-sm text-muted-foreground">No support request is open.</p> : (
                <ul className="divide-y text-sm">
                  {open.slice(0, 6).map((t) => (
                    <li key={t.id} className="grid grid-cols-[minmax(0,1fr)_auto] gap-3 py-2">
                      <span className="min-w-0">
                        <span className="block truncate"><span className="font-semibold">{t.ticket_no}</span> {t.subject}</span>
                        <span className="block truncate text-xs text-muted-foreground">{t.organization ?? "No organization"} · {formatDateTime(t.created_at)}</span>
                      </span>
                      <StatusPill tone={t.priority === "urgent" || t.priority === "high" ? "danger" : "neutral"}>{label(t.priority)}</StatusPill>
                    </li>
                  ))}
                  {open.length > 6 && <li className="py-2 text-xs text-muted-foreground">{formatCount(open.length - 6)} more under Support.</li>}
                </ul>
              );
            }}
          </Loadable>
        </Panel>
      </div>

      <h2 className="mt-6 text-sm font-semibold">Station operations across all customers</h2>
      <p className="text-xs text-muted-foreground">Counts of records only, including the demonstration organization. A customer's sales, stock and money are never shown here.</p>
      <div className="mt-3">
        <Loadable query={health}>
          {(h) => (
            <>
              <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
                <Figure label="Journals in the ledger" value={formatCount(h.journals)} />
                <Figure label="Recorded changes" value={formatCount(h.audit_entries)} note={`${formatCount(h.audit_entries_24h)} in the last 24 hours`} />
                <Figure label="Evidence files" value={formatCount(h.evidence_files)} note={formatBytes(h.evidence_bytes)} />
                <Figure label="Database size" value={formatBytes(h.database_bytes)} note={`Read at ${formatDateTime(h.checked_at)}`} />
              </div>
              <div className="mt-4 grid gap-4 md:grid-cols-3">
                <Counts title="Shifts by status" counts={h.shifts} empty="No shifts recorded." />
                <Counts title="Records waiting for accounting" counts={h.posting_queue} empty="Nothing in the queue." />
                <Counts title="Discrepancy cases by status" counts={h.cases} empty="No cases recorded." />
              </div>
            </>
          )}
        </Loadable>
      </div>
    </>
  );
}
