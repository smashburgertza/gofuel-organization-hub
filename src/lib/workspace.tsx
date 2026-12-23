import { createContext, useCallback, useContext, useMemo, useState, type ReactNode } from "react";
import { useQuery } from "@tanstack/react-query";
import { Navigate } from "@tanstack/react-router";

import { supabase } from "@/integrations/supabase/client";
import type { Database } from "@/integrations/supabase/types";
import { hasPermission, hasPermissionAnywhere, type Grant, type Scope } from "@/lib/access";
import { ownerNeedsMfa } from "@/lib/owner-mfa";
import { AuthenticatorPrompt, useMfaSession } from "@/components/app/authenticator-gate";
import { Skeleton } from "@/components/ui/skeleton";

export type StationRow = Database["public"]["Tables"]["stations"]["Row"];
export type EntityRow = Database["public"]["Tables"]["legal_entities"]["Row"];

export interface OrgSummary {
  id: string;
  name: string;
  isDemo: boolean;
  currency: string;
  timezone: string;
  locale: string;
}

export interface SessionUser {
  id: string;
  email: string;
  fullName: string;
}

interface WorkspaceValue {
  user: SessionUser;
  orgs: OrgSummary[];
  org: OrgSummary;
  memberId: string;
  grants: Grant[];
  entities: EntityRow[];
  stations: StationRow[];
  stationId: string | null;
  /** Legal entity filter; implied by the selected station when one is chosen. */
  entityId: string | null;
  isPlatformAdmin: boolean;
  setOrgId: (id: string) => void;
  setStationId: (id: string | null) => void;
  setEntityId: (id: string | null) => void;
  can: (permission: string, scope?: Scope) => boolean;
  canAnywhere: (permission: string) => boolean;
}

const WorkspaceContext = createContext<WorkspaceValue | null>(null);
const ORG_KEY = "gofuel.org";

export function rememberOrg(id: string) {
  window.localStorage.setItem(ORG_KEY, id);
}

export function useWorkspace(): WorkspaceValue {
  const value = useContext(WorkspaceContext);
  if (!value) throw new Error("useWorkspace must be used inside the application layout");
  return value;
}

export const membershipsQuery = (userId: string) => ({
  queryKey: ["memberships", userId] as const,
  queryFn: async (): Promise<OrgSummary[]> => {
    const { data, error } = await supabase
      .from("organization_members")
      .select("organizations(id, name, is_demo, currency_code, timezone, default_locale)")
      .eq("user_id", userId)
      .eq("status", "active");
    if (error) throw error;
    return (data ?? [])
      .flatMap((row) => (row.organizations ? [row.organizations] : []))
      .map((o) => ({ id: o.id, name: o.name, isDemo: o.is_demo, currency: o.currency_code, timezone: o.timezone, locale: o.default_locale }))
      .sort((a, b) => Number(a.isDemo) - Number(b.isDemo) || a.name.localeCompare(b.name));
  },
});

export const platformAdminQuery = (userId: string) => ({
  queryKey: ["platform-admin", userId] as const,
  queryFn: async (): Promise<boolean> => {
    const { data, error } = await supabase.rpc("is_platform_admin");
    if (error) throw error;
    return data === true;
  },
});

interface AccessPayload {
  member_id: string;
  grants: { id: string; role_key: string; role_name: string; legal_entity_id: string | null; station_id: string | null; permissions: string[] }[];
}

export function WorkspaceProvider({ user, children }: { user: SessionUser; children: ReactNode }) {
  const { status: mfa } = useMfaSession();
  const [orgId, setOrgIdState] = useState<string | null>(() => window.localStorage.getItem(ORG_KEY));
  const [stationByOrg, setStationByOrg] = useState<Record<string, string | null>>({});
  const [entityByOrg, setEntityByOrg] = useState<Record<string, string | null>>({});

  const memberships = useQuery(membershipsQuery(user.id));
  const admin = useQuery(platformAdminQuery(user.id));
  const org = memberships.data?.find((o) => o.id === orgId) ?? memberships.data?.[0];

  const access = useQuery({
    queryKey: ["access", org?.id, user.id],
    enabled: !!org,
    queryFn: async () => {
      const { data, error } = await supabase.rpc("my_access", { _org: org!.id });
      if (error) throw error;
      const payload = data as unknown as AccessPayload | null;
      if (!payload) throw new Error("You no longer have access to this organization.");
      return {
        memberId: payload.member_id,
        grants: payload.grants.map<Grant>((g) => ({
          id: g.id, roleKey: g.role_key, roleName: g.role_name,
          legalEntityId: g.legal_entity_id, stationId: g.station_id, permissions: g.permissions,
        })),
      };
    },
  });

  const needsOwnerMfa = access.isSuccess && ownerNeedsMfa(access.data.grants, mfa);
  const structure = useQuery({
    queryKey: ["structure", org?.id, user.id],
    enabled: access.isSuccess && !needsOwnerMfa,
    queryFn: async () => {
      const [entities, stations] = await Promise.all([
        supabase.from("legal_entities").select("*").eq("organization_id", org!.id).order("name"),
        supabase.from("stations").select("*").eq("organization_id", org!.id).order("code"),
      ]);
      if (entities.error) throw entities.error;
      if (stations.error) throw stations.error;
      return { entities: entities.data ?? [], stations: stations.data ?? [] };
    },
  });

  const setOrgId = useCallback((id: string) => {
    rememberOrg(id);
    setOrgIdState(id);
  }, []);

  const grants = access.data?.grants;
  const stations = structure.data?.stations;
  const selected = org ? (stationByOrg[org.id] ?? null) : null;
  const stationId = selected && stations?.some((s) => s.id === selected) ? selected : null;
  const selectedEntity = org ? (entityByOrg[org.id] ?? null) : null;
  const entityId = selectedEntity && structure.data?.entities.some((e) => e.id === selectedEntity) ? selectedEntity : null;

  const value = useMemo<WorkspaceValue | null>(() => {
    if (!org || !access.data || !structure.data) return null;
    const g = access.data.grants;
    return {
      user,
      orgs: memberships.data ?? [],
      org,
      memberId: access.data.memberId,
      grants: g,
      entities: structure.data.entities,
      stations: structure.data.stations,
      stationId,
      entityId,
      isPlatformAdmin: admin.isSuccess && admin.data === true,
      setOrgId,
      setStationId: (id) => setStationByOrg((prev) => ({ ...prev, [org.id]: id })),
      setEntityId: (id) => {
        setEntityByOrg((prev) => ({ ...prev, [org.id]: id }));
        const current = structure.data.stations.find((st) => st.id === stationId);
        if (id && current && current.legal_entity_id !== id) setStationByOrg((prev) => ({ ...prev, [org.id]: null }));
      },
      can: (permission, scope) => hasPermission(g, permission, scope),
      canAnywhere: (permission) => hasPermissionAnywhere(g, permission),
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [org, grants, stations, stationId, entityId, admin.data, admin.isSuccess, memberships.data, user, setOrgId]);

  const error = memberships.error ?? access.error ?? (needsOwnerMfa ? null : structure.error);
  if (error) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-background p-6">
        <div className="max-w-md rounded-xl border bg-card p-6 text-center">
          <h1 className="text-lg font-semibold">We could not load your workspace</h1>
          <p className="mt-2 text-sm text-muted-foreground">{error instanceof Error ? error.message : "Please try again."}</p>
          <button
            className="mt-4 rounded-md bg-primary px-4 py-2 text-sm font-medium text-primary-foreground"
            onClick={() => {
              void memberships.refetch();
              void access.refetch();
              if (access.isSuccess && !needsOwnerMfa) void structure.refetch();
            }}
          >
            Try again
          </button>
        </div>
      </div>
    );
  }
  if (memberships.isSuccess && memberships.data.length === 0) return <Navigate to="/onboarding" replace />;
  if (needsOwnerMfa) return <AuthenticatorPrompt key={org?.id} userId={user.id} mode="enroll" />;
  if (!value) {
    return (
      <div className="flex min-h-screen bg-background" aria-busy="true" aria-label="Loading workspace">
        <div className="hidden w-[248px] bg-sidebar lg:block" />
        <div className="flex-1 space-y-4 p-6">
          <Skeleton className="h-10 w-full" />
          <div className="grid gap-4 md:grid-cols-4">
            {[0, 1, 2, 3].map((i) => <Skeleton key={i} className="h-28" />)}
          </div>
          <Skeleton className="h-72 w-full" />
        </div>
      </div>
    );
  }
  // Drop open forms, invitation links and other view state when the organization changes.
  return <WorkspaceContext.Provider key={value.org.id} value={value}>{children}</WorkspaceContext.Provider>;
}
