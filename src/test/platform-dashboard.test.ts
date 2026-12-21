import { describe, expect, it } from "vitest";

import { attention } from "@/components/platform/dashboard";
import type { InvoiceRow, OrgRow, TicketRow } from "@/lib/platform";

const NOW = Date.parse("2026-12-21T12:00:00Z");
const org = (over: Partial<OrgRow>): OrgRow => ({
  id: "o1", name: "Acme Fuel", is_demo: false, status: "active", suspended_reason: null, created_at: "2026-12-01T00:00:00Z", station_limit: null,
  stations: 2, active_stations: 2, people: 3, plan_key: "core", plan_name: "Core", price: "100000", subscription_status: "active", trial_ends_at: null,
  current_period_end: null, owners: "Asha", pending_invitations: 0, outstanding: "0", ...over,
});
const keys = (orgs: OrgRow[], invoices: InvoiceRow[] = [], tickets: TicketRow[] = []) => attention(orgs, invoices, tickets, NOW).map((i) => `${i.tone}:${i.key}`);

describe("dashboard: needs attention", () => {
  it("lists nothing for a healthy paying customer", () => {
    expect(keys([org({})])).toEqual([]);
  });
  it("warns when a trial ends within 7 days and not when it ends later", () => {
    expect(keys([org({ subscription_status: "trial", trial_ends_at: "2026-12-27T12:00:00Z" })])).toEqual(["warning:eo1"]);
    expect(keys([org({ subscription_status: "trial", trial_ends_at: "2026-12-30T12:00:00Z" })])).toEqual([]);
  });
  it("marks a trial that has already ended as act now", () => {
    expect(keys([org({ subscription_status: "trial", trial_ends_at: "2026-12-20T12:00:00Z" })])).toEqual(["danger:eo1"]);
  });
  it("flags suspended customers, missing owners and customers with no active station", () => {
    expect(keys([org({ status: "suspended", owners: "", active_stations: 0 })])).toEqual(["warning:so1", "warning:oo1", "warning:no1"]);
  });
  it("never lists the demonstration organization", () => {
    expect(keys([org({ is_demo: true, status: "suspended", owners: "" })])).toEqual([]);
  });
  it("lists overdue unpaid invoices and urgent open requests only", () => {
    const invoice = (over: Partial<InvoiceRow>) => ({ id: "1", invoice_no: "INV-1", organization: "Acme Fuel", outstanding: "30000", currency: "TZS", due_date: "2026-12-01", status: "issued", overdue: true, ...over }) as InvoiceRow;
    const ticket = (over: Partial<TicketRow>) => ({ id: "1", ticket_no: "T-1", subject: "Help", priority: "urgent", status: "open", ...over }) as TicketRow;
    expect(keys([], [invoice({}), invoice({ id: "2", overdue: false }), invoice({ id: "3", status: "paid" })], [ticket({}), ticket({ id: "2", priority: "normal" }), ticket({ id: "3", status: "resolved" })]))
      .toEqual(["danger:i1", "danger:t1"]);
  });
});
