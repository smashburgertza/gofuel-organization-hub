import { createFileRoute, Outlet, redirect } from "@tanstack/react-router";

import { supabase } from "@/integrations/supabase/client";

export const Route = createFileRoute("/_authenticated")({
  ssr: false,
  beforeLoad: async () => {
    const { data } = await supabase.auth.getUser();
    if (!data.user) throw redirect({ to: "/auth" });
    const meta = data.user.user_metadata as Record<string, unknown> | undefined;
    const fullName = typeof meta?.["full_name"] === "string" ? meta["full_name"] : "";
    return { user: { id: data.user.id, email: data.user.email ?? "", fullName } };
  },
  component: () => <Outlet />,
});
