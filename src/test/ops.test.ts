import { describe, expect, it } from "vitest";

import { addDays, dayStartIso, DECIMAL, parsePoints, resolveRange, SIGNED_DECIMAL, validateRange } from "@/lib/ops";

describe("operations helpers", () => {
  it("moves dates across month, year and leap-day boundaries", () => {
    expect(addDays("2026-12-31", 1)).toBe("2027-01-01");
    expect(addDays("2028-03-01", -1)).toBe("2028-02-29");
    expect(addDays("2026-03-01", -1)).toBe("2026-02-28");
  });

  it("starts a business date at midnight in Dar es Salaam, three hours before UTC midnight", () => {
    expect(dayStartIso("2026-12-16", "Africa/Dar_es_Salaam")).toBe("2026-12-15T21:00:00.000Z");
    expect(dayStartIso("2027-01-01", "Africa/Dar_es_Salaam")).toBe("2026-12-31T21:00:00.000Z");
    expect(dayStartIso("2026-12-16", "UTC")).toBe("2026-12-16T00:00:00.000Z");
  });

  it("accepts only plain decimal text for quantities and money", () => {
    for (const ok of ["0", "1500.750", "99990"]) expect(DECIMAL.test(ok)).toBe(true);
    for (const bad of ["", "-5", "1,500", "1e3", "12.", ".5", "abc"]) expect(DECIMAL.test(bad)).toBe(false);
    expect(SIGNED_DECIMAL.test("-20.5")).toBe(true);
    expect(SIGNED_DECIMAL.test("--2")).toBe(false);
  });

  it("reads pasted calibration points without changing the numbers", () => {
    expect(parsePoints("height, volume\n100, 1000\n200\t2500\n150;1750.500")).toEqual({
      points: [{ height_mm: "100", volume_litres: "1000" }, { height_mm: "200", volume_litres: "2500" }, { height_mm: "150", volume_litres: "1750.500" }],
      error: null,
    });
    expect(parsePoints("100, 1000").error).toBe("Enter at least two points");
    expect(parsePoints("100, 1000\n200, abc").error).toContain("Line 2");
    expect(parsePoints("100, 1000\n-5, 20").error).toContain("Line 2");
  });

  it("keeps only valid dates from the address bar and defaults to the last seven days", () => {
    expect(validateRange({ from: "2026-12-01", to: "nonsense" })).toEqual({ from: "2026-12-01" });
    expect(resolveRange({ to: "2026-12-16" })).toEqual({ from: "2026-12-10", to: "2026-12-16" });
    expect(resolveRange({ from: "2026-12-20", to: "2026-12-16" })).toEqual({ from: "2026-12-10", to: "2026-12-16" });
  });
});
