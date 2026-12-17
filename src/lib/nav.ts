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
  | "/stations"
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
}

export interface NavSection {
  title: string;
  slug: string;
  icon: LucideIcon;
  items: NavItem[];
}

type ItemSpec = string | { t: string; p?: number; live?: LivePath; m?: string };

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
      return item;
    }),
  };
}

export const NAV: NavSection[] = [
  section("Overview", LayoutDashboard, "dashboard", 1, [
    { t: "Executive Dashboard", live: "/dashboard" },
    { t: "AI Priority Inbox", p: 5 },
    { t: "Pending Approvals", p: 3 },
    { t: "Notifications", p: 8 },
    { t: "Business Activity", p: 2 },
  ]),
  section("Stations", MapPin, "stations", 2, [
    { t: "All Stations", p: 1, live: "/stations" },
    "Station Overview", "Station Performance", "Station Configuration",
    { t: "Station Documents", p: 7 },
    "Station Comparison",
  ]),
  section("Fuel Operations", Fuel, "operations", 2, [
    "Operations Dashboard", "Daily Operations", "Open Shift", "Close Shift", "Shift History", "Pump Readings",
    "Tank Readings", "Daily Closing", "Operational Reports", "Shift Reconciliation",
  ]),
  section("Fuel Inventory", Database, "inventory", 2, [
    "Inventory Overview", "Underground Tanks", "Tank Details", "Stock Movements",
    { t: "Fuel Deliveries", p: 4 }, { t: "Fuel Transfers", p: 4 },
    "Tank Calibration Charts", "Inventory Adjustments", "Fuel Variance Analysis",
    { t: "Stock Forecast", p: 6 }, { t: "Inventory Valuation", p: 3 },
  ]),
  section("Pumps and Dispensers", Gauge, "pumps", 2, [
    "All Pumps", "Nozzle Configuration", "Meter History", "Pump Performance", "Meter Replacement",
    "Calibration Records", { t: "Pump Maintenance", p: 7 },
  ]),
  section("Sales", ShoppingCart, "sales", 2, [
    "Sales Dashboard", "Fuel Sales", "Non-Fuel Sales", "Payment Breakdown", { t: "Credit Sales", p: 4 },
    "Sales Adjustments", { t: "Fiscal Records", p: 8 }, "Sales Reports",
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
    { t: "Chart of Accounts", m: "ledger" },
    { t: "General Ledger", p: 1, live: "/finance/general-ledger", m: "ledger" },
    { t: "Journal Entries", m: "ledger" },
    "Accounts Receivable", "Accounts Payable", "Trial Balance", "Profit and Loss", "Balance Sheet",
    "Cash Flow Statement", { t: "Fixed Assets", p: 7 }, { t: "Depreciation", p: 7 }, "Tax Management",
    "Financial Periods", "Financial Closing", "Consolidation", "Accounting Settings",
  ]),
  section("Cash and Bank", Wallet, "cash", 3, [
    "Cash Overview", "Station Cash", "Petty Cash", "Cash Transfers", "Bank Accounts", "Bank Deposits",
    "Bank Transactions", "Bank Reconciliation", { t: "Mobile Money Accounts", p: 8 },
    { t: "Settlement Reconciliation", p: 8 }, { t: "Cash Flow Forecast", p: 6 },
  ]),
  section("Expenses", Receipt, "expenses", 3, [
    "Expense Dashboard", "Record Expense", "Expense Requests", "Expense Approvals", "Recurring Expenses",
    "Expense Categories", "Expense Reports",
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
    "Audit Dashboard", "Investigation Centre", "Open Cases", "Evidence Centre",
    { t: "Audit Logs", p: 1, live: "/audit/logs", m: "audit" },
    "Financial Discrepancies", "Fuel Discrepancies", "Cash Discrepancies", "Internal Inspections", "Risk Analysis",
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
    { t: "Legal Entities", live: "/settings/legal-entities", m: "legal_entities" },
    { t: "Users", live: "/settings/users", m: "users" },
    { t: "Roles and Permissions", live: "/settings/roles", m: "roles" },
    { t: "Approval Workflows", p: 3 }, { t: "Products", p: 2 }, { t: "Payment Methods", p: 2 },
    { t: "Tax Settings", p: 3 }, { t: "Language and Currency", p: 7 }, { t: "Notification Settings", p: 8 },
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
