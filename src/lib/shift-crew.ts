const SHIFT_VIEW_PERMISSIONS = ["operations.view", "sales.view", "cash.view", "assurance.view"];

export function canViewShiftCrew(canAnywhere: (permission: string) => boolean): boolean {
  return SHIFT_VIEW_PERMISSIONS.some((permission) => canAnywhere(permission));
}

export function crewMemberFilter(value: unknown): string | undefined {
  // Stored assignment links use organization member IDs, never display names.
  return typeof value === "string" && /^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$/i.test(value) ? value : undefined;
}
