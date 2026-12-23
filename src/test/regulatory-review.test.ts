import { describe, expect, it } from "vitest";
import { regulatoryWindow } from "@/lib/regulatory-review";

describe("recorded regulatory window", () => {
  const today = "2026-12-23";
  const started = "2026-12-01";

  it("keeps the end date inclusive and flags the 30-day boundary across a year change", () => {
    expect(regulatoryWindow(started, "2026-12-22", today)).toBe("ended");
    expect(regulatoryWindow(started, today, today)).toBe("ends_today");
    expect(regulatoryWindow(started, "2027-01-22", today)).toBe("ending");
    expect(regulatoryWindow(started, "2027-01-23", today)).toBe("current");
  });

  it("distinguishes records with no end date from upcoming schedules", () => {
    expect(regulatoryWindow(started, null, today)).toBe("no_end");
    expect(regulatoryWindow("2026-12-24", null, today)).toBe("scheduled");
  });
});
