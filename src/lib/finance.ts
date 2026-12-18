// Phase 3 accounting data access. Every amount arrives from the database as exact decimal text;
// nothing here adds, subtracts or compares money.
import { businessToday } from "@/lib/dates";
import { rpc, type Dec, type RangeSearch } from "@/lib/ops";

export type Tone = "success" | "warning" | "neutral" | "danger" | "gold";

export const POSTING_STATUS: Record<string, { label: string; tone: Tone }> = {
  awaiting_accounting: { label: "Awaiting posting", tone: "warning" },
  posted: { label: "Posted", tone: "success" },
  reversed: { label: "Posting reversed", tone: "danger" },
  superseded: { label: "Replaced by a newer version", tone: "neutral" },
};

export const POSTING_EVENT: Record<string, string> = {
  fuel_sales: "Fuel sales", cash_custody: "Cash custody", non_sale_dispensing: "Fuel dispensed without a sale", fuel_delivery: "Fuel delivery",
  stock_adjustment: "Stock adjustment", stock_opening_balance: "Opening stock", stock_transfer: "Stock transfer",
};

export const JOURNAL_SOURCE: Record<string, string> = {
  manual: "Manual journal", operational_event: "Operational record", reversal: "Reversal",
  expense: "Expense", cash_transfer: "Movement of money", party_document: "Customer or supplier document", difference_writeoff: "Write-off", year_end_close: "Year-end closing entry",
};

export const ACCOUNT_TYPE: Record<string, string> = {
  asset: "Asset", liability: "Liability", equity: "Equity", revenue: "Revenue", cost_of_sales: "Cost of sales", expense: "Expense",
};

export const PL_SECTION: Record<string, string> = {
  revenue: "Revenue", other_income: "Other income", cost_of_sales: "Cost of sales", operating_expense: "Operating expenses",
  other_expense: "Other expenses", financing_expense: "Financing expenses", income_tax: "Income tax",
};
export const SECTIONS_FOR_TYPE: Record<string, string[]> = {
  revenue: ["revenue", "other_income"], cost_of_sales: ["cost_of_sales"], expense: ["operating_expense", "other_expense", "financing_expense", "income_tax"],
};

export const COST_KIND: Record<string, string> = {
  opening: "Opening value", purchase: "Delivery", sale: "Sale", internal_use: "Internal use", loss: "Approved loss", gain: "Approved gain",
  transfer_out: "Transfer out", transfer_in: "Transfer in", reversal: "Reversal",
};

export interface QueueRow {
  id: string; event_type: string; business_date: string; status: string; source_type: string; source_id: string;
  station_id: string; station_name: string; legal_entity_name: string; currency: string;
  block: { code: string; message: string } | null; needs_value: boolean; can_post: boolean; can_reverse: boolean;
  litres: Dec | null; amount: Dec | null; declared: Dec | null; difference: Dec | null; detail: string | null;
  journal_entry_id: string | null; entry_number: number | null; posted_at: string | null; posted_by: string | null; posting_note: string | null;
  reversal_entry_number: number | null; reversed_at: string | null; reversal_reason: string | null; superseded_reason: string | null;
}
export interface Queue { counts: Record<string, number>; rows: QueueRow[] }

export interface SetupMapping { role: string; label: string; product_id: string | null; product_name: string | null; account_id: string | null; account_code: string | null; account_name: string | null; usable: boolean }
export interface Setup {
  legal_entity_id: string; currency: string; can_configure: boolean;
  settings: { costing_method: string; sales_tax_policy: string; sales_tax_rate_pct: Dec | null; operational_posting_from: string | null; mappings_confirmed_at: string | null; mappings_confirmed_by: string | null; posted_count: number };
  mappings: SetupMapping[];
  accounts: { id: string; code: string; name: string; account_type: string }[];
}

export interface JournalRow { id: string; entry_number: number; entry_date: string; description: string; source_type: string; total_amount: Dec; currency: string; posted_at: string; posted_by: string | null; legal_entity_name: string; is_reversal: boolean; is_reversed: boolean }
export interface JournalLine { line_no: number; account_code: string; account_name: string; station_name: string | null; product_name: string | null; quantity: Dec | null; debit: Dec; credit: Dec; memo: string | null }
export interface JournalDetail {
  id: string; entry_number: number; entry_date: string; description: string; source_type: string; source_id: string; reason: string | null; total_amount: Dec; currency: string;
  posted_at: string; posted_by: string | null; legal_entity_name: string; period: { name: string; status: string } | null;
  reverses: { id: string; entry_number: number } | null; reversed_by: { id: string; entry_number: number } | null;
  event: { id: string; event_type: string; business_date: string; station_name: string; status: string } | null;
  complete: boolean; can_reverse: boolean; lines: JournalLine[];
}

export interface TrialBalance {
  currency: string; from: string; to: string; whole_books: boolean;
  rows: { code: string; name: string; account_type: string; opening: Dec; debit: Dec; credit: Dec; closing: Dec }[];
  totals: { debit: Dec; credit: Dec; closing_debit: Dec; closing_credit: Dec; difference: Dec; balanced: boolean };
}
export interface AccountStatement {
  currency: string; code: string; name: string | null; opening: Dec; debit: Dec; credit: Dec; closing: Dec; count: number;
  rows: { entry_date: string; entry_number: number; journal_entry_id: string; description: string; memo: string | null; station_name: string | null; debit: Dec; credit: Dec; balance: Dec }[];
}
export interface ProfitAndLoss {
  currency: string; from: string; to: string; whole_books: boolean; income_tax_recorded: boolean;
  comparison: { from: string; to: string; basis: string };
  sections: { section: string; label: string; amount: Dec; previous: Dec; accounts: { code: string; name: string; amount: Dec; previous: Dec }[] }[];
  totals: { gross_profit: Dec; operating_profit: Dec; profit_before_tax: Dec; net_profit: Dec; gross_margin_pct: Dec | null };
  previous: { gross_profit: Dec; operating_profit: Dec; profit_before_tax: Dec; net_profit: Dec };
}
export interface BalanceSheet {
  currency: string; as_of: string; result_to_date: Dec;
  groups: { account_type: string; label: string; total: Dec; accounts: { code: string; name: string; subtype: string; amount: Dec }[] }[];
  totals: { assets: Dec; liabilities: Dec; equity: Dec; equity_and_result: Dec; liabilities_and_equity: Dec; difference: Dec; balanced: boolean };
}
export interface Valuation {
  currency: string; total_value: Dec; ledger_inventory: Dec;
  rows: { station_id: string; station_name: string; product_id: string; product_name: string; quantity: Dec | null; value: Dec | null; average_cost: Dec | null; book_litres: Dec | null; difference_litres: Dec | null; last_movement_date: string | null; unposted: number }[];
}
export interface CostMovement { id: string; movement_date: string; kind: string; quantity: Dec; value: Dec; unit_cost: Dec | null; quantity_after: Dec; value_after: Dec; average_after: Dec | null; entry_number: number; journal_entry_id: string }
export interface PeriodRow { id: string; name: string; start_date: string; end_date: string; status: string; closed_at: string | null; closed_by: string | null; journal_count: number; unposted: number }
export interface ChartRow { id: string; code: string; name: string; account_type: string; subtype: string; pl_section: string | null; normal_balance: string; is_active: boolean; line_count: number; balance: Dec; used_for: string | null }

/** Scope arguments shared by every finance read: the legal entity or the station chosen in the top bar. */
export function scopeArgs(entityId: string | null, stationId: string | null): Record<string, string> {
  return { ...(entityId && !stationId ? { _entity: entityId } : {}), ...(stationId ? { _station: stationId } : {}) };
}

/** Month to date unless the address names a range. */
export function monthToDate(search: RangeSearch, timeZone?: string): { from: string; to: string } {
  const to = search.to ?? businessToday(new Date(), timeZone);
  const from = search.from && search.from <= to ? search.from : `${to.slice(0, 7)}-01`;
  return { from, to };
}

export const journalDetailQuery = (orgId: string, id: string | null) => ({
  queryKey: ["ops", "fin", "journal", orgId, id] as const,
  enabled: !!id,
  queryFn: () => rpc<JournalDetail>("journal_detail", { _org: orgId, _journal: id }),
});
