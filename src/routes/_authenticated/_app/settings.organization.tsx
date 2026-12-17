import { useState, type FormEvent } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { toast } from "sonner";

import { supabase } from "@/integrations/supabase/client";
import { useWorkspace } from "@/lib/workspace";
import { pageHead } from "@/lib/head";
import { errorMessage, PageHeader, Panel } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

export const Route = createFileRoute("/_authenticated/_app/settings/organization")({
  head: () => pageHead("Organization Settings", "Your organization's name, country, currency and timezone."),
  component: OrganizationSettingsPage,
});

function OrganizationSettingsPage() {
  const ws = useWorkspace();
  const queryClient = useQueryClient();
  const canEdit = ws.can("organization.configure");
  const [name, setName] = useState(ws.org.name);

  const save = useMutation({
    mutationFn: async (value: string) => {
      const { error } = await supabase.from("organizations").update({ name: value }).eq("id", ws.org.id);
      if (error) throw error;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["memberships"] });
      toast.success("Organization updated");
    },
    onError: (err) => toast.error(errorMessage(err)),
  });

  const submit = (e: FormEvent) => {
    e.preventDefault();
    const value = name.trim();
    if (value.length < 2 || value.length > 120) return void toast.error("Enter a name between 2 and 120 characters");
    save.mutate(value);
  };

  return (
    <div>
      <PageHeader section="Settings" title="Organization Settings" description="Details that apply to the whole organization." />
      <div className="grid max-w-3xl gap-4">
        <Panel title="Organization">
          <form onSubmit={submit} className="space-y-4" noValidate>
            <div className="space-y-1.5">
              <Label htmlFor="org-name">Organization name</Label>
              <Input id="org-name" value={name} onChange={(e) => setName(e.target.value)} maxLength={120} disabled={!canEdit} />
            </div>
            {canEdit ? <Button type="submit" disabled={save.isPending || name.trim() === ws.org.name}>{save.isPending ? "Saving…" : "Save changes"}</Button>
              : <p className="text-xs text-muted-foreground">Only people who can configure the organization can change this.</p>}
          </form>
        </Panel>
        <Panel title="Regional defaults" description="Set for Tanzania Mainland. Other countries are added as separate configurations in a later phase.">
          <dl className="grid gap-3 text-sm sm:grid-cols-3">
            <div><dt className="text-xs text-muted-foreground">Currency</dt><dd className="font-semibold">{ws.org.currency}</dd></div>
            <div><dt className="text-xs text-muted-foreground">Timezone</dt><dd className="font-semibold">{ws.org.timezone}</dd></div>
            <div><dt className="text-xs text-muted-foreground">Language</dt><dd className="font-semibold">{ws.org.locale === "sw" ? "Swahili" : "English"}</dd></div>
          </dl>
        </Panel>
      </div>
    </div>
  );
}
