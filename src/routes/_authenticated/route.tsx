import { createFileRoute, Outlet, redirect } from "@tanstack/react-router";

import { supabase } from "@/integrations/supabase/client";
import { AuthenticatorGate } from "@/components/app/authenticator-gate";
import { LanguageProvider } from "@/lib/language-context";

export const Route = createFileRoute("/_authenticated")({
  ssr: false,
  beforeLoad: async () => {
    const { data } = await supabase.auth.getUser();
    if (!data.user) throw redirect({ to: "/auth" });
    const meta = data.user.user_metadata as Record<string, unknown> | undefined;
    const fullName = typeof meta?.["full_name"] === "string" ? meta["full_name"] : "";
    return { user: { id: data.user.id, email: data.user.email ?? "", fullName } };
  },
  component: AuthenticatedLayout,
});

function AuthenticatedLayout() {
  const { user } = Route.useRouteContext();
  return (
    <LanguageProvider key={user.id} userId={user.id}>
      <AuthenticatorGate userId={user.id}><Outlet /></AuthenticatorGate>
    </LanguageProvider>
  );
}
