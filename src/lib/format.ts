// Display helpers only. Official amounts arrive from the database as exact decimal text
// (for example "2438382710.00"); nothing here adds, subtracts or compares money.

function splitDecimal(value: string): { negative: boolean; int: string; frac: string } {
  const trimmed = value.trim();
  const negative = trimmed.startsWith("-");
  const body = negative ? trimmed.slice(1) : trimmed;
  const [intRaw = "0", frac = ""] = body.split(".");
  const int = intRaw.replace(/^0+(?=\d)/, "") || "0";
  return { negative, int, frac };
}

function group(int: string): string {
  return int.replace(/\B(?=(\d{3})+(?!\d))/g, ",");
}

/** Exact amount with thousands separators; cents are shown only when they are not zero. */
export function formatAmount(value: string | null | undefined): string {
  if (value === null || value === undefined || value === "") return "—";
  const { negative, int, frac } = splitDecimal(value);
  const cents = /^0*$/.test(frac) ? "" : `.${frac.padEnd(2, "0")}`;
  return `${negative ? "-" : ""}${group(int)}${cents}`;
}

export function formatMoney(value: string | null | undefined, currency = "TZS"): string {
  if (value === null || value === undefined || value === "") return "—";
  return currency ? `${currency} ${formatAmount(value)}` : formatAmount(value);
}

function scaled(int: bigint, power: number, decimals: number): string {
  const divisor = 10n ** BigInt(power);
  const factor = 10n ** BigInt(decimals);
  const q = (int * factor + divisor / 2n) / divisor;
  const whole = q / factor;
  const rest = (q % factor).toString().padStart(decimals, "0");
  return decimals > 0 ? `${group(whole.toString())}.${rest}` : group(whole.toString());
}

/** Shortened display (2.44B, 140.1M, 25K). An abbreviation for reading, never used in a calculation. */
export function formatCompact(value: string | null | undefined, currency = "TZS"): string {
  if (value === null || value === undefined || value === "") return "—";
  const { negative, int } = splitDecimal(value);
  const n = BigInt(int);
  let body: string;
  if (n >= 1_000_000_000n) body = `${scaled(n, 9, 2)}B`;
  else if (n >= 1_000_000n) body = `${scaled(n, 6, 1)}M`;
  else if (n >= 10_000n) body = `${scaled(n, 3, 0)}K`;
  else body = group(int);
  const text = `${negative && n > 0n ? "-" : ""}${body}`;
  return currency ? `${currency} ${text}` : text;
}

/** Quantity such as litres: grouped, with trailing zero decimals removed. */
export function formatQuantity(value: string | null | undefined): string {
  if (value === null || value === undefined || value === "") return "—";
  const { negative, int, frac } = splitDecimal(value);
  const trimmed = frac.replace(/0+$/, "");
  return `${negative ? "-" : ""}${group(int)}${trimmed ? `.${trimmed}` : ""}`;
}

export function formatCount(value: number): string {
  return group(String(Math.trunc(value)));
}

/** Percentage already rounded by the database. */
export function formatPct(value: string | null | undefined): string {
  if (value === null || value === undefined || value === "") return "—";
  return `${value}%`;
}

export function isNegative(value: string | null | undefined): boolean {
  return !!value && value.trim().startsWith("-") && /[1-9]/.test(value);
}

/** Approximate number for chart geometry only (bar heights, pie angles). Never shown as a figure. */
export function chartValue(value: string | null | undefined): number {
  const n = Number(value);
  return Number.isFinite(n) ? n : 0;
}

export function formatDateTime(iso: string | null | undefined, timeZone = "Africa/Dar_es_Salaam"): string {
  if (!iso) return "—";
  return new Intl.DateTimeFormat("en-GB", {
    timeZone, day: "2-digit", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit",
  }).format(new Date(iso));
}

export function formatDate(isoDate: string | null | undefined): string {
  if (!isoDate) return "—";
  const [y, m, d] = isoDate.slice(0, 10).split("-").map(Number);
  if (!y || !m || !d) return isoDate;
  return new Intl.DateTimeFormat("en-GB", { day: "2-digit", month: "short", year: "numeric", timeZone: "UTC" }).format(
    new Date(Date.UTC(y, m - 1, d)),
  );
}
