import { isMonth, recentMonths } from "@/lib/dates";
import type { Overview } from "@/lib/overview";

export function forecastReferenceMonth(requested: string | undefined, today: string): string {
  if (isMonth(requested) && requested < today.slice(0, 7)) return requested;
  return recentMonths(2, today)[1]!;
}

export function forecastBaseline(overview: Pick<Overview, "meta" | "pl">) {
  return overview.meta.journal_count > 0 ? { revenue: overview.pl.revenue, volume: overview.pl.litres_sold } : null;
}
