import { queryOptions } from "@tanstack/react-query";

import { supabase } from "@/integrations/supabase/client";
import { businessToday, isMonth } from "@/lib/dates";

export interface Overview {
  scope: { from: string; to: string; station_id: string | null; organization_wide: boolean; previous_from: string; previous_to: string };
  kpis: { revenue: number; cost_of_sales: number; operating_expenses: number; financing_expenses: number; litres_sold: number };
  previous: { revenue: number; cost_of_sales: number; expenses: number };
  balances: { cash: number; bank: number; inventory: number; receivables: number; payables: number; total_assets: number; total_liabilities: number };
  monthly: { month: string; revenue: number; gross_profit: number; net_profit: number }[];
  stations: { id: string; code: string; name: string; revenue: number; cost_of_sales: number; expenses: number; litres: number }[];
  products: { id: string; name: string; revenue: number; litres: number }[];
  expenses: { code: string; name: string; amount: number }[];
  daily: { day: string; revenue: number }[];
  meta: { last_posted_at: string | null; journal_count: number; status: "provisional" | "finalized" };
}

/** All figures come from the database function, which sums posted journal lines. */
export const overviewQuery = (orgId: string, from: string, to: string, stationId: string | null) =>
  queryOptions({
    queryKey: ["overview", orgId, from, to, stationId] as const,
    queryFn: async (): Promise<Overview> => {
      const { data, error } = await supabase.rpc("dashboard_overview", {
        _org: orgId, _from: from, _to: to, ...(stationId ? { _station: stationId } : {}),
      });
      if (error) throw error;
      return data as unknown as Overview;
    },
  });

export function derive(o: Overview) {
  const grossProfit = o.kpis.revenue - o.kpis.cost_of_sales;
  const operatingProfit = grossProfit - o.kpis.operating_expenses;
  const netProfit = operatingProfit - o.kpis.financing_expenses;
  const previousNetProfit = o.previous.revenue - o.previous.cost_of_sales - o.previous.expenses;
  const previousGrossProfit = o.previous.revenue - o.previous.cost_of_sales;
  const marginPerLitre = o.kpis.litres_sold > 0 ? grossProfit / o.kpis.litres_sold : null;
  return { grossProfit, operatingProfit, netProfit, previousNetProfit, previousGrossProfit, marginPerLitre };
}

export function validateMonthSearch(search: Record<string, unknown>): { month?: string } {
  const month = search["month"];
  return isMonth(month) ? { month } : {};
}

export function currentMonth(): string {
  return businessToday().slice(0, 7);
}
