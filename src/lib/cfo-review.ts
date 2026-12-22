import { isNegative } from "@/lib/format";
import type { Overview } from "@/lib/overview";

type ReviewInput = {
  scope: Pick<Overview["scope"], "includes_unallocated">;
  meta: Pick<Overview["meta"], "journal_count" | "status">;
  pl: Pick<Overview["pl"], "operating_profit" | "income_tax_recorded">;
  change: Pick<Overview["change"], "revenue_pct">;
};

export function cfoReviewItems(overview: ReviewInput): string[] {
  if (overview.meta.journal_count === 0) return ["No posted journals in the selected period."];

  const items: string[] = [];
  if (overview.meta.status === "provisional") items.push("The selected period is still open.");
  if (isNegative(overview.pl.operating_profit)) items.push("The ledger shows an operating loss for this period.");
  if (isNegative(overview.change.revenue_pct)) items.push("Revenue fell compared with the period shown above.");
  if (overview.scope.includes_unallocated && !overview.pl.income_tax_recorded) {
    items.push("Income tax has yet to be recorded for this period.");
  }
  return items;
}
