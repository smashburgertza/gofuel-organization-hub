import { describe, expect, it } from "vitest";
import { MAINTENANCE_EVENTS, tankCalibrationReview } from "@/lib/equipment-review";

describe("equipment maintenance review", () => {
  const tank = { status: "active", measurement_method: "manual_dip", chart: null, draft_charts: 0 };
  const chart = { id: "chart", version: 1, points: 12 };

  it("flags only active dip tanks whose charts require review", () => {
    expect(tankCalibrationReview(tank)).toBe("No approved dip chart");
    expect(tankCalibrationReview({ ...tank, chart, draft_charts: 1 })).toBe("New chart awaiting approval");
    expect(tankCalibrationReview({ ...tank, chart })).toBeNull();
    expect(tankCalibrationReview({ ...tank, status: "inactive" })).toBeNull();
    expect(tankCalibrationReview({ ...tank, measurement_method: "volume_entry" })).toBeNull();
  });

  it("keeps opening readings and meter rollovers out of maintenance review", () => {
    expect(MAINTENANCE_EVENTS).toEqual(["reset", "replacement", "calibration"]);
  });
});
