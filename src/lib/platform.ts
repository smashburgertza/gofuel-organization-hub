// Super Admin data access. Every figure arrives from the database as exact text; nothing here calculates money.
import { rpc } from "@/lib/ops";

export interface Overview {
  organizations: number; active: number; trial: number; suspended: number; stations: number; billable_stations: number; custom_priced: number;
  mrr: string; arr: string; outstanding: string; overdue_invoices: number; open_tickets: number; currency: string;
}
export interface OrgRow {
  id: string; name: string; is_demo: boolean; status: string; suspended_reason: string | null; created_at: string; station_limit: number | null;
  stations: number; active_stations: number; people: number; plan_key: string | null; plan_name: string | null; price: string | null;
  subscription_status: string | null; trial_ends_at: string | null; current_period_end: string | null; owners: string; pending_invitations: number; outstanding: string;
}
export interface OrgDetail {
  entities: { id: string; name: string }[];
  stations: { id: string; code: string; name: string; region: string | null; status: string; entity: string }[];
  people: { id: string; name: string; email: string; status: string; suspended: boolean; roles: string }[];
  invitations: { id: string; email: string; role: string; expires_at: string; expired: boolean }[];
}
export interface InvoiceRow {
  id: string; invoice_no: string; organization_id: string; organization: string; period_start: string; period_end: string; plan_name: string; station_count: number;
  unit_price: string; amount: string; paid: string; outstanding: string; currency: string; due_date: string; status: string; note: string | null; void_reason: string | null;
  overdue: boolean; created_at: string; payments: { id: string; paid_on: string; amount: string; method: string; reference: string }[];
}
export interface UsageRow {
  id: string; name: string; stations: number; people: number; shifts: number; journals: number; evidence_files: number; evidence_bytes: number;
  changes_30d: number; last_activity: string | null;
}
export interface TicketRow {
  id: string; ticket_no: string; organization: string | null; contact_name: string; contact_email: string; subject: string; description: string;
  priority: string; status: string; source: string; assigned_to: string | null; created_at: string; updated_at: string;
  notes: { id: string; body: string; visible: boolean; created_at: string; author: string | null }[];
}
export interface PersonRow {
  id: string; email: string; full_name: string; phone: string | null; email_verified: boolean; is_suspended: boolean; created_at: string; on_team: boolean;
  memberships: { organization: string; status: string; roles: string }[];
}
export interface PriceCapRow {
  id: string; region: string; product_code: string; cap_price: string; currency: string; effective_from: string; effective_to: string | null;
  source_reference: string; withdrawn: boolean; withdrawn_reason: string | null; current: boolean;
}
export interface Health {
  checked_at: string; database_bytes: number; tables: number; organizations: number; stations: number; people: number; people_suspended: number;
  people_unconfirmed: number; signups_7d: number; invitations_pending: number; invitations_expired: number; journals: number; audit_entries: number;
  audit_entries_24h: number; evidence_files: number; evidence_bytes: number; posting_queue: Record<string, number>; shifts: Record<string, number>;
  cases: Record<string, number>; suspended_people: { id: string; email: string; name: string }[];
}
export interface Trends {
  currency: string;
  months: { month: string; new_organizations: number; organizations: number; stations: number; invoiced: string; received: string }[];
  days: { day: string; shifts: number; journals: number; changes: number; requests: number }[];
  statuses: { status: string; organizations: number }[];
  plans: { plan: string; organizations: number; stations: number }[];
  regions: { region: string; stations: number }[];
}
export interface TeamRow { email: string; added_at: string; name: string | null; active: boolean; is_self: boolean }
export interface MyTicket { ticket_no: string; subject: string; status: string; created_at: string; replies: { body: string; created_at: string }[] }

export function platformQuery<T>(key: string, fn: string, args: Record<string, unknown> = {}) {
  return { queryKey: ["platform", key, args] as const, queryFn: () => rpc<T>(fn, args) };
}

export const label = (value: string): string => {
  const text = value.replace(/_/g, " ");
  return text.charAt(0).toUpperCase() + text.slice(1);
};

export const PRODUCT_NAME: Record<string, string> = { PMS: "Petrol", AGO: "Diesel", IK: "Kerosene" };
export const METHOD_OPTIONS = [
  { value: "bank_transfer", label: "Bank transfer" }, { value: "cheque", label: "Cheque" },
  { value: "mobile_money", label: "Mobile money" }, { value: "cash", label: "Cash" },
];
export const PRIORITY_OPTIONS = ["low", "normal", "high", "urgent"].map((v) => ({ value: v, label: label(v) }));
export const TICKET_STATUS_OPTIONS = ["open", "in_progress", "waiting_customer", "resolved", "closed"].map((v) => ({ value: v, label: label(v) }));
export const SUBSCRIPTION_STATUS_OPTIONS = ["trial", "active", "grace", "expired", "cancelled"].map((v) => ({ value: v, label: label(v) }));

/** Storage size for display only. */
export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  const units = ["KB", "MB", "GB", "TB"];
  let value = bytes / 1024;
  let unit = 0;
  while (value >= 1024 && unit < units.length - 1) { value /= 1024; unit += 1; }
  return `${value.toFixed(value >= 100 ? 0 : 1)} ${units[unit] ?? "KB"}`;
}
