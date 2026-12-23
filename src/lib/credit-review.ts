import type { AgingRow, PartyDoc } from "@/lib/money";

function hasPositiveAmount(value: string): boolean {
  // The server supplies decimal text. Preserve it without numeric conversion.
  return /^\d+(?:\.\d+)?$/.test(value) && /[1-9]/.test(value);
}

export function hasOverdueReceivables(row: AgingRow): boolean {
  return [row.d30, row.d60, row.d90, row.older].some(hasPositiveAmount);
}

export function isOverdueInvoice(row: Pick<PartyDoc, "doc_type" | "status" | "due_date" | "open">, asOf: string | undefined): boolean {
  return row.doc_type === "invoice" && row.status === "posted" &&
    !!row.due_date && !!asOf && row.due_date < asOf && hasPositiveAmount(row.open);
}
