import { queryOptions } from "@tanstack/react-query";

import { supabase } from "@/integrations/supabase/client";
import { businessToday, isMonth } from "@/lib/dates";

/** Exact decimal text from the database, e.g. "2438382710.00". Never do arithmetic on it in the browser. */
export type Decimal = string;

export type ComparisonBasis = "previous_calendar_month" | "previous_month_to_date" | "previous_equal_length";

export interface StationFigures {
  revenue: Decimal;
  cost_of_sales: Decimal;
  gross_profit: Decimal;
  operating_expenses: Decimal;
  operating_profit: Decimal;
  operating_margin_pct: Decimal | null;
  litres: Decimal;
}

export interface Overview {
  scope: {
    from: string; to: string; entity_id: string | null; station_id: string | null;
    organization_wide: boolean; includes_unallocated: boolean; currency: string; legal_entity_count: number;
  };
  comparison: { from: string; to: string; basis: ComparisonBasis };
  pl: {
    revenue: Decimal; cost_of_sales: Decimal; gross_profit: Decimal; operating_expenses: Decimal; operating_profit: Decimal;
    other_income: Decimal; other_expenses: Decimal; financing_expenses: Decimal; profit_before_tax: Decimal;
    income_tax_expense: Decimal; net_profit_after_tax: Decimal; income_tax_recorded: boolean;
    gross_margin_pct: Decimal | null; litres_sold: Decimal; fuel_margin_per_litre: Decimal | null;
  };
  previous: { revenue: Decimal; gross_profit: Decimal; operating_profit: Decimal; profit_before_tax: Decimal; net_profit_after_tax: Decimal };
  change: {
    revenue_pct: Decimal | null; gross_profit_pct: Decimal | null; operating_profit_pct: Decimal | null;
    profit_before_tax_pct: Decimal | null; net_profit_after_tax_pct: Decimal | null;
  };
  balances: {
    cash: Decimal; bank: Decimal; cash_and_bank: Decimal; inventory: Decimal; receivables: Decimal; payables: Decimal;
    total_assets: Decimal; total_liabilities: Decimal;
  };
  monthly: { month: string; from: string; to: string; partial: boolean; revenue: Decimal; gross_profit: Decimal; operating_profit: Decimal; profit_before_tax: Decimal }[];
  stations: (StationFigures & { id: string | null; code: string | null; name: string; unallocated: boolean })[];
  station_total: StationFigures & { station_count: number };
  products: { id: string; name: string; revenue: Decimal; litres: Decimal; revenue_share_pct: Decimal | null }[];
  expenses: { code: string; name: string; section: string; amount: Decimal }[];
  daily: { day: string; revenue: Decimal }[];
  meta: { last_posted_at: string | null; journal_count: number; status: "provisional" | "finalized" };
}

/** Every figure, ratio, percentage change and total is calculated by the database for the caller's permitted scope. */
export const overviewQuery = (orgId: string, from: string, to: string, entityId: string | null, stationId: string | null) =>
  queryOptions({
    queryKey: ["overview", orgId, from, to, entityId, stationId] as const,
    queryFn: async (): Promise<Overview> => {
      const { data, error } = await supabase.rpc("dashboard_overview", {
        _org: orgId, _from: from, _to: to,
        ...(entityId && !stationId ? { _entity: entityId } : {}),
        ...(stationId ? { _station: stationId } : {}),
      });
      if (error) throw error;
      return data as unknown as Overview;
    },
  });

export const BASIS_LABEL: Record<ComparisonBasis, string> = {
  previous_calendar_month: "previous calendar month",
  previous_month_to_date: "same days of the previous month",
  previous_equal_length: "previous period of equal length",
};

/** Which bottom-line figure may be shown for this scope, and how it must be labelled. */
export function headline(o: Overview): { label: string; value: Decimal; change: Decimal | null; note: string } {
  if (!o.scope.includes_unallocated) {
    return { label: "Station operating profit", value: o.pl.operating_profit, change: o.change.operating_profit_pct, note: "Head-office items (financing, tax, unallocated costs) are not part of a station view" };
  }
  if (o.pl.income_tax_recorded) {
    return { label: "Net profit after tax", value: o.pl.net_profit_after_tax, change: o.change.net_profit_after_tax_pct, note: "After income tax recorded in the ledger" };
  }
  return { label: "Profit before tax", value: o.pl.profit_before_tax, change: o.change.profit_before_tax_pct, note: "No income tax has been recorded for this period" };
}

export function validateMonthSearch(search: Record<string, unknown>): { month?: string } {
  const month = search["month"];
  return isMonth(month) ? { month } : {};
}

export function currentMonth(timeZone?: string): string {
  return businessToday(new Date(), timeZone).slice(0, 7);
}
