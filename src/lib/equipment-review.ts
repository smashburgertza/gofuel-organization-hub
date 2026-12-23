import type { OverviewTank } from "@/lib/ops";

export const MAINTENANCE_EVENTS = ["reset", "replacement", "calibration"] as const;

export function tankCalibrationReview(tank: Pick<OverviewTank, "status" | "measurement_method" | "chart" | "draft_charts">): string | null {
  if (tank.status !== "active" || tank.measurement_method !== "manual_dip") return null;
  if (tank.chart === null) return "No approved dip chart";
  if (tank.draft_charts > 0) return "New chart awaiting approval";
  return null;
}
