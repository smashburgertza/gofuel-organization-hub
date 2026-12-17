export interface Grant {
  id: string;
  roleKey: string;
  roleName: string;
  legalEntityId: string | null;
  stationId: string | null;
  permissions: string[];
}

export interface Scope {
  entityId?: string | null | undefined;
  stationId?: string | null | undefined;
}

/**
 * Mirrors the database rule (has_permission) for showing or hiding controls.
 * The database remains the authority: every read and write is checked there again.
 * - organization-wide grant: applies everywhere
 * - legal-entity grant: applies to that entity and its stations (pass the station's entity)
 * - station grant: applies to that station only
 */
export function hasPermission(grants: Grant[], permission: string, scope: Scope = {}): boolean {
  return grants.some((g) => {
    if (!g.permissions.includes(permission)) return false;
    if (!g.legalEntityId && !g.stationId) return true;
    if (g.stationId) return !!scope.stationId && g.stationId === scope.stationId;
    return !!scope.entityId && g.legalEntityId === scope.entityId;
  });
}

/** True when the permission is held at any scope; used for navigation visibility. */
export function hasPermissionAnywhere(grants: Grant[], permission: string): boolean {
  return grants.some((g) => g.permissions.includes(permission));
}
