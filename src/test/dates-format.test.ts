import { describe, expect, it } from "vitest";

import { businessToday, isMonth, monthRange, recentMonths } from "@/lib/dates";
import { headline, type Overview } from "@/lib/overview";
import { chartValue, formatAmount, formatCompact, formatMoney, formatPct, formatQuantity, isNegative } from "@/lib/format";

describe("business dates", () => {
  it("uses the Dar es Salaam calendar day, not UTC", () => {
    expect(businessToday(new Date("2026-12-16T21:30:00Z"))).toBe("2026-12-17");
    expect(businessToday(new Date("2026-12-31T21:00:00Z"))).toBe("2027-01-01");
  });
  it("stops the current month at today and gives full past months", () => {
    expect(monthRange("2026-12", "2026-12-16")).toEqual({ from: "2026-12-01", to: "2026-12-16" });
    expect(monthRange("2026-11", "2026-12-16")).toEqual({ from: "2026-11-01", to: "2026-11-30" });
    expect(monthRange("2028-02", "2028-06-01")).toEqual({ from: "2028-02-01", to: "2028-02-29" });
    expect(monthRange("2027-02", "2027-06-01")).toEqual({ from: "2027-02-01", to: "2027-02-28" });
  });
  it("lists months backwards across a year boundary", () => {
    expect(recentMonths(3, "2027-01-05")).toEqual(["2027-01", "2026-12", "2026-11"]);
  });
  it("accepts only real months", () => {
    expect(isMonth("2026-13")).toBe(false);
    expect(isMonth("2026-07")).toBe(true);
  });
});

describe("display of exact amounts from the database", () => {
  it("keeps every digit of large amounts", () => {
    expect(formatMoney("2438382710.00")).toBe("TZS 2,438,382,710");
    expect(formatAmount("98765432109876543210.55")).toBe("98,765,432,109,876,543,210.55");
    expect(formatAmount("-1250.50")).toBe("-1,250.50");
    expect(formatAmount("0.00")).toBe("0");
  });
  it("abbreviates for reading without floating point", () => {
    expect(formatCompact("2438382710.00")).toBe("TZS 2.44B");
    expect(formatCompact("140100000.00")).toBe("TZS 140.1M");
    expect(formatCompact("-25499.00", "")).toBe("-25K");
    expect(formatCompact("9999.00", "")).toBe("9,999");
    expect(formatCompact(null)).toBe("—");
  });
  it("formats quantities and percentages as given", () => {
    expect(formatQuantity("812345.500")).toBe("812,345.5");
    expect(formatPct("4.7")).toBe("4.7%");
    expect(formatPct(null)).toBe("—");
  });
  it("detects negative results and gives chart geometry only", () => {
    expect(isNegative("-0.00")).toBe(false);
    expect(isNegative("-12.00")).toBe(true);
    expect(chartValue("1500.50")).toBe(1500.5);
    expect(chartValue(null)).toBe(0);
  });
});

describe("which bottom line may be shown", () => {
  const base = {
    scope: { includes_unallocated: true },
    pl: { operating_profit: "300.00", profit_before_tax: "250.00", net_profit_after_tax: "250.00", income_tax_recorded: false },
    change: { operating_profit_pct: "1.0", profit_before_tax_pct: "2.0", net_profit_after_tax_pct: "3.0" },
  };
  const make = (patch: { unallocated?: boolean; tax?: boolean }) => ({
    ...base,
    scope: { includes_unallocated: patch.unallocated ?? true },
    pl: { ...base.pl, income_tax_recorded: patch.tax ?? false, net_profit_after_tax: patch.tax ? "175.00" : "250.00" },
  }) as unknown as Overview;

  it("shows profit before tax when no income tax is recorded", () => {
    expect(headline(make({}))).toMatchObject({ label: "Profit before tax", value: "250.00", change: "2.0" });
  });
  it("shows net profit after tax only when income tax is recorded", () => {
    expect(headline(make({ tax: true }))).toMatchObject({ label: "Net profit after tax", value: "175.00", change: "3.0" });
  });
  it("shows operating profit for a single station", () => {
    expect(headline(make({ unallocated: false }))).toMatchObject({ label: "Station operating profit", value: "300.00", change: "1.0" });
  });
});
