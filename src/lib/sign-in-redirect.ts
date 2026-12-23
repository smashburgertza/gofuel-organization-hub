const RELATIVE_ORIGIN = "https://gofuel.invalid";

/** Resolve a return path using the same URL rules as browser navigation. */
export function signInReturnPath(value: unknown): string | undefined {
  if (typeof value !== "string" || !value.startsWith("/") || value.startsWith("//") || /[\\\u0000-\u001f\u007f]/u.test(value)) return undefined;
  const url = new URL(value, RELATIVE_ORIGIN);
  if (url.origin !== RELATIVE_ORIGIN || url.pathname.startsWith("//")) return undefined;
  try {
    if (/^\/auth\/?$/i.test(decodeURIComponent(url.pathname))) return undefined;
  } catch {
    return undefined;
  }
  return url.pathname + url.search + url.hash;
}
