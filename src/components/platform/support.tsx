import { useState } from "react";
import { useQuery } from "@tanstack/react-query";

import { rpc } from "@/lib/ops";
import { formatDate, formatDateTime } from "@/lib/format";
import { label, platformQuery, PRIORITY_OPTIONS, TICKET_STATUS_OPTIONS, type OrgRow, type PersonRow, type TicketRow } from "@/lib/platform";
import { DataTable, FormDialog, Loadable, Notice, type Column } from "@/components/app/ops";
import { Panel, StatusPill } from "@/components/app/page";
import { usePlatformAct } from "@/components/platform/shared";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Textarea } from "@/components/ui/textarea";

const STATUS_TONE: Record<string, "success" | "gold" | "warning" | "neutral"> = { open: "gold", in_progress: "warning", waiting_customer: "neutral", resolved: "success", closed: "neutral" };
const PRIORITY_TONE: Record<string, "danger" | "warning" | "neutral"> = { urgent: "danger", high: "warning", normal: "neutral", low: "neutral" };

export function SupportTab() {
  const tickets = useQuery(platformQuery<TicketRow[]>("tickets", "platform_tickets"));
  const orgs = useQuery(platformQuery<OrgRow[]>("orgs", "platform_org_list"));
  const [creating, setCreating] = useState(false);
  const [openId, setOpenId] = useState<string | null>(null);
  const open = tickets.data?.find((t) => t.id === openId) ?? null;

  const create = usePlatformAct((v: Record<string, string>) => rpc("platform_create_ticket", {
    _org: v["org"] && v["org"] !== "none" ? v["org"] : null, _contact_name: v["contact_name"] ?? "", _contact_email: v["contact_email"] ?? "",
    _subject: v["subject"], _description: v["description"], _priority: v["priority"],
  }), "Request logged", () => setCreating(false));

  const columns: Column<TicketRow>[] = [
    { header: "Request", cell: (t) => (
      <div>
        <span className="font-semibold">{t.ticket_no}</span> {t.subject}
        <div className="text-xs text-muted-foreground">{t.organization ?? "No organization"} · {t.contact_name || t.contact_email || "No contact"} · {t.source === "customer" ? "sent from the app" : "logged by the team"}</div>
      </div>) },
    { header: "Priority", cell: (t) => <StatusPill tone={PRIORITY_TONE[t.priority] ?? "neutral"}>{label(t.priority)}</StatusPill> },
    { header: "Status", cell: (t) => <StatusPill tone={STATUS_TONE[t.status] ?? "neutral"}>{label(t.status)}</StatusPill> },
    { header: "Handled by", cell: (t) => t.assigned_to ?? "Nobody yet" },
    { header: "Last change", cell: (t) => <span className="whitespace-nowrap">{formatDateTime(t.updated_at)}</span> },
    { header: "", cell: (t) => <Button size="sm" variant="outline" onClick={() => setOpenId(t.id)} aria-label={`Open ${t.ticket_no}`}>Open</Button> },
  ];

  return (
    <>
      <Panel title="Support requests" description="Requests sent by customers from the app, and requests the team logs after a call or message."
        action={<Button size="sm" onClick={() => setCreating(true)}>Log a request</Button>}>
        <Loadable query={tickets}>{(rows) => <DataTable columns={columns} rows={rows} rowKey={(t) => t.id} empty="No support requests yet." minWidth={900} />}</Loadable>
      </Panel>
      <PeopleLookup />

      <FormDialog open={creating} onOpenChange={setCreating} pending={create.isPending} wide title="Log a support request" submitLabel="Log request"
        description="Use this for a request that reached the team by phone, email or message. It is assigned to you." initial={{ org: "none", priority: "normal" }} onSubmit={(v) => create.mutate(v)}
        fields={[
          { name: "org", label: "Organization", type: "select", required: true, options: [{ value: "none", label: "No organization" }, ...(orgs.data ?? []).filter((o) => !o.is_demo).map((o) => ({ value: o.id, label: o.name }))] },
          { name: "priority", label: "Priority", type: "select", options: PRIORITY_OPTIONS, required: true },
          { name: "contact_name", label: "Contact name" },
          { name: "contact_email", label: "Contact email or phone" },
          { name: "subject", label: "Subject", required: true },
          { name: "description", label: "What was asked", type: "textarea", required: true },
        ]} />
      {open && <TicketDialog key={open.id} ticket={open} onClose={() => setOpenId(null)} />}
    </>
  );
}

function TicketDialog({ ticket, onClose }: { ticket: TicketRow; onClose: () => void }) {
  const [status, setStatus] = useState(ticket.status);
  const [priority, setPriority] = useState(ticket.priority);
  const [note, setNote] = useState("");
  const [visible, setVisible] = useState(false);
  const update = usePlatformAct((assign: boolean) => rpc("platform_update_ticket", { _ticket: ticket.id, _status: status, _priority: priority, _assign_to_me: assign }), "Request updated");
  const addNote = usePlatformAct(() => rpc("platform_add_ticket_note", { _ticket: ticket.id, _body: note, _visible: visible }), "Note added", () => { setNote(""); setVisible(false); });
  const canReply = ticket.source === "customer";

  return (
    <Dialog open onOpenChange={(o) => { if (!o) onClose(); }}>
      <DialogContent className="max-h-[92vh] overflow-y-auto sm:max-w-2xl">
        <DialogHeader>
          <DialogTitle>{ticket.ticket_no} · {ticket.subject}</DialogTitle>
          <DialogDescription>
            {ticket.organization ?? "No organization"} · {[ticket.contact_name, ticket.contact_email].filter(Boolean).join(" · ") || "No contact"} · received {formatDateTime(ticket.created_at)}
          </DialogDescription>
        </DialogHeader>
        <p className="whitespace-pre-wrap rounded-md bg-secondary p-3 text-sm">{ticket.description}</p>
        <div className="grid gap-3 sm:grid-cols-[1fr_1fr_auto] sm:items-end">
          <div className="space-y-1">
            <Label htmlFor="t-status">Status</Label>
            <Select value={status} onValueChange={setStatus}>
              <SelectTrigger id="t-status"><SelectValue /></SelectTrigger>
              <SelectContent>{TICKET_STATUS_OPTIONS.map((o) => <SelectItem key={o.value} value={o.value}>{o.label}</SelectItem>)}</SelectContent>
            </Select>
          </div>
          <div className="space-y-1">
            <Label htmlFor="t-priority">Priority</Label>
            <Select value={priority} onValueChange={setPriority}>
              <SelectTrigger id="t-priority"><SelectValue /></SelectTrigger>
              <SelectContent>{PRIORITY_OPTIONS.map((o) => <SelectItem key={o.value} value={o.value}>{o.label}</SelectItem>)}</SelectContent>
            </Select>
          </div>
          <div className="flex gap-2">
            <Button variant="outline" disabled={update.isPending} onClick={() => update.mutate(false)}>Save</Button>
            <Button disabled={update.isPending} onClick={() => update.mutate(true)}>Save and take it</Button>
          </div>
        </div>
        <p className="text-xs text-muted-foreground">Handled by: {ticket.assigned_to ?? "nobody yet"}</p>
        <div>
          <h3 className="text-sm font-semibold">Notes ({ticket.notes.length})</h3>
          {ticket.notes.length === 0 ? <p className="mt-1 text-sm text-muted-foreground">No notes yet.</p> : (
            <ul className="mt-1 space-y-2">
              {ticket.notes.map((n) => (
                <li key={n.id} className="rounded-md border p-2 text-sm">
                  <p className="whitespace-pre-wrap">{n.body}</p>
                  <p className="mt-1 text-xs text-muted-foreground">{n.author ?? "Team"} · {formatDateTime(n.created_at)} · {n.visible ? "shown to the customer" : "internal"}</p>
                </li>
              ))}
            </ul>
          )}
        </div>
        <div className="space-y-2">
          <Label htmlFor="t-note">Add a note</Label>
          <Textarea id="t-note" rows={3} value={note} onChange={(e) => setNote(e.target.value)} />
          <div className="flex flex-wrap items-center justify-between gap-2">
            {canReply ? (
              <label className="flex items-center gap-2 text-sm">
                <Checkbox checked={visible} onCheckedChange={(v) => setVisible(v === true)} /> Show this note to the customer as a reply
              </label>
            ) : <span className="text-xs text-muted-foreground">Notes on a request logged by the team stay internal.</span>}
            <Button disabled={addNote.isPending || note.trim() === ""} onClick={() => addNote.mutate(undefined)}>Add note</Button>
          </div>
          {canReply && <p className="text-xs text-muted-foreground">A reply appears under “Contact support” in the customer's app. No email or message is sent.</p>}
        </div>
      </DialogContent>
    </Dialog>
  );
}

function PeopleLookup() {
  const [text, setText] = useState("");
  const [search, setSearch] = useState("");
  const [target, setTarget] = useState<PersonRow | null>(null);
  const people = useQuery({ ...platformQuery<PersonRow[]>("people", "platform_users", { _search: search }), enabled: search.length >= 2 });
  const suspend = usePlatformAct((v: Record<string, string>) => rpc("platform_set_user_suspended", { _user: target?.id, _suspended: !target?.is_suspended, _reason: v["reason"] }),
    "Account updated", () => setTarget(null));

  const columns: Column<PersonRow>[] = [
    { header: "Person", cell: (p) => (
      <div>
        <span className="font-semibold">{p.full_name || "No name"}</span>
        <div className="text-xs text-muted-foreground">{p.email}{p.phone ? ` · ${p.phone}` : ""}</div>
      </div>) },
    { header: "Account", cell: (p) => (
      <div className="flex flex-wrap gap-1">
        {p.is_suspended ? <StatusPill tone="danger">Suspended</StatusPill> : <StatusPill tone="success">Active</StatusPill>}
        {!p.email_verified && <StatusPill tone="warning">Email not confirmed</StatusPill>}
        {p.on_team && <StatusPill tone="gold">Super Admin</StatusPill>}
      </div>) },
    { header: "Organizations and roles", cell: (p) => p.memberships.length === 0 ? <span className="text-muted-foreground">None</span> : (
      <ul>{p.memberships.map((m) => <li key={m.organization}>{m.organization} <span className="text-muted-foreground">· {m.roles || "No role"}{m.status !== "active" ? ` · ${label(m.status)}` : ""}</span></li>)}</ul>) },
    { header: "Joined", cell: (p) => <span className="whitespace-nowrap">{formatDate(p.created_at.slice(0, 10))}</span> },
    { header: "", cell: (p) => p.on_team ? null : <Button size="sm" variant="outline" onClick={() => setTarget(p)} aria-label={`${p.is_suspended ? "Restore" : "Suspend"} ${p.email}`}>{p.is_suspended ? "Restore" : "Suspend"}</Button> },
  ];

  return (
    <Panel className="mt-4" title="Find a person" description="Search every account by name, email or phone to see where the person belongs and whether the account works.">
      <form className="flex gap-2" onSubmit={(e) => { e.preventDefault(); setSearch(text.trim()); }}>
        <Input value={text} onChange={(e) => setText(e.target.value)} placeholder="Name, email or phone" aria-label="Search people" className="max-w-sm" />
        <Button type="submit" variant="outline" disabled={text.trim().length < 2}>Search</Button>
      </form>
      <div className="mt-3">
        <Notice>Passwords cannot be seen or set here. A person resets their own password from the sign-in page; a new invitation is created under Organizations.</Notice>
      </div>
      {search.length >= 2 && (
        <div className="mt-4">
          <Loadable query={people} height="h-24">{(rows) => <DataTable columns={columns} rows={rows} rowKey={(p) => p.id} empty="Nobody matches this search." minWidth={860} />}</Loadable>
        </div>
      )}
      <FormDialog open={!!target} onOpenChange={(o) => { if (!o) setTarget(null); }} pending={suspend.isPending}
        title={`${target?.is_suspended ? "Restore" : "Suspend"} ${target?.email ?? ""}`} submitLabel={target?.is_suspended ? "Restore account" : "Suspend account"}
        description={target?.is_suspended ? "The person gets back the access their roles give." : "The person loses access to every organization until the account is restored. Their records are kept."}
        onSubmit={(v) => suspend.mutate(v)} fields={[{ name: "reason", label: "Reason", type: "textarea", required: true }]} />
    </Panel>
  );
}
