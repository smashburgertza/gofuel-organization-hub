import { QueryClient } from "@tanstack/react-query";
import { createRouter, rootRouteId } from "@tanstack/react-router";
import { describe, expect, it } from "vitest";

import { NAV, PHASE_NAMES, findNavItem, navSearchValue, visibleNav } from "@/lib/nav";
import { routeTree } from "@/routeTree.gen";

describe("navigation registry", () => {
  const router = createRouter({ routeTree, context: { queryClient: new QueryClient() } });
  const leaf = (path: string) => router.matchRoutes(path).at(-1)?.routeId;

  it("every sidebar entry opens a working screen or the labelled planned page", () => {
    for (const section of NAV) {
      for (const item of section.items) {
        if (item.live) {
          expect(leaf(item.live), item.live).not.toBe(rootRouteId);
          expect(leaf(item.live), item.live).not.toContain("planned");
        } else {
          expect(leaf(`/planned/${section.slug}/${item.slug}`)).toBe("/_authenticated/_app/planned/$section/$screen");
          expect(findNavItem(section.slug, item.slug)?.item.title).toBe(item.title);
        }
      }
    }
  });

  it("screens marked as working belong to Phases 1 to 3 and planned screens name a later phase", () => {
    for (const item of NAV.flatMap((s) => s.items)) {
      expect(PHASE_NAMES[item.phase], item.title).toBeDefined();
      if (item.live) expect(item.phase, item.title).toBeLessThanOrEqual(3);
      else expect(item.phase, item.title).toBeGreaterThan(2);
    }
  });

  it("every Phase 2 fuel operations screen named in the plan is working", () => {
    const live = new Set(NAV.flatMap((s) => s.items).filter((i) => i.live).map((i) => i.title));
    for (const title of ["Operations Dashboard", "Daily Operations", "Open Shift", "Close Shift", "Shift History", "Pump Readings", "Tank Readings",
      "Daily Closing", "Shift Reconciliation", "Inventory Overview", "Underground Tanks", "Tank Details", "Stock Movements", "Fuel Deliveries",
      "Fuel Transfers", "Tank Calibration Charts", "Inventory Adjustments", "Fuel Variance Analysis", "All Pumps", "Nozzle Configuration",
      "Meter History", "Sales Dashboard", "Payment Breakdown", "Fuel Prices", "Open Cases", "Station Performance", "Station Configuration", "Products"]) {
      expect(live.has(title), title).toBe(true);
    }
  });

  it("every Phase 3 accounting, cash, bank and expense screen is working, and the screens of later work stay planned", () => {
    const items = NAV.flatMap((s) => s.items);
    for (const title of ["Operational Postings", "Chart of Accounts", "Journal Entries", "Trial Balance", "Profit and Loss", "Balance Sheet",
      "Financial Periods", "Accounting Settings", "Inventory Valuation", "Cash Flow Statement", "Accounts Receivable", "Accounts Payable", "Financial Closing",
      "Tax Management", "Consolidation", "Cash Overview", "Station Cash", "Petty Cash", "Cash Transfers", "Bank Accounts", "Bank Deposits", "Bank Transactions",
      "Bank Reconciliation", "Expense Dashboard", "Record Expense", "Expense Requests", "Expense Approvals", "Recurring Expenses", "Expense Categories",
      "Expense Reports", "Pending Approvals", "Approval Workflows", "Tax Settings"]) {
      expect(items.find((i) => i.title === title)?.live, title).toBeDefined();
    }
    for (const title of ["Non-Fuel Sales", "Sales Adjustments", "Payment Methods", "Mobile Money Accounts", "Settlement Reconciliation", "Fixed Assets", "Credit Sales", "Supplier Invoices"]) {
      expect(items.find((i) => i.title === title)?.live, title).toBeUndefined();
    }
  });

  it("procurement, accounting, AI, people and integration modules stay visibly planned", () => {
    for (const title of ["Procurement", "Finance and Accounting", "GoFuel Intelligence", "People and Payroll", "Customers", "Suppliers", "Goal Centre"]) {
      const section = NAV.find((s) => s.title === title);
      expect(section, title).toBeDefined();
      const planned = section!.items.filter((i) => !i.live);
      expect(planned.length, title).toBeGreaterThan(0);
      for (const item of planned) expect(item.phase, item.title).toBeGreaterThan(2);
    }
  });

  it("has no duplicate screen addresses inside a section", () => {
    for (const section of NAV) {
      const slugs = section.items.map((i) => i.slug);
      expect(new Set(slugs).size, section.title).toBe(slugs.length);
    }
  });
});

describe("commercial navigation", () => {
  it("shows only implemented non-alias pages even for an owner", () => {
    const items = visibleNav(() => true).flatMap((section) => section.items);
    expect(items.length).toBeGreaterThan(0);
    expect(items.every((item) => item.live && !item.alias)).toBe(true);
  });
  it("keeps navigation within the member's existing permissions", () => {
    const sections = visibleNav((permission) => permission === "operations.view");
    expect(sections.length).toBeGreaterThan(0);
    expect(sections.flatMap((section) => section.items).every((item) => item.module === "operations")).toBe(true);
    expect(visibleNav(() => false)).toEqual([]);
  });
  it("indexes permitted live screens by route, module and plain-language keywords", () => {
    const sections = visibleNav(() => true);
    const companies = sections.flatMap((section) => section.items.map((item) => ({ section, item })))
      .find(({ item }) => item.live === "/settings/legal-entities");
    expect(companies).toBeDefined();
    expect(navSearchValue(companies!.section, companies!.item)).toContain("legal entities");
    expect(navSearchValue(companies!.section, companies!.item)).toContain("kampuni");
    expect(navSearchValue(companies!.section, companies!.item)).toContain("/settings/legal-entities");
  });
});
