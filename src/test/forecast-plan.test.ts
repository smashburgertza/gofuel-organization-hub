import { describe, expect, it } from "vitest";
import { forecastBaseline, forecastReferenceMonth } from "@/lib/forecast-plan";
import type { Overview } from "@/lib/overview";

describe("forecast reference", () => {
  it("uses the last completed calendar month for current or future requests", () => {
    expect(forecastReferenceMonth(undefined, "2027-01-03")).toBe("2026-12");
    expect(forecastReferenceMonth("2027-01", "2027-01-31")).toBe("2026-12");
    expect(forecastReferenceMonth("2027-02", "2027-01-03")).toBe("2026-12");
    expect(forecastReferenceMonth("2026-09", "2027-01-03")).toBe("2026-09");
  });

  it("keeps database decimal text and distinguishes a missing ledger from a zero result", () => {
    const meta: Overview["meta"] = { journal_count: 3, status: "provisional", last_posted_at: null };
    const pl: Overview["pl"] = {
      revenue: "9007199254740993.25", litres_sold: "0.000", cost_of_sales: "0", gross_profit: "0",
      operating_expenses: "0", operating_profit: "0", other_income: "0", other_expenses: "0",
      financing_expenses: "0", profit_before_tax: "0", income_tax_expense: "0", net_profit_after_tax: "0",
      income_tax_recorded: false, gross_margin_pct: null, fuel_margin_per_litre: null,
    };
    expect(forecastBaseline({ meta, pl })).toEqual({ revenue: "9007199254740993.25", volume: "0.000" });
    expect(forecastBaseline({ meta: { ...meta, journal_count: 0 }, pl })).toBeNull();
  });
});
