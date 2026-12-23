import { describe, expect, it } from "vitest";
import { homeActions, homeProfile } from "@/lib/home";
import type { Grant } from "@/lib/access";
import { NAV } from "@/lib/nav";

const grant = (roleKey: string): Grant => ({
  id: roleKey, roleKey, roleName: roleKey, legalEntityId: null, stationId: null, permissions: [],
});

describe("role-specific home", () => {
  it("recognizes seeded roles and picks a deterministic profile for multiple grants", () => {
    expect(homeProfile([grant("organization_owner")])).toBe("owner");
    expect(homeProfile([grant("station_manager")])).toBe("manager");
    expect(homeProfile([grant("pump_attendant")])).toBe("attendant");
    expect(homeProfile([grant("accountant")])).toBe("accountant");
    expect(homeProfile([grant("regional_manager"), grant("director")])).toBe("owner");
    expect(homeProfile([grant("viewer")])).toBe("member");
    expect(homeProfile([])).toBe("member");
  });
  it("never exposes shortcuts without the existing permission", () => {
    const allowed = new Set(["operations.view", "operations.create"]);
    const list = homeActions("attendant", (p) => allowed.has(p));
    expect(list.map((a) => a.to)).toEqual(["/operations/open-shift", "/operations/close-shift", "/operations/pump-readings"]);
    expect(homeActions("owner", () => false)).toEqual([]);
  });
  it("links only to live registered destinations", () => {
    const live = new Set(NAV.flatMap((section) => section.items.map((item) => item.live)));
    for (const profile of ["owner", "manager", "attendant", "accountant", "member"] as const) {
      for (const a of homeActions(profile, () => true)) expect(live.has(a.to), a.to).toBe(true);
    }
  });
});
