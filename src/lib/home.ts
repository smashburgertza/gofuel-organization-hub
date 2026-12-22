import type { Grant } from "@/lib/access";
import type { LivePath } from "@/lib/nav";

export type HomeProfile = "owner" | "manager" | "attendant" | "accountant" | "member";

export function homeProfile(grants: readonly Grant[]): HomeProfile {
  const keys = new Set(grants.map((grant) => grant.roleKey));
  if (keys.has("organization_owner") || keys.has("director")) return "owner";
  if (keys.has("finance_manager") || keys.has("accountant")) return "accountant";
  if (keys.has("regional_manager") || keys.has("station_manager") || keys.has("assistant_station_manager")) return "manager";
  if (keys.has("pump_attendant") || keys.has("cashier")) return "attendant";
  return "member";
}

export interface HomeAction {
  title: string;
  description: string;
  to: LivePath;
  permission: string;
}

const action = (title: string, description: string, to: LivePath, permission: string): HomeAction => ({ title, description, to, permission });

const operations = action("Station performance", "View submitted station reports", "/operations", "operations.view");
const shifts = action("Continue shift", "Find open shifts and enter readings", "/operations/close-shift", "operations.view");
const open = action("Open shift", "Start a new station shift", "/operations/open-shift", "operations.create");
const inventory = action("Fuel stock", "View tank balances and readings", "/inventory", "inventory.view");
const cases = action("Fuel and cash differences", "Review discrepancy cases", "/assurance/cases", "operations.view");
const expenses = action("Expenses", "View expense requests", "/expenses/requests", "expenses.view");
const finance = action("Financial reports", "View posted financial results", "/finance", "finance.view");
const postings = action("Operational postings", "Review records waiting for accounting", "/finance/postings", "ledger.view");
const bank = action("Bank reconciliation", "Match bank statement records", "/cash/reconciliation", "cash.view");
const approvals = action("Pending approvals", "Review approval queue", "/finance/approvals", "finance.view");
const pump = action("Pump readings", "View meter records", "/operations/pump-readings", "operations.view");
const cash = action("Cash overview", "Review cash and bank records", "/cash", "cash.view");

const actions: Record<HomeProfile, HomeAction[]> = {
  owner: [operations, approvals, cases, finance, inventory, cash],
  manager: [open, shifts, operations, inventory, cases, expenses],
  attendant: [open, shifts, pump, cash],
  accountant: [postings, bank, expenses, finance, approvals, cash],
  member: [operations, finance, inventory, cash, expenses, pump],
};

/** Presentation only. Route and database permission checks remain authoritative. */
export function homeActions(profile: HomeProfile, canAnywhere: (permission: string) => boolean): HomeAction[] {
  return actions[profile].filter((item) => canAnywhere(item.permission));
}
