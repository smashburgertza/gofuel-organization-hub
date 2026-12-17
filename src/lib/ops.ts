// Fuel operations data access. Every figure arrives from the database as exact decimal text;
// nothing here adds, subtracts or multiplies litres or money.
import type { SupabaseClient } from "@supabase/supabase-js";

import { supabase } from "@/integrations/supabase/client";
import { businessToday, isIsoDate } from "@/lib/dates";

/** The same client, without generated row types: operations rows are read with numeric columns cast to text. */
export const db = supabase as unknown as SupabaseClient;

export type Dec = string;

export async function rpc<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await db.rpc(fn, args);
  if (error) throw new Error(error.message);
  return data as T;
}

export async function list<T>(query: PromiseLike<{ data: unknown; error: { message: string } | null }>): Promise<T[]> {
  const { data, error } = await query;
  if (error) throw new Error(error.message);
  return (data ?? []) as T[];
}

/** One key per attempt of an action; a retry with the same key never creates a second record. */
export function newKey(): string {
  return crypto.randomUUID();
}

export function addDays(isoDate: string, days: number): string {
  const [y, m, d] = isoDate.split("-").map(Number);
  const t = new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, (d ?? 1) + days));
  return t.toISOString().slice(0, 10);
}

export interface RangeSearch { from?: string; to?: string }
export function validateRange(s: Record<string, unknown>): RangeSearch {
  const from = s["from"];
  const to = s["to"];
  return { ...(isIsoDate(from) ? { from } : {}), ...(isIsoDate(to) ? { to } : {}) };
}
export function resolveRange(search: RangeSearch, days = 7): { from: string; to: string } {
  const to = search.to ?? businessToday();
  const from = search.from && search.from <= to ? search.from : addDays(to, -(days - 1));
  return { from, to };
}

export const DECIMAL = /^\d+(\.\d+)?$/;
export const SIGNED_DECIMAL = /^-?\d+(\.\d+)?$/;

export function toIso(local: string): string | null {
  if (!local) return null;
  const d = new Date(local);
  return Number.isNaN(d.getTime()) ? null : d.toISOString();
}
export function nowLocal(): string {
  const d = new Date();
  const p = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
}

export const SHIFT_STATUS: Record<string, { label: string; tone: "success" | "warning" | "neutral" | "danger" | "gold" }> = {
  draft: { label: "Draft on this device", tone: "neutral" },
  open: { label: "Open", tone: "gold" },
  closing: { label: "Closing", tone: "gold" },
  submitted: { label: "Submitted", tone: "warning" },
  under_review: { label: "Under review", tone: "warning" },
  correction_requested: { label: "Correction requested", tone: "danger" },
  approved: { label: "Approved", tone: "success" },
  locked: { label: "Locked", tone: "success" },
};

export const RECON_STATUS: Record<string, { label: string; tone: "success" | "warning" | "neutral" | "danger" | "gold" }> = {
  reconciled: { label: "Reconciled", tone: "success" },
  reconciled_with_approved_adjustment: { label: "Reconciled with approved adjustment", tone: "success" },
  pending_verification: { label: "Awaiting independent verification", tone: "warning" },
  unresolved_discrepancy: { label: "Unresolved discrepancy", tone: "danger" },
  critical_exception: { label: "Critical exception", tone: "danger" },
  unavailable: { label: "Unavailable", tone: "neutral" },
};

export const VERIFICATION: Record<string, string> = {
  manager_reported: "Manager reported",
  evidence_attached: "Evidence attached",
  independently_verified: "Independently verified",
  hardware_sourced: "Hardware sourced",
  awaiting_verification: "Awaiting verification",
  inconsistent: "Inconsistent",
  unavailable: "Unavailable",
};

export const SOURCE_LABEL: Record<string, string> = {
  meter_sales: "Meter sales (expected)",
  tender_allocation: "Sales by payment type",
  cash: "Cash on hand",
  fiscal: "Fiscal total",
  settlement: "Bank and mobile money",
  fuel_stock: "Fuel stock",
};

export const MONEY_CATEGORY: Record<string, string> = {
  sale_cash: "Cash sales",
  sale_mobile_money: "Mobile money sales",
  sale_card: "Card sales",
  sale_bank_transfer: "Bank transfer sales",
  sale_credit: "Credit sales",
  sale_other: "Other approved sales",
  sale_discount: "Approved discount",
  debtor_collection_cash: "Debt collected in cash",
  prepayment_cash: "Customer prepayment in cash",
  cash_transfer_in: "Cash received from head office or another till",
  cash_expense: "Cash expense",
  cash_deposit: "Cash deposited at the bank",
  cash_transfer_out: "Cash sent to head office or another till",
  cash_refund: "Cash refund",
  debtor_collection_electronic: "Debt collected electronically",
  prepayment_electronic: "Customer prepayment paid electronically",
};

export const MOVEMENT_TYPE: Record<string, string> = {
  opening_balance: "Opening stock",
  delivery: "Delivery",
  dispensing: "Dispensed",
  return_to_tank: "Returned to tank",
  transfer_out: "Transfer out",
  transfer_in: "Transfer in",
  adjustment: "Approved adjustment",
  reversal: "Reversal",
};

export const NON_SALE_KIND: Record<string, string> = {
  test_returned: "Test, returned to tank",
  test_not_returned: "Test, not returned",
  internal_use: "Internal use",
  other_authorized: "Other authorized",
};

export const CASE_TYPE: Record<string, string> = {
  sales_gap: "Sales allocation gap",
  cash_variance: "Cash variance",
  fuel_variance: "Fuel variance",
  fiscal_mismatch: "Fiscal total differs",
  delivery_variance: "Delivery differs from declaration",
  delivery_unverified: "Delivery measurement not verified",
  transfer_mismatch: "Transfer mismatch",
  negative_book_stock: "Book stock below zero",
  tank_over_safe_capacity: "Tank above safe capacity",
  safety_escalation: "Safety escalation",
  late_report: "Late report",
};

export const EVENT_TYPE: Record<string, string> = {
  opening: "Opening reading", rollover: "Rollover", reset: "Reset", replacement: "Meter replacement", calibration: "Calibration",
};

// ---------- shapes returned by the database functions ----------
export interface OverviewTank {
  id: string; station_id: string; station_code: string; station_name: string; code: string; name: string;
  product_id: string; product_code: string; product_name: string;
  capacity_litres: Dec; safe_capacity_litres: Dec; min_reserve_litres: Dec; measurement_method: string; status: string;
  book_litres: Dec; has_movements: boolean; below_reserve: boolean; ullage_litres: Dec;
  last_physical: { volume_litres: Dec; taken_at: string; kind: string; provenance: string; method: string } | null;
  last_variance: { variance: Dec; status: string; business_date: string } | null;
  chart: { id: string; version: number; points: number } | null; draft_charts: number; nozzles: string[];
}
export interface OverviewNozzle {
  id: string; station_id: string; station_code: string; pump_id: string; pump_code: string; code: string;
  product_id: string; product_code: string; product_name: string; meter_identifier: string | null; meter_decimals: number;
  rollover_modulus: Dec | null; status: string;
  current_reading: Dec | null; reading_source: string | null; reading_at: string | null;
  price: { id: string; price_per_litre: Dec; effective_from: string; compliance_status: string } | null;
  tanks: { tank_id: string; code: string; allocation_pct: Dec }[]; open_shift_id: string | null;
}
export interface FuelOverview {
  tanks: OverviewTank[]; nozzles: OverviewNozzle[];
  products: { product_id: string; product_code: string; product_name: string; tank_count: number; book_litres: Dec; capacity_litres: Dec; safe_capacity_litres: Dec }[];
  in_transit: { product_code: string; product_name: string; litres: Dec; transfers: number }[];
  valuation: string;
}

export interface OpsDashboard {
  scope: { from: string; to: string; station_count: number };
  totals: {
    gross_litres: Dec; non_sale_litres: Dec; saleable_litres: Dec; expected_sales: Dec; declared_sales: Dec; sales_gap: Dec;
    cash_variance: Dec; fuel_variance_litres: Dec; reports_in_figures: number; last_submitted_at: string | null;
  };
  shifts: { total: number; open: number; correction_requested: number; submitted: number; approved: number; late: number; needs_rereconciliation: number };
  statuses: Record<string, number>;
  cases: { open: number; critical: number; overdue: number };
  awaiting_accounting: number;
  tenders: Record<string, Dec>;
  fiscal: { reports_with_fiscal: number; reports_without_fiscal: number; fiscal_total: Dec | null; expected_for_those: Dec | null; gap: Dec | null };
  products: { product_id: string; code: string; name: string; gross_litres: Dec; saleable_litres: Dec; non_sale_litres: Dec; expected_sales: Dec }[];
  nozzles: { nozzle_id: string; code: string; pump_code: string; product_code: string; station_code: string; gross_litres: Dec; saleable_litres: Dec; expected_sales: Dec; reports: number }[];
  stations: {
    station_id: string; code: string; name: string; saleable_litres: Dec; expected_sales: Dec; declared_sales: Dec; sales_gap: Dec; cash_variance: Dec;
    fuel_variance_litres: Dec; reports: number; last_submitted_at: string | null; open_shifts: number; awaiting_review: number; open_cases: number;
  }[];
  daily: { date: string; saleable_litres: Dec; expected_sales: Dec; reports: number }[];
  basis: string;
}

export interface CalcSegment {
  from_reading: Dec; to_reading: Dec; from_at: string; to_at: string; to_kind: string; meter_event: string | null;
  gross_litres: Dec; non_sale_litres: Dec; saleable_litres: Dec; price: Dec; value: Dec;
}
export interface CalcResult {
  source: string; tank_id?: string; verification: string; status: string; unit: string;
  expected: Dec | null; actual: Dec | null; variance: Dec | null; tolerance: Dec | null; denominator: Dec | null; variance_pct: Dec | null; note: string;
}
export interface ShiftCalc {
  ok: boolean; problem?: string; formula_version: string;
  nozzles: { nozzle_id: string; code: string; pump_code: string; product_code: string; gross_litres: Dec; non_sale_litres: Dec; saleable_litres: Dec; expected_sales: Dec; segments: CalcSegment[] }[];
  products: { product_id: string; code: string; name: string; gross_litres: Dec; non_sale_litres: Dec; saleable_litres: Dec; expected_sales: Dec }[];
  tanks: {
    tank_id: string; code: string; opening_book: Dec; received: Dec; transfer_in: Dec; transfer_out: Dec; adjustments: Dec; other_movements: Dec;
    gross_dispensed: Dec; returned_to_tank: Dec; expected_book: Dec; physical: Dec; variance: Dec; tolerance: Dec; variance_pct: Dec | null; status: string; above_safe_capacity: boolean;
  }[];
  money: Record<string, Dec | null>;
  totals: Record<string, Dec>;
  results: CalcResult[];
  overall_status: string; has_discrepancy: boolean;
}

export const fuelOverviewQuery = (orgId: string, entityId: string | null, stationId: string | null) => ({
  queryKey: ["ops", "fuel-overview", orgId, entityId, stationId] as const,
  queryFn: () => rpc<FuelOverview>("fuel_overview", { _org: orgId, ...(entityId && !stationId ? { _entity: entityId } : {}), ...(stationId ? { _station: stationId } : {}) }),
});

export const opsDashboardQuery = (orgId: string, from: string, to: string, entityId: string | null, stationId: string | null) => ({
  queryKey: ["ops", "dashboard", orgId, from, to, entityId, stationId] as const,
  queryFn: () => rpc<OpsDashboard>("ops_dashboard", { _org: orgId, _from: from, _to: to, ...(entityId && !stationId ? { _entity: entityId } : {}), ...(stationId ? { _station: stationId } : {}) }),
});

/** The instant a business date starts in the organization's time zone, for filtering timestamps by date. */
export function dayStartIso(isoDate: string, timeZone: string): string {
  const utc = new Date(`${isoDate}T00:00:00Z`);
  const parts = new Intl.DateTimeFormat("en-CA", { timeZone, hourCycle: "h23", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit" }).formatToParts(utc);
  const get = (t: string) => Number(parts.find((p) => p.type === t)?.value ?? 0);
  const shown = Date.UTC(get("year"), get("month") - 1, get("day"), get("hour"), get("minute"));
  return new Date(utc.getTime() - (shown - utc.getTime())).toISOString();
}

/** Reads pasted rows of "height, volume". Only splits text; the database checks the numbers and their order. */
export function parsePoints(text: string): { points: { height_mm: string; volume_litres: string }[]; error: string | null } {
  const points: { height_mm: string; volume_litres: string }[] = [];
  const lines = text.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  for (const [i, line] of lines.entries()) {
    const parts = line.split(/[\s,;\t]+/).filter(Boolean);
    if (parts.length !== 2 || !DECIMAL.test(parts[0] ?? "") || !DECIMAL.test(parts[1] ?? "")) {
      if (i === 0 && parts.length === 2) continue; // a heading row
      return { points: [], error: `Line ${i + 1} is not "height, volume": ${line}` };
    }
    points.push({ height_mm: parts[0] ?? "", volume_litres: parts[1] ?? "" });
  }
  return { points, error: points.length < 2 ? "Enter at least two points" : null };
}

