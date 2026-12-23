import { useState, type FormEvent } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { Pencil, Plus } from "lucide-react";
import { toast } from "sonner";
import { z } from "zod";

import { supabase } from "@/integrations/supabase/client";
import { useWorkspace, type EntityRow } from "@/lib/workspace";
import { pageHead } from "@/lib/head";
import { EmptyState, errorMessage, PageHeader, Panel, StatusPill } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

export const Route = createFileRoute("/_authenticated/_app/settings/legal-entities")({
  head: () => pageHead("Registered Companies", "The registered companies in your organization. Each keeps its own books."),
  component: LegalEntitiesPage,
});

const schema = z.object({
  name: z.string().trim().min(2, "Enter the registered name").max(160),
  registration_number: z.string().trim().max(60),
  tax_identification_number: z.string().trim().max(60),
});

function LegalEntitiesPage() {
  const ws = useWorkspace();
  const [editing, setEditing] = useState<EntityRow | "new" | null>(null);
  const canCreate = ws.can("legal_entities.create");

  return (
    <div>
      <PageHeader
        section="Settings"
        title="Registered Companies"
        description="Each registered company has its own chart of accounts, periods and journals. Every station belongs to one company."
        actions={canCreate ? <Button onClick={() => setEditing("new")}><Plus /> Add company</Button> : undefined}
      />
      {ws.entities.length === 0 ? <EmptyState title="No registered companies" description="You have not been given access to any registered company." /> : (
        <Panel>
          <div className="-m-4 overflow-x-auto">
            <table className="w-full min-w-[640px] text-sm">
              <thead>
                <tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
                  <th className="px-4 py-2">Registered name</th><th className="px-4 py-2">Registration no.</th><th className="px-4 py-2">Tax ID (TIN)</th>
                  <th className="px-4 py-2 text-right">Stations</th><th className="px-4 py-2">Status</th><th className="px-4 py-2" />
                </tr>
              </thead>
              <tbody>
                {ws.entities.map((e) => (
                  <tr key={e.id} className="border-b last:border-0">
                    <td className="px-4 py-2.5 font-semibold">{e.name}</td>
                    <td className="px-4 py-2.5">{e.registration_number ?? "—"}</td>
                    <td className="px-4 py-2.5">{e.tax_identification_number ?? "—"}</td>
                    <td className="px-4 py-2.5 text-right tabular-nums">{ws.stations.filter((s) => s.legal_entity_id === e.id).length}</td>
                    <td className="px-4 py-2.5"><StatusPill tone={e.status === "active" ? "success" : "neutral"}>{e.status === "active" ? "Active" : "Archived"}</StatusPill></td>
                    <td className="px-4 py-2.5 text-right">
                      {ws.can("legal_entities.update", { entityId: e.id }) && <Button variant="ghost" size="sm" onClick={() => setEditing(e)} aria-label={`Edit ${e.name}`}><Pencil /> Edit</Button>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Panel>
      )}
      {editing && <EntityDialog entity={editing === "new" ? null : editing} onClose={() => setEditing(null)} />}
    </div>
  );
}

function EntityDialog({ entity, onClose }: { entity: EntityRow | null; onClose: () => void }) {
  const ws = useWorkspace();
  const queryClient = useQueryClient();
  const [values, setValues] = useState({
    name: entity?.name ?? "", registration_number: entity?.registration_number ?? "", tax_identification_number: entity?.tax_identification_number ?? "",
  });
  const [error, setError] = useState<string | null>(null);

  const save = useMutation({
    mutationFn: async (v: z.infer<typeof schema>) => {
      const fields = { name: v.name, registration_number: v.registration_number || null, tax_identification_number: v.tax_identification_number || null };
      const { error: err } = entity
        ? await supabase.from("legal_entities").update(fields).eq("id", entity.id)
        : await supabase.from("legal_entities").insert({ ...fields, organization_id: ws.org.id });
      if (err) throw err;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["structure", ws.org.id] });
      toast.success(entity ? "Legal entity updated" : "Legal entity added with its default chart of accounts");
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
          <DialogTitle>{entity ? "Edit legal entity" : "Add legal entity"}</DialogTitle>
          <DialogDescription>{entity ? "Update the registered details." : "A default petroleum chart of accounts and this year's monthly periods are created automatically."}</DialogDescription>
        </DialogHeader>
        <form onSubmit={submit} className="space-y-4" noValidate>
          <div className="space-y-1.5"><Label htmlFor="le-name">Registered name</Label><Input id="le-name" value={values.name} onChange={(e) => setValues((v) => ({ ...v, name: e.target.value }))} maxLength={160} /></div>
          <div className="space-y-1.5"><Label htmlFor="le-reg">Registration number</Label><Input id="le-reg" value={values.registration_number} onChange={(e) => setValues((v) => ({ ...v, registration_number: e.target.value }))} maxLength={60} /></div>
          <div className="space-y-1.5"><Label htmlFor="le-tin">Tax identification number</Label><Input id="le-tin" value={values.tax_identification_number} onChange={(e) => setValues((v) => ({ ...v, tax_identification_number: e.target.value }))} maxLength={60} /></div>
          {error && <p role="alert" className="rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive">{error}</p>}
          <DialogFooter>
            <Button type="button" variant="outline" onClick={onClose}>Cancel</Button>
            <Button type="submit" disabled={save.isPending}>{save.isPending ? "Saving…" : entity ? "Save changes" : "Add legal entity"}</Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
