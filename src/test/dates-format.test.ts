import { describe, expect, it } from "vitest";

import { businessToday, monthRange, recentMonths } from "@/lib/dates";
import { derive, type Overview } from "@/lib/overview";
import { pctChange } from "@/lib/format";

describe("business dates (Africa/Dar_es_Salaam)", () => {
  it("uses the Tanzanian date, three hours ahead of UTC", () => {
    expect(businessToday(new Date("2026-12-16T21:30:00Z"))).toBe("2026-12-17");
    expect(businessToday(new Date("2026-12-16T20:59:00Z"))).toBe("2026-12-16");
  });

  it("a finished month covers its first to last day", () => {
    expect(monthRange("2026-02", "2026-12-17")).toEqual({ from: "2026-02-01", to: "2026-02-28" });
  });

  it("the current month stops at today", () => {
    expect(monthRange("2026-12", "2026-12-17")).toEqual({ from: "2026-12-01", to: "2026-12-17" });
  });

  it("lists months back across a year boundary", () => {
    expect(recentMonths(3, "2026-01-15")).toEqual(["2026-01", "2025-12", "2025-11"]);
  });
});

describe("profit lines", () => {
  const overview = {
    kpis: { revenue: 1000, cost_of_sales: 900, operating_expenses: 60, financing_expenses: 10, litres_sold: 50 },
    previous: { revenue: 800, cost_of_sales: 700, expenses: 80 },
  } as Overview;

  it("gross = revenue - cost of sales; operating = gross - operating expenses; net = operating - financing", () => {
    const d = derive(overview);
    expect(d.grossProfit).toBe(100);
    expect(d.operatingProfit).toBe(40);
    expect(d.netProfit).toBe(30);
    expect(d.previousNetProfit).toBe(20);
    expect(d.marginPerLitre).toBe(2);
  });

  it("gives no percentage change when there is no earlier figure", () => {
    expect(pctChange(100, 0)).toBeNull();
    expect(pctChange(30, 20)).toBe(50);
  });
});
