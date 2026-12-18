// Phase 3 cash, bank, expenses, customers and suppliers. Every amount arrives from the database as exact decimal
// text; nothing here adds, subtracts or compares money.
import { rpc, type Dec } from "@/lib/ops";
import type { Tone } from "@/lib/finance";

export const DOC_STATUS: Record<string, { label: string; tone: Tone }> = {
  draft: { label: "Draft", tone: "neutral" },
  submitted: { label: "Waiting for approval", tone: "warning" },
  pending: { label: "Waiting for approval", tone: "warning" },
  approved: { label: "Approved, not posted", tone: "gold" },
  posted: { label: "Posted", tone: "success" },
  rejected: { label: "Rejected", tone: "danger" },
  reversed: { label: "Reversed", tone: "neutral" },
};

export const APPROVAL_SUBJECT: Record<string, string> = {
  expense: "Expenses", cash_transfer: "Movements of money", supplier_payment: "Payments to suppliers", difference_writeoff: "Write-offs of shortages and overs",
};

export const MONEY_SOURCE: Record<string, string> = {
  station_cash: "Cash held at the station", cash_in_transit: "Cash deposit on the way to the bank", mobile_money_clearing: "Mobile money receipts awaiting settlement",
  card_clearing: "Card receipts awaiting settlement", bank_transfer_clearing: "Bank transfer receipts awaiting confirmation", electronic_clearing: "Other electronic receipts awaiting confirmation",
};

export const PAID_FROM: Record<string, string> = {
  account: "Bank account or petty cash", station_cash: "Station cash, already in a posted station report", on_credit: "On credit, owed to a supplier",
};

export const WRITEOFF_KIND: Record<string, string> = { cash_shortage: "Cash shortage written off", stock_shortage: "Stock shortage written off", over: "Over written back" };
export const DOC_TYPE: Record<string, string> = { invoice: "Invoice", credit_note: "Credit note", payment: "Payment" };

export interface FinAccount { id: string; kind: "bank" | "petty_cash"; name: string; bank_name: string | null; account_number: string | null; station_id: string | null; station_name: string | null; is_active: boolean; account_code: string; balance: Dec }
export interface TaxCode { id: string; code: string; name: string; rate_pct: Dec; applies_to: string; is_active: boolean }
export interface FinSetup {
  currency: string; today: string; mapping_confirmed: boolean; can: Record<string, boolean>;
  accounts: { id: string; code: string; name: string; account_type: string; subtype: string }[];
  financial_accounts: FinAccount[]; tax_codes: TaxCode[]; stations: { id: string; name: string }[];
  approval_rules: { subject: string; second_approval_from: Dec | null }[];
}
export const finSetupQuery = (orgId: string, entityId: string | undefined) => ({
  queryKey: ["ops", "money", "setup", orgId, entityId] as const, enabled: !!entityId,
  queryFn: () => rpc<FinSetup>("fin_setup", { _org: orgId, _entity: entityId }),
});

export interface Approvable { is_mine: boolean; approvals: number; approvals_needed: number; i_approved?: boolean }

export interface CashOverview {
  currency: string; total_money: Dec; pending_transfers: number;
  accounts: { id: string; kind: string; name: string; bank_name: string | null; account_number: string | null; station_name: string | null; is_active: boolean; balance: Dec; unmatched_statement_lines: number; last_statement_date: string | null }[];
  stations: { station_id: string; station_name: string; cash: Dec; in_transit: Dec; under_review: Dec; awaiting_classification: Dec }[];
  clearing: { role: string; label: string; balance: Dec }[];
}
export interface TransferRow extends Approvable {
  id: string; transfer_date: string; from_label: string; to_label: string; amount: Dec; charges: Dec; reference: string | null; note: string | null; status: string;
  created_by: string | null; entry_number: number | null; journal_entry_id: string | null; reason: string | null;
}
export interface Reconciliation {
  account: { id: string; name: string; bank_name: string | null; account_number: string | null }; as_of: string; currency: string; can_match: boolean; can_import: boolean;
  ledger_balance: Dec; ledger_unmatched: Dec; statement_unmatched: Dec; expected_bank_balance: Dec; statement_count: number; matched_count: number; last_statement_date: string | null;
  statement_lines: { id: string; line_date: string; description: string; reference: string | null; amount: Dec; status: string; matched_to: string | null }[];
  ledger_lines: { id: string; entry_date: string; entry_number: number; journal_entry_id: string; description: string; memo: string | null; amount: Dec }[];
}
export interface ExpenseRow extends Approvable {
  id: string; expense_number: number; expense_date: string; legal_entity_id: string; station_id: string | null; station_name: string | null; category_id: string; category_name: string;
  amount: Dec; tax_amount: Dec; tax_code_id: string | null; payee: string; reference: string | null; description: string; paid_from: string; financial_account_id: string | null; party_id: string | null;
  paid_from_label: string | null; status: string; duplicate_note: string | null; created_by: string | null; entry_number: number | null; journal_entry_id: string | null; reason: string | null;
  can_approve: boolean; can_post: boolean; can_reverse: boolean;
}
export interface ExpenseList { count: number; total_posted: Dec; counts: Record<string, number>; rows: ExpenseRow[] }
export interface ExpenseSetup {
  currency: string; today: string; can_configure: boolean; can_create_entity: boolean;
  categories: { id: string; name: string; account_id: string; account_code: string; account_name: string; is_active: boolean; used: number }[];
  expense_accounts: { id: string; code: string; name: string }[];
  stations: { id: string; name: string; can_create: boolean }[];
  financial_accounts: { id: string; name: string; kind: string }[]; suppliers: { id: string; name: string }[];
  tax_codes: { id: string; code: string; name: string; rate_pct: Dec }[];
  templates: { id: string; name: string; category_id: string; category_name: string; station_id: string | null; station_name: string | null; payee: string; amount: Dec; day_of_month: number; is_active: boolean; recorded_this_month: boolean; last_month: string | null }[];
}
export interface ExpenseSummary {
  currency: string; from: string; to: string; posted_total: Dec; posted_count: number; waiting_approval: number; waiting_approval_total: Dec; waiting_posting: number; drafts: number;
  by_category: { name: string; count: number; amount: Dec; share_pct: Dec | null }[]; by_station: { name: string; count: number; amount: Dec }[]; by_month: { month: string; count: number; amount: Dec }[];
}
export interface PartyRow { id: string; name: string; tax_identification_number: string | null; phone: string | null; email: string | null; payment_terms_days: number; is_active: boolean; balance: Dec; pending: number }
export interface PartyDoc extends Approvable {
  id: string; doc_type: string; doc_date: string; due_date: string | null; number: string | null; description: string; amount: Dec; tax_amount: Dec; open: Dec; status: string;
  entry_number: number | null; journal_entry_id: string | null; created_by: string | null; from_expense: boolean; reversal_reason: string | null; balance: Dec;
}
export interface PartyStatement { id: string; name: string; kind: string; balance: Dec; rows: PartyDoc[] }
export interface AgingRow { not_due: Dec; d30: Dec; d60: Dec; d90: Dec; older: Dec; unused: Dec; balance: Dec }
export interface Aging { as_of: string; currency: string; rows: (AgingRow & { party_id: string; name: string })[]; totals: AgingRow & { ledger: Dec; not_assigned: Dec } }
export interface CashFlow {
  currency: string; from: string; to: string; opening: Dec; net_change: Dec; closing: Dec; reconciles: boolean; difference: Dec;
  activities: { activity: string; label: string; total: Dec; lines: { label: string; amount: Dec }[] }[];
  money_accounts: { code: string; name: string; opening: Dec; closing: Dec }[];
}
export interface TaxReport {
  currency: string; from: string; to: string; sales_tax_policy: string; sales_tax_rate_pct: Dec | null; tax_on_sales: Dec; from_station_reports: Dec; tax_on_purchases: Dec; net_for_period: Dec;
  sales_opening: Dec; sales_closing: Dec; purchases_opening: Dec; purchases_closing: Dec; net_position: Dec;
  by_code: { code: string; name: string; rate_pct: Dec; side: string; base: Dec; tax: Dec }[];
}
export interface Checklist {
  period: { id: string; name: string; start_date: string; end_date: string; status: string }; ready: boolean; can_close: boolean; can_lock: boolean; earlier_open: number;
  items: { key: string; label: string; ok: boolean; blocking: boolean; detail: string; to: string }[];
}
export interface YearEnd { can_manage: boolean; today: string; years: { year: number; ended: boolean; result: Dec; closing_entry: number | null; open_periods: number }[] }
export interface Writeoffs {
  currency: string; can_request: boolean; can_approve: boolean; can_reverse: boolean;
  stations: { station_id: string; station_name: string; balance: Dec; open_cases: { id: string; title: string; case_type: string; amount: Dec | null }[] }[];
  rows: (Approvable & { id: string; station_name: string; kind: string; writeoff_date: string; amount: Dec; reason: string; case_id: string | null; case_title: string | null; status: string; created_by: string | null;
    entry_number: number | null; journal_entry_id: string | null; decided_reason: string | null })[];
}
export interface Combined {
  currency: string; from: string; to: string; all_entities: boolean; total: Record<string, Dec>;
  entities: ({ legal_entity_id: string; name: string } & Record<string, Dec>)[];
}
export interface PendingItem extends Approvable { subject: string; id: string; date: string; title: string; detail: string | null; station_name: string | null; amount: Dec; created_by: string | null; state: string; can_decide: boolean; can_post: boolean }
export interface Pending { currency: string; rows: PendingItem[]; operations_waiting: number }

/** Reads a bank statement saved as CSV with the columns date, description, reference and amount (money in positive, money out negative). */
export function parseStatementCsv(text: string): { lines: { date: string; description: string; reference: string; amount: string }[]; error: string | null } {
  const rows: string[][] = [];
  let field = ""; let row: string[] = []; let quoted = false;
  const src = text.replace(/^\uFEFF/, "");
  for (let i = 0; i < src.length; i++) {
    const c = src[i] ?? "";
    if (quoted) {
      if (c === '"' && src[i + 1] === '"') { field += '"'; i++; } else if (c === '"') quoted = false; else field += c;
    } else if (c === '"') quoted = true;
    else if (c === ",") { row.push(field); field = ""; }
    else if (c === "\n" || c === "\r") { if (c === "\r" && src[i + 1] === "\n") i++; row.push(field); field = ""; if (row.some((f) => f.trim() !== "")) rows.push(row); row = []; }
    else field += c;
  }
  row.push(field); if (row.some((f) => f.trim() !== "")) rows.push(row);
  const head = (rows[0] ?? []).map((h) => h.trim().toLowerCase());
  const col = (name: string) => head.indexOf(name);
  const d = col("date"); const desc = col("description"); const ref = col("reference"); const amt = col("amount");
  if (d < 0 || desc < 0 || amt < 0) return { lines: [], error: "The first row must name the columns: date, description, reference, amount" };
  const lines: { date: string; description: string; reference: string; amount: string }[] = [];
  for (let n = 1; n < rows.length; n++) {
    const r = rows[n] ?? [];
    let date = (r[d] ?? "").trim();
    const dmy = /^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$/.exec(date);
    if (dmy) date = `${dmy[3]}-${(dmy[2] ?? "").padStart(2, "0")}-${(dmy[1] ?? "").padStart(2, "0")}`;
    const amount = (r[amt] ?? "").trim().replace(/[,\s]/g, "");
    const description = (r[desc] ?? "").trim();
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) return { lines: [], error: `Row ${n + 1}: the date must look like 2026-12-31 or 31/12/2026` };
    if (!description) return { lines: [], error: `Row ${n + 1}: the description is empty` };
    if (!/^-?\d+(\.\d{1,2})?$/.test(amount) || !/[1-9]/.test(amount)) return { lines: [], error: `Row ${n + 1}: the amount must be a number other than zero with at most two decimals` };
    lines.push({ date, description, reference: ref >= 0 ? (r[ref] ?? "").trim() : "", amount });
  }
  if (lines.length === 0) return { lines: [], error: "The file has no statement lines" };
  return { lines, error: null };
}

/** Builds CSV text from rows of already formatted text. Values are quoted so that commas and quotes survive. */
export function toCsv(rows: (string | number | null | undefined)[][]): string {
  return rows.map((r) => r.map((v) => { const s = v === null || v === undefined ? "" : String(v); return /[",\n\r]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s; }).join(",")).join("\r\n");
}
