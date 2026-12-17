import { useEffect, useState } from "react";
import { createFileRoute, Link, useNavigate } from "@tanstack/react-router";
import { useQuery, useQueryClient } from "@tanstack/react-query";

import { supabase } from "@/integrations/supabase/client";
import { pageHead } from "@/lib/head";
import { rememberOrg } from "@/lib/workspace";
import { Brand } from "@/components/app/brand";
import { errorMessage } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";

export const Route = createFileRoute("/invite/$token")({
  head: () => pageHead("Invitation", "Accept your invitation to join an organization on GoFuel AI."),
  component: InvitePage,
});

const STATUS_TEXT: Record<string, string> = {
  accepted: "This invitation has already been used.",
  revoked: "This invitation was cancelled. Ask the person who invited you for a new one.",
  expired: "This invitation has expired. Ask the person who invited you for a new one.",
};

function InvitePage() {
  const { token } = Route.useParams();
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const [sessionEmail, setSessionEmail] = useState<string | null | undefined>(undefined);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    void supabase.auth.getSession().then(({ data }) => setSessionEmail(data.session?.user.email ?? null));
  }, []);

  const invitation = useQuery({
    queryKey: ["invitation", token],
    queryFn: async () => {
      const { data, error: err } = await supabase.rpc("get_invitation", { _token: token });
      if (err) throw err;
      return data?.[0] ?? null;
    },
  });

  const accept = async () => {
    setBusy(true);
    setError(null);
    const { data, error: err } = await supabase.rpc("accept_invitation", { _token: token });
    setBusy(false);
    if (err) return setError(errorMessage(err));
    if (data) rememberOrg(data);
    await queryClient.invalidateQueries();
    void navigate({ to: "/dashboard", replace: true });
  };

  const inv = invitation.data;
  const redirect = `/invite/${token}`;

  return (
    <div className="flex min-h-screen items-center justify-center bg-background p-6">
      <div className="w-full max-w-md rounded-xl border bg-card p-6">
        <Link to="/"><Brand tone="light" /></Link>
        {invitation.isPending || sessionEmail === undefined ? (
          <div className="mt-6 space-y-3"><Skeleton className="h-6 w-2/3" /><Skeleton className="h-16 w-full" /></div>
        ) : invitation.isError ? (
          <p role="alert" className="mt-6 text-sm text-destructive">{errorMessage(invitation.error)}</p>
        ) : !inv ? (
          <>
            <h1 className="mt-6 text-xl font-bold">Invitation not found</h1>
            <p className="mt-2 text-sm text-muted-foreground">Check that you opened the complete link you were sent.</p>
          </>
        ) : inv.status !== "pending" ? (
          <>
            <h1 className="mt-6 text-xl font-bold">Invitation unavailable</h1>
            <p className="mt-2 text-sm text-muted-foreground">{STATUS_TEXT[inv.status] ?? "This invitation can no longer be used."}</p>
            <Button asChild variant="outline" className="mt-5 w-full"><Link to="/dashboard">Open GoFuel AI</Link></Button>
          </>
        ) : (
          <>
            <h1 className="mt-6 text-xl font-bold tracking-tight">Join {inv.organization_name}</h1>
            <p className="mt-2 text-sm text-muted-foreground">
              You have been invited as <b className="text-foreground">{inv.role_name}</b>. The invitation was sent to <b className="text-foreground">{inv.email}</b>.
            </p>
            {error && <p role="alert" className="mt-4 rounded-md bg-destructive/10 px-3 py-2 text-sm text-destructive">{error}</p>}
            {sessionEmail ? (
              <>
                <Button className="mt-5 w-full" onClick={() => void accept()} disabled={busy}>{busy ? "Joining…" : "Accept invitation"}</Button>
                <p className="mt-3 text-center text-xs text-muted-foreground">Signed in as {sessionEmail}</p>
              </>
            ) : (
              <div className="mt-5 grid gap-2">
                <Button asChild><Link to="/auth" search={{ mode: "signup", redirect }}>Create an account to accept</Link></Button>
                <Button asChild variant="outline"><Link to="/auth" search={{ redirect }}>I already have an account</Link></Button>
              </div>
            )}
          </>
        )}
      </div>
    </div>
  );
}
