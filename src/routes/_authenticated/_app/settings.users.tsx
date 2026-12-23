import { useState, type FormEvent } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Copy, Plus, UserPlus, X } from "lucide-react";
import { toast } from "sonner";
import { z } from "zod";

import { supabase } from "@/integrations/supabase/client";
import { useWorkspace } from "@/lib/workspace";
import { canViewShiftCrew } from "@/lib/shift-crew";
import { formatDateTime } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, ErrorState, errorMessage, PageHeader, Panel, StatusPill } from "@/components/app/page";
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription,
  AlertDialogFooter, AlertDialogHeader, AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Skeleton } from "@/components/ui/skeleton";

export const Route = createFileRoute("/_authenticated/_app/settings/users")({
  head: () => pageHead("Users", "People in your organization, their roles and the stations they can reach."),
  component: UsersPage,
});

function useRoles(orgId: string) {
  return useQuery({
    queryKey: ["roles", orgId],
    queryFn: async () => {
      const { data, error } = await supabase.from("roles").select("id, key, name, description, sort_order").order("sort_order");
      if (error) throw error;
      return data ?? [];
    },
  });
}

function UsersPage() {
  const ws = useWorkspace();
  const canManage = ws.can("users.manage");
  if (!canManage && !ws.canAnywhere("users.view")) {
    return <div><PageHeader section="Settings" title="Users" description="Review team accounts and access." /><EmptyState title="Team access is restricted" description="Ask your organization owner if you need to review team accounts." /></div>;
  }
  return <UsersDirectory key={String(canManage)} canManage={canManage} />;
}

type AccessAction = { kind: "status"; member: string; status: "suspended" | "active" } | { kind: "removeRole" | "revoke"; id: string };

function UsersDirectory({ canManage }: { canManage: boolean }) {
  const ws = useWorkspace();
  const queryClient = useQueryClient();
  const canReviewCrew = canViewShiftCrew(ws.canAnywhere);
  const [memberSearch, setMemberSearch] = useState("");
  const [memberStatus, setMemberStatus] = useState("all");
  const [dialog, setDialog] = useState<null | { kind: "invite" } | { kind: "role"; memberId: string; name: string }>(null);
  const [link, setLink] = useState<string | null>(null);
  const [confirmation, setConfirmation] = useState<{ action: AccessAction; title: string; detail: string } | null>(null);
  const roles = useRoles(ws.org.id);

  const members = useQuery({
    queryKey: ["members", ws.org.id],
    queryFn: async () => {
      const [m, r] = await Promise.all([
        supabase.from("organization_members").select("id, user_id, status, created_at, profiles(email, full_name)").eq("organization_id", ws.org.id).order("created_at"),
        supabase.from("member_roles").select("id, member_id, role_id, legal_entity_id, station_id").eq("organization_id", ws.org.id),
      ]);
      if (m.error) throw m.error;
      if (r.error) throw r.error;
      return (m.data ?? []).map((row) => ({ ...row, grants: (r.data ?? []).filter((g) => g.member_id === row.id) }));
    },
  });

  const invitations = useQuery({
    queryKey: ["invitations", ws.org.id],
    enabled: canManage,
    queryFn: async () => {
      const { data, error } = await supabase.from("invitations").select("id, email, role_id, legal_entity_id, station_id, expires_at, accepted_at, revoked_at")
        .eq("organization_id", ws.org.id).is("accepted_at", null).is("revoked_at", null).order("created_at", { ascending: false });
      if (error) throw error;
      return data ?? [];
    },
  });

  const refresh = async () => {
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: ["members", ws.org.id] }),
      queryClient.invalidateQueries({ queryKey: ["invitations", ws.org.id] }),
      queryClient.invalidateQueries({ queryKey: ["access", ws.org.id] }),
    ]);
  };

  const action = useMutation({
    mutationFn: async (a: AccessAction) => {
      const res = a.kind === "status" ? await supabase.rpc("set_member_status", { _member: a.member, _status: a.status })
        : a.kind === "removeRole" ? await supabase.rpc("remove_member_role", { _id: a.id })
        : await supabase.rpc("revoke_invitation", { _id: a.id });
      if (res.error) throw res.error;
    },
    onSuccess: async () => { await refresh(); toast.success("Saved"); },
    onError: (err) => toast.error(errorMessage(err)),
  });

  const roleName = (id: string) => roles.data?.find((r) => r.id === id)?.name ?? "Role";
  const scopeName = (entityId: string | null, stationId: string | null) =>
    stationId ? (ws.stations.find((s) => s.id === stationId)?.name ?? "One station")
      : entityId ? (ws.entities.find((e) => e.id === entityId)?.name ?? "One legal entity") : "Whole organization";
  const term = memberSearch.trim().toLowerCase();
  const filteredMembers = members.data?.filter((member) =>
    (memberStatus === "all" || member.status === memberStatus) &&
    (!term || [member.profiles?.full_name, member.profiles?.email].some((value) => value?.toLowerCase().includes(term))));

  return (
    <div>
      <PageHeader
        section="Settings"
        title="Users"
        description="Review team accounts and their access to the organization, registered companies or stations."
        actions={<>
          {canReviewCrew && <Button asChild variant="outline"><Link to="/operations/shifts" search={{ view: "crew" }}>Review shift crew</Link></Button>}
          {canManage && <Button onClick={() => setDialog({ kind: "invite" })}><UserPlus /> Invite person</Button>}
        </>}
      />

      {members.isError ? <ErrorState message={errorMessage(members.error)} onRetry={() => void members.refetch()} /> : !members.data || !filteredMembers ? (
        <div className="space-y-2">{[0, 1, 2].map((i) => <Skeleton key={i} className="h-14" />)}</div>
      ) : (
        <Panel title="Team directory" description="GoFuel accounts and their access status.">
          <div className="mb-3 flex flex-wrap items-end gap-3">
            <div className="w-full space-y-1 sm:max-w-sm">
              <Label htmlFor="member-search">Find a team member</Label>
              <Input id="member-search" type="search" placeholder="Name or email" value={memberSearch} onChange={(event) => setMemberSearch(event.target.value)} />
            </div>
            <div className="min-w-40 space-y-1">
              <Label htmlFor="member-status">Account status</Label>
              <Select value={memberStatus} onValueChange={setMemberStatus}>
                <SelectTrigger id="member-status"><SelectValue /></SelectTrigger>
                <SelectContent><SelectItem value="all">All accounts</SelectItem><SelectItem value="active">Active</SelectItem><SelectItem value="suspended">Suspended</SelectItem></SelectContent>
              </Select>
            </div>
          </div>
          <p role="status" className="text-xs text-muted-foreground">Showing {filteredMembers.length} of {members.data.length} accounts</p>
          {filteredMembers.length === 0 && <p className="py-4 text-sm text-muted-foreground">No team accounts match these filters.</p>}
          <ul className="divide-y">
            {filteredMembers.map((m) => {
              const self = m.user_id === ws.user.id;
              return (
                <li key={m.id} className="grid gap-2 py-3 md:grid-cols-[minmax(0,1fr)_minmax(0,1.4fr)_auto] md:items-center">
                  <div className="min-w-0">
                    <p className="truncate text-sm font-semibold">{m.profiles?.full_name || m.profiles?.email || "Member"}{self && <span className="ml-1.5 text-xs font-normal text-muted-foreground">(you)</span>}</p>
                    <p className="truncate text-xs text-muted-foreground">{m.profiles?.email}</p>
                  </div>
                  <div className="flex flex-wrap gap-1.5">
                    {m.grants.length === 0 && <span className="text-xs text-muted-foreground">No role</span>}
                    {m.grants.map((g) => (
                      <span key={g.id} className="inline-flex items-center gap-1 rounded-full border bg-secondary py-0.5 pl-2.5 pr-1 text-xs">
                        <b className="font-semibold">{roleName(g.role_id)}</b><span className="text-muted-foreground">· {scopeName(g.legal_entity_id, g.station_id)}</span>
                        {canManage ? (
                          <button type="button" className="flex size-7 items-center justify-center rounded-full hover:bg-destructive/15 hover:text-destructive"
                            aria-label={`Remove ${roleName(g.role_id)}`} disabled={action.isPending}
                            onClick={() => setConfirmation({
                              action: { kind: "removeRole", id: g.id },
                              title: "Remove this role?",
                              detail: `Remove ${roleName(g.role_id)} for ${m.profiles?.full_name || m.profiles?.email || "this member"} at ${scopeName(g.legal_entity_id, g.station_id)}.`,
                            })}><X className="size-3" /></button>
                        ) : <span className="w-1" />}
                      </span>
                    ))}
                  </div>
                  <div className="flex flex-wrap items-center gap-2 md:justify-end">
                    <StatusPill tone={m.status === "active" ? "success" : "danger"}>{m.status === "active" ? "Active" : "Suspended"}</StatusPill>
                    {canReviewCrew && <Button asChild variant="ghost" size="sm">
                      <Link to="/operations/shifts" search={{ view: "crew", member: m.id }}
                        aria-label={`View assigned shifts for ${m.profiles?.full_name || m.profiles?.email || "member"}`}>Assigned shifts</Link>
                    </Button>}
                    {canManage && (
                      <>
                        <Button variant="outline" size="sm" onClick={() => setDialog({ kind: "role", memberId: m.id, name: m.profiles?.full_name || m.profiles?.email || "member" })}><Plus /> Role</Button>
                        {!self && <Button variant="ghost" size="sm" disabled={action.isPending} onClick={() => setConfirmation({
                          action: { kind: "status", member: m.id, status: m.status === "active" ? "suspended" : "active" },
                          title: m.status === "active" ? "Suspend access?" : "Restore access?",
                          detail: `${m.status === "active" ? "Suspend" : "Restore"} access to ${ws.org.name} for ${m.profiles?.full_name || m.profiles?.email || "this member"}.`,
                        })}>{m.status === "active" ? "Suspend" : "Reactivate"}</Button>}
                      </>
                    )}
                  </div>
                </li>
              );
            })}
          </ul>
        </Panel>
      )}

      {canManage && (
        <Panel className="mt-4" title="Pending invitations" description="Invitation emails are not sent automatically yet: copy the link when you create an invitation and share it yourself. Links expire after 7 days and work once, for the invited email address only.">
          {!invitations.data ? <Skeleton className="h-10" /> : invitations.data.length === 0 ? (
            <EmptyState title="No pending invitations" description="Invite a colleague to give them a role in this organization." />
          ) : (
            <ul className="divide-y text-sm">
              {invitations.data.map((i) => (
                <li key={i.id} className="flex flex-wrap items-center justify-between gap-2 py-2.5">
                  <span><b className="font-semibold">{i.email}</b> <span className="text-muted-foreground">· {roleName(i.role_id)} · {scopeName(i.legal_entity_id, i.station_id)}</span></span>
                  <span className="flex items-center gap-3 text-xs text-muted-foreground">Expires {formatDateTime(i.expires_at)}
                    <Button variant="ghost" size="sm" disabled={action.isPending} onClick={() => setConfirmation({
                      action: { kind: "revoke", id: i.id },
                      title: "Cancel invitation?",
                      detail: `The invitation link for ${i.email} will stop working.`,
                    })}>Cancel invitation</Button>
                  </span>
                </li>
              ))}
            </ul>
          )}
        </Panel>
      )}

      {dialog && roles.data && (
        <GrantDialog
          mode={dialog}
          roles={roles.data}
          onClose={() => setDialog(null)}
          onDone={async (token) => {
            setDialog(null);
            await refresh();
            if (token) setLink(`${window.location.origin}/invite/${token}`);
            else toast.success("Role added");
          }}
        />
      )}

      <Dialog open={link !== null} onOpenChange={(open) => !open && setLink(null)}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Invitation created</DialogTitle>
            <DialogDescription>Send this link to the person you invited. It is shown only once, works for 7 days and only for their email address. Invitation emails are not sent automatically yet.</DialogDescription>
          </DialogHeader>
          <div className="flex gap-2">
            <Input readOnly value={link ?? ""} aria-label="Invitation link" onFocus={(e) => e.target.select()} />
            <Button type="button" onClick={() => { void navigator.clipboard.writeText(link ?? "").then(() => toast.success("Link copied")); }}><Copy /> Copy</Button>
          </div>
        </DialogContent>
      </Dialog>
      <AlertDialog open={confirmation !== null} onOpenChange={(open) => !open && setConfirmation(null)}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>{confirmation?.title}</AlertDialogTitle>
            <AlertDialogDescription>{confirmation?.detail}</AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>Go back</AlertDialogCancel>
            <AlertDialogAction onClick={() => { if (confirmation) action.mutate(confirmation.action); }}>Confirm change</AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  );
}

const emailSchema = z.string().trim().email("Enter a valid email address").max(255);

function GrantDialog({ mode, roles, onClose, onDone }: {
  mode: { kind: "invite" } | { kind: "role"; memberId: string; name: string };
  roles: { id: string; key: string; name: string; description: string }[];
  onClose: () => void;
  onDone: (token: string | null) => Promise<void>;
}) {
  const ws = useWorkspace();
  const [email, setEmail] = useState("");
  const [roleId, setRoleId] = useState("");
  const [scope, setScope] = useState("org");
  const [error, setError] = useState<string | null>(null);
  const selectable = roles.filter((r) => r.key !== "ai_service_account");
  const role = roles.find((r) => r.id === roleId);

  const save = useMutation({
    mutationFn: async () => {
      const entity = scope.startsWith("e:") ? scope.slice(2) : null;
      const station = scope.startsWith("s:") ? scope.slice(2) : null;
      const scopeArgs = { ...(entity ? { _entity: entity } : {}), ...(station ? { _station: station } : {}) };
      if (mode.kind === "invite") {
        const parsed = emailSchema.safeParse(email);
        if (!parsed.success) throw new Error(parsed.error.issues[0]?.message ?? "Invalid email");
        const { data, error: err } = await supabase.rpc("create_invitation", { _org: ws.org.id, _email: parsed.data, _role: roleId, ...scopeArgs });
        if (err) throw err;
        return data;
      }
      const { error: err } = await supabase.rpc("assign_member_role", { _member: mode.memberId, _role: roleId, ...scopeArgs });
      if (err) throw err;
      return null;
    },
    onSuccess: (token) => void onDone(token),
    onError: (err) => setError(errorMessage(err)),
  });

  const submit = (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    if (!roleId) return setError("Choose a role");
    save.mutate();
  };

  return (
    <Dialog open onOpenChange={(open) => !open && onClose()}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{mode.kind === "invite" ? "Invite a person" : `Add a role for ${mode.name}`}</DialogTitle>
          <DialogDescription>You can only give roles whose access does not exceed your own.</DialogDescription>
        </DialogHeader>
        <form onSubmit={submit} className="space-y-4" noValidate>
          {mode.kind === "invite" && (
            <div className="space-y-1.5"><Label htmlFor="inv-email">Email address</Label><Input id="inv-email" type="email" value={email} onChange={(e) => setEmail(e.target.value)} maxLength={255} /></div>
          )}
          <div className="space-y-1.5">
            <Label>Role</Label>
            <Select value={roleId} onValueChange={setRoleId}>
              <SelectTrigger aria-label="Role"><SelectValue placeholder="Choose a role" /></SelectTrigger>
              <SelectContent>{selectable.map((r) => <SelectItem key={r.id} value={r.id}>{r.name}</SelectItem>)}</SelectContent>
            </Select>
            {role && <p className="text-xs text-muted-foreground">{role.description}</p>}
          </div>
          <div className="space-y-1.5">
            <Label>Applies to</Label>
            <Select value={scope} onValueChange={setScope}>
              <SelectTrigger aria-label="Applies to"><SelectValue /></SelectTrigger>
              <SelectContent>
                <SelectItem value="org">Whole organization</SelectItem>
                {ws.entities.map((e) => <SelectItem key={e.id} value={`e:${e.id}`}>Legal entity: {e.name}</SelectItem>)}
                {ws.stations.map((s) => <SelectItem key={s.id} value={`s:${s.id}`}>Station: {s.name}</SelectItem>)}
              </SelectContent>
            </Select>
          </div>
          {error && <p role="alert" className="rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive">{error}</p>}
          <DialogFooter>
            <Button type="button" variant="outline" onClick={onClose}>Cancel</Button>
            <Button type="submit" disabled={save.isPending}>{save.isPending ? "Saving…" : mode.kind === "invite" ? "Create invitation" : "Add role"}</Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
