import { describe, expect, it } from "vitest";

import { hasPermission, hasPermissionAnywhere, type Grant } from "@/lib/access";

const grant = (permissions: string[], legalEntityId: string | null = null, stationId: string | null = null): Grant => ({
  id: "g", roleKey: "r", roleName: "R", legalEntityId, stationId, permissions,
});

describe("permission scope", () => {
  it("an organization-wide role applies to every legal entity and station", () => {
    const grants = [grant(["stations.update"])];
    expect(hasPermission(grants, "stations.update")).toBe(true);
    expect(hasPermission(grants, "stations.update", { entityId: "e1", stationId: "s1" })).toBe(true);
  });

  it("a station manager cannot act on a station they are not assigned to", () => {
    const grants = [grant(["operations.submit"], null, "s1")];
    expect(hasPermission(grants, "operations.submit", { stationId: "s1" })).toBe(true);
    expect(hasPermission(grants, "operations.submit", { stationId: "s2" })).toBe(false);
    expect(hasPermission(grants, "operations.submit")).toBe(false);
  });

  it("a legal-entity role covers that entity only", () => {
    const grants = [grant(["ledger.post"], "e1")];
    expect(hasPermission(grants, "ledger.post", { entityId: "e1", stationId: "s9" })).toBe(true);
    expect(hasPermission(grants, "ledger.post", { entityId: "e2" })).toBe(false);
  });

  it("a permission the role does not include is refused at every scope", () => {
    const grants = [grant(["ledger.view"])];
    expect(hasPermission(grants, "ledger.post")).toBe(false);
    expect(hasPermissionAnywhere(grants, "ledger.post")).toBe(false);
    expect(hasPermissionAnywhere([grant(["ledger.post"], null, "s1")], "ledger.post")).toBe(true);
  });
});
