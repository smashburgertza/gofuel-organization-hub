import type { PendingItem } from "@/lib/money";

export const decisionSubjects = [
  "expense",
  "cash_transfer",
  "supplier_payment",
  "difference_writeoff",
] as const;
export const postingSubjects = ["expense", "cash_transfer"] as const;

export function canDecideItem(item: PendingItem) {
  return (
    item.can_decide &&
    !item.is_mine &&
    (item.state === "submitted" || item.state === "pending") &&
    decisionSubjects.some((subject) => subject === item.subject)
  );
}

export function canPostItem(item: PendingItem) {
  return (
    item.can_post &&
    item.state === "approved" &&
    postingSubjects.some((subject) => subject === item.subject)
  );
}

export type ApprovalFilter = "all" | "decision" | "posting" | "other";

export function parseApprovalFilter(value: unknown): ApprovalFilter {
  return value === "decision" || value === "posting" || value === "other" ? value : "all";
}
