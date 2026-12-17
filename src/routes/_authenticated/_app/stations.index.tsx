import { useState, type FormEvent } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { MapPin, Pencil, Plus } from "lucide-react";
import { toast } from "sonner";
import { z } from "zod";

import { supabase } from "@/integrations/supabase/client";
import { useWorkspace, type StationRow } from "@/lib/workspace";
import { pageHead } from "@/lib/head";
import { EmptyState, errorMessage, PageHeader, Panel, StatusPill } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

export const Route = createFileRoute("/_authenticated/_app/stations/")({
  head: () => pageHead("All Stations", "Your petrol stations, the legal entity each belongs to and their status."),
  component: StationsPage,
});

const schema = z.object({
  code: z.string().trim().min(1, "Enter a station code").max(20),
  name: z.string().trim().min(2, "Enter the station name").max(120),
  legal_entity_id: z.string().uuid("Choose a legal entity"),
  region: z.string().trim().max(80),
  address: z.string().trim().max(240),
  phone: z.string().trim().max(30),
  operating_hours: z.string().trim().max(80),
  status: z.enum(["active", "inactive"]),
});
type FormValues = z.infer<typeof schema>;

function StationsPage() {
  const ws = useWorkspace();
  const [editing, setEditing] = useState<StationRow | "new" | null>(null);
  const canCreate = ws.entities.some((e) => ws.can("stations.create", { entityId: e.id }));
  const entityName = (id: string) => ws.entities.find((e) => e.id === id)?.name ?? "—";

  return (
    <div>
      <PageHeader
        section="Stations"
        title="All Stations"
        description="Every station belongs to one legal entity and is a profit centre in its books."
        actions={canCreate ? <Button onClick={() => setEditing("new")}><Plus /> Add station</Button> : undefined}
      />
      {ws.stations.length === 0 ? (
        <EmptyState
          title="No stations yet"
          description={canCreate ? "Add your first station to start organising your business." : "No stations have been assigned to you. Ask an organization owner for access."}
          action={canCreate ? <Button onClick={() => setEditing("new")}><Plus /> Add station</Button> : undefined}
        />
      ) : (
        <Panel>
          <div className="-m-4 overflow-x-auto">
            <table className="w-full min-w-[720px] text-sm">
              <thead>
                <tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
                  <th className="px-4 py-2">Station</th><th className="px-4 py-2">Legal entity</th><th className="px-4 py-2">Region</th>
                  <th className="px-4 py-2">Hours</th><th className="px-4 py-2">Status</th><th className="px-4 py-2" />
                </tr>
              </thead>
              <tbody>
                {ws.stations.map((s) => (
                  <tr key={s.id} className="border-b last:border-0">
                    <td className="px-4 py-2.5 font-semibold"><MapPin className="mr-2 inline size-4 text-gold-deep" />{s.code} – {s.name}</td>
                    <td className="px-4 py-2.5">{entityName(s.legal_entity_id)}</td>
                    <td className="px-4 py-2.5">{s.region ?? "—"}</td>
                    <td className="px-4 py-2.5">{s.operating_hours ?? "—"}</td>
                    <td className="px-4 py-2.5"><StatusPill tone={s.status === "active" ? "success" : "neutral"}>{s.status === "active" ? "Active" : "Inactive"}</StatusPill></td>
                    <td className="px-4 py-2.5 text-right">
                      {ws.can("stations.update", { entityId: s.legal_entity_id, stationId: s.id }) && (
                        <Button variant="ghost" size="sm" onClick={() => setEditing(s)} aria-label={`Edit ${s.name}`}><Pencil /> Edit</Button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Panel>
      )}
      <p className="mt-3 text-xs text-muted-foreground">After adding a station, set up its tanks, pumps, nozzles and prices from Station Overview.</p>
      {editing && <StationDialog station={editing === "new" ? null : editing} onClose={() => setEditing(null)} />}
    </div>
  );
}

function StationDialog({ station, onClose }: { station: StationRow | null; onClose: () => void }) {
  const ws = useWorkspace();
  const queryClient = useQueryClient();
  const entities = ws.entities.filter((e) => e.status === "active" && (station ? true : ws.can("stations.create", { entityId: e.id })));
  const [values, setValues] = useState<FormValues>({
    code: station?.code ?? "", name: station?.name ?? "",
    legal_entity_id: station?.legal_entity_id ?? entities[0]?.id ?? "",
    region: station?.region ?? "", address: station?.address ?? "", phone: station?.phone ?? "",
    operating_hours: station?.operating_hours ?? "", status: station?.status === "inactive" ? "inactive" : "active",
  });
  const [error, setError] = useState<string | null>(null);
  const set = <K extends keyof FormValues>(key: K, value: FormValues[K]) => setValues((v) => ({ ...v, [key]: value }));

  const save = useMutation({
    mutationFn: async (v: FormValues) => {
      const fields = {
        code: v.code, name: v.name, region: v.region || null, address: v.address || null,
        phone: v.phone || null, operating_hours: v.operating_hours || null, status: v.status,
      };
      const { error: err } = station
        ? await supabase.from("stations").update(fields).eq("id", station.id)
        : await supabase.from("stations").insert({ ...fields, organization_id: ws.org.id, legal_entity_id: v.legal_entity_id });
      if (err) throw err.code === "23505" ? new Error("Another station already uses this code") : err;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["structure", ws.org.id] });
      toast.success(station ? "Station updated" : "Station added");
      onClose();
    },
    onError: (err) => setError(errorMessage(err)),
  });

  const submit = (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    const parsed = schema.safeParse(values);
    if (!parsed.success) return setError(parsed.error.issues[0]?.message ?? "Check the form");
    save.mutate(parsed.data);
  };

  return (
    <Dialog open onOpenChange={(open) => !open && onClose()}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{station ? "Edit station" : "Add station"}</DialogTitle>
          <DialogDescription>{station ? "The legal entity of a station cannot be changed after it is created." : "Choose the legal entity whose books this station belongs to."}</DialogDescription>
        </DialogHeader>
        <form onSubmit={submit} className="grid gap-4 sm:grid-cols-2" noValidate>
          <div className="space-y-1.5"><Label htmlFor="st-code">Station code</Label><Input id="st-code" value={values.code} onChange={(e) => set("code", e.target.value)} maxLength={20} placeholder="ST01" /></div>
          <div className="space-y-1.5"><Label htmlFor="st-name">Station name</Label><Input id="st-name" value={values.name} onChange={(e) => set("name", e.target.value)} maxLength={120} /></div>
          <div className="space-y-1.5 sm:col-span-2">
            <Label>Legal entity</Label>
            <Select value={values.legal_entity_id} onValueChange={(v) => set("legal_entity_id", v)} disabled={!!station}>
              <SelectTrigger aria-label="Legal entity"><SelectValue placeholder="Choose a legal entity" /></SelectTrigger>
              <SelectContent>{entities.map((e) => <SelectItem key={e.id} value={e.id}>{e.name}</SelectItem>)}</SelectContent>
            </Select>
          </div>
          <div className="space-y-1.5"><Label htmlFor="st-region">Region</Label><Input id="st-region" value={values.region} onChange={(e) => set("region", e.target.value)} maxLength={80} /></div>
          <div className="space-y-1.5"><Label htmlFor="st-phone">Phone</Label><Input id="st-phone" value={values.phone} onChange={(e) => set("phone", e.target.value)} maxLength={30} /></div>
          <div className="space-y-1.5 sm:col-span-2"><Label htmlFor="st-address">Address</Label><Input id="st-address" value={values.address} onChange={(e) => set("address", e.target.value)} maxLength={240} /></div>
          <div className="space-y-1.5"><Label htmlFor="st-hours">Operating hours</Label><Input id="st-hours" value={values.operating_hours} onChange={(e) => set("operating_hours", e.target.value)} maxLength={80} placeholder="24 hours" /></div>
          <div className="space-y-1.5">
            <Label>Status</Label>
            <Select value={values.status} onValueChange={(v) => set("status", v === "inactive" ? "inactive" : "active")}>
              <SelectTrigger aria-label="Status"><SelectValue /></SelectTrigger>
              <SelectContent><SelectItem value="active">Active</SelectItem><SelectItem value="inactive">Inactive</SelectItem></SelectContent>
            </Select>
          </div>
          {error && <p role="alert" className="rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive sm:col-span-2">{error}</p>}
          <DialogFooter className="sm:col-span-2">
            <Button type="button" variant="outline" onClick={onClose}>Cancel</Button>
            <Button type="submit" disabled={save.isPending}>{save.isPending ? "Saving…" : station ? "Save changes" : "Add station"}</Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
