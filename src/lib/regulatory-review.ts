import { addDays } from "@/lib/ops";

export const REGULATORY_REVIEW_DAYS = 30;

export interface RegulatoryCap {
  id: string; product_id: string; region: string | null;
  cap_price: string; effective_from: string; effective_to: string | null; source_reference: string;
}

export function regulatoryWindow(from: string, to: string | null, today: string) {
  if (from > today) return "scheduled";
  if (to === null) return "no_end";
  if (to < today) return "ended";
  if (to === today) return "ends_today";
  if (to <= addDays(today, REGULATORY_REVIEW_DAYS)) return "ending";
  return "current";
}
