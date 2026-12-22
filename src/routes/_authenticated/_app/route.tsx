import { createFileRoute, Outlet } from "@tanstack/react-router";

import { AppShell } from "@/components/app/app-shell";
import { WorkspaceProvider } from "@/lib/workspace";
import { LanguageProvider } from "@/lib/language-context";

export const Route = createFileRoute("/_authenticated/_app")({
  component: AppLayout,
});

function AppLayout() {
  const { user } = Route.useRouteContext();
  return (
    <WorkspaceProvider key={user.id} user={user}>
      <LanguageProvider userId={user.id}>
        <AppShell>
          <Outlet />
        </AppShell>
      </LanguageProvider>
    </WorkspaceProvider>
  );
}
