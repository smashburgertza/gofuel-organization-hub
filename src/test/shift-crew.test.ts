import { describe, expect, it } from "vitest";
import { canViewShiftCrew, crewMemberFilter } from "@/lib/shift-crew";

describe("shift crew review", () => {
  it("requires a station permission that can read shift assignments", () => {
    for (const permission of ["operations.view", "sales.view", "cash.view", "assurance.view"]) {
      expect(canViewShiftCrew((candidate) => candidate === permission)).toBe(true);
    }
    expect(canViewShiftCrew((permission) => permission === "users.manage")).toBe(false);
  });

  it("accepts a linked member ID and leaves names and invalid filters out of the query", () => {
    const member = "13ac71c8-2aa1-4412-baeb-be75cadad8d3";
    expect(crewMemberFilter(member)).toBe(member);
    expect(crewMemberFilter("Asha Rashid")).toBeUndefined();
    expect(crewMemberFilter([member])).toBeUndefined();
  });
});
