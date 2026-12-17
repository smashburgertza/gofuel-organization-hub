export const BUSINESS_TIMEZONE = "Africa/Dar_es_Salaam";

/** Today's business date (YYYY-MM-DD) in the operating timezone. */
export function businessToday(now: Date = new Date(), timeZone: string = BUSINESS_TIMEZONE): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone }).format(now);
}

export function isMonth(value: unknown): value is string {
  return typeof value === "string" && /^\d{4}-(0[1-9]|1[0-2])$/.test(value);
}

export function isIsoDate(value: unknown): value is string {
  return typeof value === "string" && /^\d{4}-\d{2}-\d{2}$/.test(value);
}

/** First and last reportable day of a month; the current month stops at today. */
export function monthRange(month: string, today: string = businessToday()): { from: string; to: string } {
  const [y, m] = month.split("-").map(Number);
  const year = y ?? 1970;
  const mon = m ?? 1;
  const lastDay = new Date(Date.UTC(year, mon, 0)).getUTCDate();
  const from = `${month}-01`;
  const last = `${month}-${String(lastDay).padStart(2, "0")}`;
  const to = today >= from && today < last ? today : last;
  return { from, to };
}

export function recentMonths(count: number, today: string = businessToday()): string[] {
  const [y, m] = today.split("-").map(Number);
  const out: string[] = [];
  let year = y ?? 1970;
  let mon = m ?? 1;
  for (let i = 0; i < count; i++) {
    out.push(`${year}-${String(mon).padStart(2, "0")}`);
    mon -= 1;
    if (mon === 0) {
      mon = 12;
      year -= 1;
    }
  }
  return out;
}

export function monthLabel(month: string, short = false): string {
  const [y, m] = month.split("-").map(Number);
  return new Intl.DateTimeFormat("en-GB", { month: short ? "short" : "long", year: short ? undefined : "numeric", timeZone: "UTC" }).format(
    new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, 1)),
  );
}
