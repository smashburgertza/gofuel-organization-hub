import { describe, expect, it } from "vitest";
import { hasOverdueReceivables, isOverdueInvoice } from "@/lib/credit-review";

describe("customer credit review", () => {
  it("uses the overdue buckets independently of the account balance or unused credits", () => {
    const aging = { not_due: "125.00", d30: "0.00", d60: "0", d90: "0", older: "0", unused: "500.00", balance: "-375.00" };
    expect(hasOverdueReceivables(aging)).toBe(false);
    expect(hasOverdueReceivables({ ...aging, d60: "0.01" })).toBe(true);
  });

  it("shows only posted invoices with a positive open amount and a due date before the reporting date", () => {
    const invoice = { doc_type: "invoice", status: "posted", due_date: "2026-12-21", open: "0.01" };
    const asOf = "2026-12-22";
    expect(isOverdueInvoice(invoice, asOf)).toBe(true);
    expect(isOverdueInvoice({ ...invoice, due_date: asOf }, asOf)).toBe(false);
    expect(isOverdueInvoice({ ...invoice, status: "reversed" }, asOf)).toBe(false);
    expect(isOverdueInvoice({ ...invoice, open: "0.00" }, asOf)).toBe(false);
    expect(isOverdueInvoice({ ...invoice, doc_type: "credit_note" }, asOf)).toBe(false);
    expect(isOverdueInvoice({ ...invoice, due_date: null }, asOf)).toBe(false);
    expect(isOverdueInvoice(invoice, undefined)).toBe(false);
  });
});
