import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Check } from "lucide-react";

import { supabase } from "@/integrations/supabase/client";
import { useWorkspace } from "@/lib/workspace";
import { cn } from "@/lib/utils";
import { pageHead } from "@/lib/head";
import { EmptyState, ErrorState, errorMessage, PageHeader, Panel } from "@/components/app/page";
import { Skeleton } from "@/components/ui/skeleton";

export const Route = createFileRoute("/_authenticated/_app/settings/roles")({
  head: () => pageHead("Roles and Permissions", "What each role is allowed to do in every part of GoFuel AI."),
  component: RolesPage,
});

const ACTIONS = ["view", "create", "update", "submit", "approve", "reject", "post", "reverse", "export", "manage", "configure"];

function RolesPage() {
  const ws = useWorkspace();
  if (!ws.canAnywhere("roles.view")) {
    return <div><PageHeader section="Settings" title="Roles and Permissions" description="Review what each role can do." /><EmptyState title="Role review is restricted" description="Ask your organization owner if you need to review role permissions." /></div>;
  }
  return <RolesMatrix />;
}

function RolesMatrix() {
  const ws = useWorkspace();
  const [selected, setSelected] = useState<string | null>(null);
  const query = useQuery({
    queryKey: ["roles-matrix", ws.org.id],
    queryFn: async () => {
      const [roles, perms, rp] = await Promise.all([
        supabase.from("roles").select("id, key, name, description, sort_order").order("sort_order"),
        supabase.from("permissions").select("key, module, action"),
        supabase.from("role_permissions").select("role_id, permission_key").range(0, 9999),
      ]);
      if (roles.error) throw roles.error;
      if (perms.error) throw perms.error;
      if (rp.error) throw rp.error;
      const modules = [...new Set((perms.data ?? []).map((p) => p.module))].sort();
      return { roles: roles.data ?? [], modules, granted: new Set((rp.data ?? []).map((r) => `${r.role_id}:${r.permission_key}`)) };
    },
  });

  const header = <PageHeader section="Settings" title="Roles and Permissions" description="The default roles and what each may do. These rules are enforced on the server for every action, not only in the menus." />;
  if (query.isError) return <div>{header}<ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} /></div>;
  if (!query.data) return <div>{header}<Skeleton className="h-96 rounded-xl" /></div>;

  const { roles, modules, granted } = query.data;
  const role = roles.find((r) => r.id === selected) ?? roles[0];

  return (
    <div>
      {header}
      <div className="grid gap-4 lg:grid-cols-[260px_minmax(0,1fr)]">
        <Panel title="Roles">
          <ul className="-mx-2 space-y-0.5">
            {roles.map((r) => (
              <li key={r.id}>
                <button type="button" onClick={() => setSelected(r.id)} aria-pressed={r.id === role?.id}
                  className={cn("w-full rounded-md px-2 py-1.5 text-left text-sm", r.id === role?.id ? "bg-primary font-semibold text-primary-foreground" : "hover:bg-secondary")}>
                  {r.name}
                </button>
              </li>
            ))}
          </ul>
        </Panel>
        {role && (
          <Panel title={role.name} description={role.description}>
            <div className="-mx-4 overflow-x-auto">
              <table className="w-full min-w-[760px] text-xs">
                <thead>
                  <tr className="border-b bg-secondary text-muted-foreground">
                    <th className="px-4 py-2 text-left font-semibold">Area</th>
                    {ACTIONS.map((a) => <th key={a} className="px-1.5 py-2 text-center font-semibold capitalize">{a}</th>)}
                  </tr>
                </thead>
                <tbody>
                  {modules.map((m) => (
                    <tr key={m} className="border-b last:border-0">
                      <td className="px-4 py-1.5 text-sm capitalize">{m.replace(/_/g, " ")}</td>
                      {ACTIONS.map((a) => (
                        <td key={a} className="px-1.5 py-1.5 text-center">
                          {granted.has(`${role.id}:${m}.${a}`) ? <Check className="mx-auto size-4 text-success" aria-label="Allowed" /> : <span className="text-border" aria-label="Not allowed">·</span>}
                        </td>
                      ))}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <p className="mt-4 text-xs text-muted-foreground">Custom roles and changes to these defaults are planned with approval workflows in Phase 3.</p>
          </Panel>
        )}
      </div>
    </div>
  );
}
