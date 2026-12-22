import {
  LayoutDashboard, MapPin, Fuel, Database, Gauge, ShoppingCart, Truck, Users, Building2, Landmark, Wallet,
  Receipt, UserCog, Wrench, Target, Sparkles, Flag, ShieldCheck, ScrollText, FileBarChart, Settings,
  type LucideIcon,
} from "lucide-react";

export const PHASE_NAMES: Record<number, string> = {
  1: "Foundation",
  2: "Fuel Operations",
  3: "Accounting and Financial Control",
  4: "Procurement and Corporate Accounts",
  5: "GoFuel Intelligence",
  6: "Goals and Forecasting",
  7: "People, Assets and Compliance",
  8: "Integrations and Offline",
  9: "Commercial Launch Readiness",
};

/** Screens that are built and working. Every other screen opens the labelled "planned" page. */
export type LivePath =
  | "/dashboard"
  | "/finance"
  | "/finance/general-ledger"
  | "/finance/postings" | "/finance/settings" | "/finance/journals" | "/finance/chart-of-accounts" | "/finance/trial-balance"
  | "/finance/profit-and-loss" | "/finance/balance-sheet" | "/finance/periods" | "/inventory/valuation"
  | "/finance/receivables" | "/finance/payables" | "/finance/cash-flow" | "/finance/tax" | "/finance/closing" | "/finance/consolidation" | "/finance/approvals"
  | "/cash" | "/cash/accounts" | "/cash/transfers" | "/cash/reconciliation"
  | "/expenses" | "/expenses/requests" | "/expenses/setup"
  | "/stations" | "/stations/overview" | "/stations/performance" | "/stations/configuration"
  | "/operations" | "/operations/daily" | "/operations/open-shift" | "/operations/close-shift" | "/operations/shifts"
  | "/operations/pump-readings" | "/operations/tank-readings" | "/operations/daily-closing" | "/operations/reconciliation"
  | "/inventory" | "/inventory/tanks" | "/inventory/movements" | "/inventory/deliveries" | "/inventory/transfers"
  | "/inventory/calibration" | "/inventory/adjustments" | "/inventory/variance"
  | "/pumps" | "/pumps/nozzles" | "/pumps/meter-history"
  | "/sales" | "/sales/payments" | "/sales/prices"
  | "/assurance/cases" | "/settings/products"
  | "/settings/organization"
  | "/settings/legal-entities"
  | "/settings/users"
  | "/settings/roles"
  | "/settings/subscription"
  | "/audit/logs";

export interface NavItem {
  title: string;
  slug: string;
  phase: number;
  /** Permission module; the item shows when the person holds `<module>.view`. */
  module: string;
  live?: LivePath;
  /** Reached from another working screen (a detail or a filtered view); registered here but not listed in the sidebar. */
  alias?: boolean;
  /** Plain-language and bilingual terms that help people find this screen. */
  keywords?: readonly string[];
}

export interface NavSection {
  title: string;
  slug: string;
  icon: LucideIcon;
  items: NavItem[];
}

type ItemSpec = string | { t: string; p?: number; live?: LivePath; m?: string; alias?: boolean; k?: readonly string[] };

export function slugify(title: string): string {
  return title.toLowerCase().replace(/&/g, "and").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
}

function section(title: string, icon: LucideIcon, module: string, phase: number, specs: ItemSpec[]): NavSection {
  return {
    title,
    slug: slugify(title),
    icon,
    items: specs.map((spec) => {
      const s = typeof spec === "string" ? { t: spec } : spec;
      const item: NavItem = { title: s.t, slug: slugify(s.t), phase: s.p ?? phase, module: s.m ?? module };
      if (s.live) item.live = s.live;
      if (s.alias) item.alias = true;
      if (s.k) item.keywords = s.k;
      return item;
    }),
  };
}

export const NAV: NavSection[] = [
  section("Overview", LayoutDashboard, "dashboard", 1, [
    { t: "Executive Dashboard", live: "/dashboard", k: ["home", "overview", "mwanzo", "muhtasari"] },
    { t: "AI Priority Inbox", p: 5 },
    { t: "Pending Approvals", p: 3, live: "/finance/approvals", m: "finance", k: ["tasks", "decisions", "idhini", "maamuzi"] },
    { t: "Notifications", p: 8 },
    { t: "Business Activity", p: 5 },
  ]),
  section("Stations", MapPin, "stations", 2, [
    { t: "All Stations", p: 1, live: "/stations", k: ["sites", "branches", "vituo"] },
    { t: "Station Overview", live: "/stations/overview" },
    { t: "Station Performance", live: "/stations/performance", m: "operations" },
    { t: "Station Configuration", live: "/stations/configuration", m: "operations" },
    { t: "Station Documents", p: 7 },
    { t: "Station Comparison", p: 6 },
  ]),
  section("Fuel Operations", Fuel, "operations", 2, [
    { t: "Operations Dashboard", live: "/operations" },
    { t: "Daily Operations", live: "/operations/daily" },
    { t: "Open Shift", live: "/operations/open-shift" },
    { t: "Close Shift", live: "/operations/close-shift" },
    { t: "Shift History", live: "/operations/shifts" },
    { t: "Pump Readings", live: "/operations/pump-readings" },
    { t: "Tank Readings", live: "/operations/tank-readings" },
    { t: "Daily Closing", live: "/operations/daily-closing" },
    { t: "Operational Reports", live: "/operations/daily-closing", alias: true },
    { t: "Shift Reconciliation", live: "/operations/reconciliation" },
  ]),
  section("Fuel Inventory", Database, "inventory", 2, [
    { t: "Inventory Overview", live: "/inventory" },
    { t: "Underground Tanks", live: "/inventory/tanks" },
    { t: "Tank Details", live: "/inventory/tanks", alias: true },
    { t: "Stock Movements", live: "/inventory/movements" },
    { t: "Fuel Deliveries", live: "/inventory/deliveries" },
    { t: "Fuel Transfers", live: "/inventory/transfers" },
    { t: "Tank Calibration Charts", live: "/inventory/calibration" },
    { t: "Inventory Adjustments", live: "/inventory/adjustments" },
    { t: "Fuel Variance Analysis", live: "/inventory/variance" },
    { t: "Stock Forecast", p: 6 }, { t: "Inventory Valuation", p: 3, live: "/inventory/valuation", m: "finance" },
  ]),
  section("Pumps and Dispensers", Gauge, "pumps", 2, [
    { t: "All Pumps", live: "/pumps" },
    { t: "Nozzle Configuration", live: "/pumps/nozzles" },
    { t: "Meter History", live: "/pumps/meter-history" },
    { t: "Pump Performance", p: 6 },
    { t: "Meter Replacement", live: "/pumps/meter-history", alias: true },
    { t: "Calibration Records", live: "/pumps/meter-history", alias: true },
    { t: "Pump Maintenance", p: 7 },
  ]),
  section("Sales", ShoppingCart, "sales", 2, [
    { t: "Sales Dashboard", live: "/sales", m: "operations" },
    { t: "Fuel Sales", live: "/sales", m: "operations", alias: true },
    { t: "Non-Fuel Sales", p: 3 },
    { t: "Payment Breakdown", live: "/sales/payments", m: "operations" },
    { t: "Fuel Prices", live: "/sales/prices" },
    { t: "Credit Sales", p: 4 }, { t: "Sales Adjustments", p: 3 }, { t: "Fiscal Records", p: 8 }, { t: "Sales Reports", p: 7 },
  ]),
  section("Procurement", Truck, "procurement", 4, [
    "Procurement Dashboard", "Purchase Requests", "Supplier Quotations", "Purchase Orders", "Pending Deliveries",
    "Goods Received Notes", "Supplier Invoices", "Purchase History", "Procurement Approvals",
  ]),
  section("Customers", Users, "customers", 4, [
    "Customer Overview", "Corporate Customers", "Individual Customers", "Credit Accounts", "Vehicles", "Drivers",
    "Fuel Authorizations", "Customer Invoices", "Customer Statements", "Collections", "Receivables Aging",
  ]),
  section("Suppliers", Building2, "suppliers", 4, [
    "Supplier Directory", "Supplier Details", "Supplier Contracts", "Supplier Pricing", "Supplier Invoices",
    "Payments", "Supplier Statements", "Payables Aging", "Supplier Performance",
  ]),
  section("Finance and Accounting", Landmark, "finance", 3, [
    { t: "Finance Dashboard", p: 1, live: "/finance" },
    { t: "Operational Postings", live: "/finance/postings", m: "ledger" },
    { t: "Chart of Accounts", live: "/finance/chart-of-accounts", m: "ledger" },
    { t: "General Ledger", p: 1, live: "/finance/general-ledger", m: "ledger" },
    { t: "Journal Entries", live: "/finance/journals", m: "ledger" },
    { t: "Accounts Receivable", live: "/finance/receivables", m: "customers" }, { t: "Accounts Payable", live: "/finance/payables", m: "suppliers" },
    { t: "Trial Balance", live: "/finance/trial-balance", m: "ledger" },
    { t: "Profit and Loss", live: "/finance/profit-and-loss" },
    { t: "Balance Sheet", live: "/finance/balance-sheet" },
    { t: "Cash Flow Statement", live: "/finance/cash-flow" }, { t: "Fixed Assets", p: 7 }, { t: "Depreciation", p: 7 }, { t: "Tax Management", live: "/finance/tax" },
    { t: "Financial Periods", live: "/finance/periods", m: "ledger" },
    { t: "Financial Closing", live: "/finance/closing", m: "ledger" }, { t: "Consolidation", live: "/finance/consolidation" },
    { t: "Accounting Settings", live: "/finance/settings", m: "ledger" },
  ]),
  section("Cash and Bank", Wallet, "cash", 3, [
    { t: "Cash Overview", live: "/cash" }, { t: "Station Cash", live: "/cash", alias: true }, { t: "Petty Cash", live: "/cash/accounts", alias: true },
    { t: "Cash Transfers", live: "/cash/transfers" }, { t: "Bank Accounts", live: "/cash/accounts" }, { t: "Bank Deposits", live: "/cash/transfers", alias: true },
    { t: "Bank Transactions", live: "/cash/reconciliation", alias: true }, { t: "Bank Reconciliation", live: "/cash/reconciliation" }, { t: "Mobile Money Accounts", p: 8 },
    { t: "Settlement Reconciliation", p: 8 }, { t: "Cash Flow Forecast", p: 6 },
  ]),
  section("Expenses", Receipt, "expenses", 3, [
    { t: "Expense Dashboard", live: "/expenses" }, { t: "Record Expense", live: "/expenses/requests", alias: true }, { t: "Expense Requests", live: "/expenses/requests" },
    { t: "Expense Approvals", live: "/expenses/requests", alias: true }, { t: "Recurring Expenses", live: "/expenses/setup", alias: true },
    { t: "Expense Categories", live: "/expenses/setup" }, { t: "Expense Reports", live: "/expenses", alias: true },
  ]),
  section("People and Payroll", UserCog, "people", 7, [
    "Employees", "Employee Profiles", "Attendance", "Shift Scheduling", "Leave Management", "Payroll Runs",
    "Payslips", "Salary Advances", "Employee Loans", "Employee Performance",
  ]),
  section("Assets and Maintenance", Wrench, "assets", 7, [
    "Asset Dashboard", "Asset Register", "Maintenance Schedule", "Work Orders", "Equipment Inspections",
    "Breakdown Reports", "Maintenance Expenses", "Equipment History", "Fixed Asset Register",
  ]),
  section("Budget and Planning", Target, "budgets", 7, [
    "Budgets", "Budget vs Actual", { t: "Cash Flow Planning", p: 6 }, { t: "Profitability Simulator", p: 6 },
    "Sales Targets", "Capital Expenditure Planning",
  ]),
  section("GoFuel Intelligence", Sparkles, "ai", 5, [
    "AI Command Centre", "Ask GoFuel", "AI CFO", "AI Auditor", "AI Inventory Manager", "AI Operations Manager",
    "AI Collections Manager", "AI Recommendations", "AI Activity History", "AI Settings",
  ]),
  section("Goal Centre", Flag, "goals", 6, [
    "Business Goals", "Create Goal", "Goal Details", "Goal Progress", "Automated Actions", "Financial Impact",
    "Goal History",
  ]),
  section("Audit and Assurance", ShieldCheck, "assurance", 5, [
    "Audit Dashboard", "Investigation Centre",
    { t: "Open Cases", p: 2, live: "/assurance/cases", m: "operations" },
    "Evidence Centre",
    { t: "Audit Logs", p: 1, live: "/audit/logs", m: "audit" },
    "Financial Discrepancies",
    { t: "Fuel Discrepancies", p: 2, live: "/assurance/cases", m: "operations", alias: true },
    { t: "Cash Discrepancies", p: 2, live: "/assurance/cases", m: "operations", alias: true },
    "Internal Inspections", "Risk Analysis",
    "Assurance Reports",
  ]),
  section("Compliance", ScrollText, "compliance", 7, [
    "EWURA Price Management", { t: "Fiscal Sales Reconciliation", p: 8 }, "Licences", "Certificates",
    "Calibration Compliance", "Safety Inspections", "Environmental Records", "Expiry Calendar",
  ]),
  section("Reports", FileBarChart, "reports", 7, [
    "Executive Reports", "Sales Reports", "Fuel Reports", "Inventory Reports", "Financial Reports",
    "Procurement Reports", "Customer Reports", "Employee Reports", "Audit Reports", "Custom Reports",
    "Scheduled Reports",
  ]),
  section("Settings", Settings, "organization", 1, [
    { t: "Organization Settings", live: "/settings/organization" },
    { t: "Registered Companies", live: "/settings/legal-entities", m: "legal_entities", k: ["legal entities", "businesses", "companies", "kampuni"] },
    { t: "Users", live: "/settings/users", m: "users" },
    { t: "Roles and Permissions", live: "/settings/roles", m: "roles" },
    { t: "Approval Workflows", p: 3, live: "/finance/approvals", m: "finance", alias: true }, { t: "Products", p: 2, live: "/settings/products", m: "inventory" }, { t: "Payment Methods", p: 3 },
    { t: "Tax Settings", p: 3, live: "/finance/tax", m: "finance", alias: true }, { t: "Language and Currency", p: 7 }, { t: "Notification Settings", p: 8 },
    { t: "Integrations", p: 8, m: "integrations" },
    { t: "Subscription and Billing", live: "/settings/subscription", m: "subscription" },
    { t: "Security", p: 9 }, { t: "Data Import", p: 9 }, { t: "Data Export", p: 9 },
  ]),
];

export function findNavItem(sectionSlug: string, itemSlug: string): { section: NavSection; item: NavItem } | null {
  const sec = NAV.find((s) => s.slug === sectionSlug);
  const item = sec?.items.find((i) => i.slug === itemSlug);
  return sec && item ? { section: sec, item } : null;
}

/** Only implemented screens the member may view; the roadmap registry remains intact. */
export function visibleNav(canAnywhere: (permission: string) => boolean): NavSection[] {
  return NAV.map((section) => ({
    ...section,
    items: section.items.filter((item) => !!item.live && !item.alias && canAnywhere(`${item.module}.view`)),
  })).filter((section) => section.items.length > 0);
}

/** Text indexed by the command palette. Routes remain filtered by `visibleNav` first. */
export function navSearchValue(section: NavSection, item: NavItem): string {
  return [section.title, item.title, item.module, item.live, item.slug, ...(item.keywords ?? [])]
    .filter(Boolean)
    .join(" ");
}
