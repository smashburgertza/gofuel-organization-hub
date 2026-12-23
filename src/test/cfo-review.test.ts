import { describe, expect, it } from "vitest";
import { cfoReviewItems } from "@/lib/cfo-review";

const overview = {
  scope: { includes_unallocated: true },
  meta: { journal_count: 4, status: "provisional" as const },
  pl: { operating_profit: "-0.01", income_tax_recorded: false },
  change: { revenue_pct: "-5.30" },
};

describe("CFO period review", () => {
  it("flags only the conditions supported by the posted figures and selected scope", () => {
    expect(cfoReviewItems(overview)).toEqual([
      "The selected period is still open.",
      "The ledger shows an operating loss for this period.",
      "Revenue fell compared with the period shown above.",
      "Income tax has yet to be recorded for this period.",
    ]);
    expect(cfoReviewItems({ ...overview, scope: { includes_unallocated: false } })).toHaveLength(3);
  });

  it("distinguishes missing journals and comparisons from negative performance", () => {
    expect(cfoReviewItems({ ...overview, meta: { ...overview.meta, journal_count: 0 } })).toEqual([
      "No posted journals in the selected period.",
    ]);
    expect(cfoReviewItems({
      ...overview,
      meta: { ...overview.meta, status: "finalized" },
      pl: { operating_profit: "0.00", income_tax_recorded: true },
      change: { revenue_pct: null },
    })).toEqual([]);
  });
});
