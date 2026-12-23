import { useState, type FormEvent } from "react";
import { createFileRoute, Link, useNavigate } from "@tanstack/react-router";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Building2, PlayCircle } from "lucide-react";
import { z } from "zod";

import { supabase } from "@/integrations/supabase/client";
import { pageHead } from "@/lib/head";
import { membershipsQuery, rememberOrg } from "@/lib/workspace";
import { Brand } from "@/components/app/brand";
import { useSignOut } from "@/components/app/app-shell";
import { errorMessage } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

export const Route = createFileRoute("/_authenticated/onboarding")({
  head: () => pageHead("Set up your organization", "Create your organization and first legal entity on GoFuel AI."),
  component: OnboardingPage,
});

const schema = z.object({
  name: z.string().trim().min(2, "Enter the organization name").max(120),
  entity: z.string().trim().max(160),
});

function OnboardingPage() {
  const { user } = Route.useRouteContext();
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const signOut = useSignOut();
  const memberships = useQuery(membershipsQuery(user.id));
  const [name, setName] = useState("");
  const [entity, setEntity] = useState("");
  const [busy, setBusy] = useState<null | "create" | "demo">(null);
  const [error, setError] = useState<string | null>(null);
  const inDemo = memberships.data?.some((o) => o.isDemo) ?? false;

  const finish = async (orgId: string, to: "/dashboard" | "/stations") => {
    rememberOrg(orgId);
    await queryClient.invalidateQueries();
    void navigate({ to, replace: true });
  };

  const create = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    const parsed = schema.safeParse({ name, entity });
    if (!parsed.success) return setError(parsed.error.issues[0]?.message ?? "Check the form");
    setBusy("create");
    const { data, error: err } = await supabase.rpc("create_organization", {
      _name: parsed.data.name, ...(parsed.data.entity ? { _legal_entity_name: parsed.data.entity } : {}),
    });
    setBusy(null);
    if (err || !data) return setError(errorMessage(err));
    await finish(data, "/stations");
  };

  const openDemo = async () => {
    setError(null);
    setBusy("demo");
    const { data, error: err } = await supabase.rpc("join_demo");
    setBusy(null);
    if (err || !data) return setError(errorMessage(err));
    await finish(data, "/dashboard");
  };

  return (
    <div className="min-h-screen bg-background">
      <header className="flex items-center justify-between border-b bg-ink px-5 py-3">
        <Brand />
        <div className="flex items-center gap-2">
          {(memberships.data?.length ?? 0) > 0 && <Button asChild variant="ghost" className="text-white hover:bg-white/10 hover:text-white"><Link to="/dashboard">Back to app</Link></Button>}
          <Button variant="ghost" className="text-white hover:bg-white/10 hover:text-white" onClick={() => void signOut()}>Sign out</Button>
        </div>
      </header>
      <main className="mx-auto max-w-4xl px-5 py-10">
        <h1 className="text-2xl font-bold tracking-tight">Set up your organization</h1>
        <p className="mt-1 text-sm text-muted-foreground">Signed in as {user.email}. You become the owner of any organization you create.</p>
        {error && <p role="alert" className="mt-4 rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive">{error}</p>}

        <div className="mt-6 grid gap-5 md:grid-cols-[minmax(0,1.3fr)_minmax(0,1fr)]">
          <form onSubmit={create} className="rounded-xl border bg-card p-6" noValidate>
            <Building2 className="size-6 text-gold-deep" />
            <h2 className="mt-3 text-lg font-semibold">Create your organization</h2>
            <p className="mt-1 text-sm text-muted-foreground">Starts on a 14-day trial of GoFuel Core. You add your first station next.</p>
            <div className="mt-5 space-y-4">
              <div className="space-y-1.5">
                <Label htmlFor="org-name">Organization name</Label>
                <Input id="org-name" value={name} onChange={(e) => setName(e.target.value)} maxLength={120} placeholder="e.g. Kilimani Energy Group" />
              </div>
              <div className="space-y-1.5">
                <Label htmlFor="entity-name">Registered company name <span className="font-normal text-muted-foreground">(optional)</span></Label>
                <Input id="entity-name" value={entity} onChange={(e) => setEntity(e.target.value)} maxLength={160} placeholder="Leave empty to use the organization name" />
                <p className="text-xs text-muted-foreground">Each registered company keeps its own books. You can add more later.</p>
              </div>
            </div>
            <Button type="submit" className="mt-6 w-full" disabled={busy !== null}>{busy === "create" ? "Creating…" : "Create organization"}</Button>
            <div className="mt-5 border-t pt-4">
              <h3 className="text-sm font-semibold">What happens next</h3>
              <ol className="mt-2 space-y-2 text-sm text-muted-foreground">
                <li><span className="font-semibold text-foreground">1.</span> Add the station name, code and registered company.</li>
                <li><span className="font-semibold text-foreground">2.</span> Configure products, tanks, pumps and shift patterns.</li>
                <li><span className="font-semibold text-foreground">3.</span> Invite staff and give each person only the access they need.</li>
              </ol>
            </div>
          </form>

          <div className="rounded-xl border bg-card p-6">
            <PlayCircle className="size-6 text-gold-deep" />
            <h2 className="mt-3 text-lg font-semibold">Explore the demonstration</h2>
            <p className="mt-1 text-sm text-muted-foreground">
              GoFuel Tanzania Demo Ltd has five fictional stations and about six months of balanced ledger entries. You join as a read-only viewer.
            </p>
            {inDemo ? (
              <Button asChild variant="outline" className="mt-6 w-full"><Link to="/dashboard">You already have demo access</Link></Button>
            ) : (
              <Button variant="outline" className="mt-6 w-full" onClick={() => void openDemo()} disabled={busy !== null}>{busy === "demo" ? "Opening…" : "Open the demonstration organization"}</Button>
            )}
          </div>
        </div>
      </main>
    </div>
  );
}
