import { isIsoDate } from "@/lib/dates";

export type ScanKind = "delivery" | "supplierInvoice";
type ScanField = { name: string; label: string; aliases: readonly string[]; type?: "litres" | "money" | "date" };

export const scanFields: Record<ScanKind, readonly ScanField[]> = {
  delivery: [
    { name: "note", label: "Delivery note number", aliases: ["delivery note number", "delivery note no"] },
    { name: "supplier", label: "Supplier name", aliases: ["supplier", "supplier name"] },
    { name: "supplier_reference", label: "Supplier reference", aliases: ["supplier reference", "purchase order number", "po number"] },
    { name: "ordered", label: "Ordered litres", aliases: ["ordered litres", "ordered quantity"], type: "litres" },
    { name: "declared", label: "Declared litres", aliases: ["declared litres", "declared quantity", "delivery note quantity"], type: "litres" },
  ],
  supplierInvoice: [
    { name: "number", label: "Invoice number", aliases: ["invoice number", "invoice no"] },
    { name: "date", label: "Invoice date", aliases: ["invoice date"], type: "date" },
    { name: "due", label: "Due date", aliases: ["due date"], type: "date" },
    { name: "amount", label: "Total including tax", aliases: ["total including tax", "invoice total including tax", "grand total including tax"], type: "money" },
    { name: "description", label: "Description", aliases: ["description", "invoice description"] },
  ],
};

function scanValue(value: string, type: ScanField["type"], currency?: string): string | null {
  if (!value) return null;
  if (type === "date") return isIsoDate(value) ? value : null;
  if (!type) return value;
  let amount = value;
  if (type === "litres") amount = amount.replace(/\s*(?:litres?|liters?|l)$/i, "");
  if (type === "money") {
    const match = /^([A-Z]{3})\s+(.+)$/i.exec(amount);
    if (match) {
      if (match[1]?.toUpperCase() !== currency || !match[2]) return null;
      amount = match[2];
    }
  }
  return /^(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d+)?$/.test(amount) ? amount.replace(/,/g, "") : null;
}

export function scanDocumentText(kind: ScanKind, text: string, currency?: string) {
  const lines = text.split(/\r?\n/).flatMap((line) => {
    const colon = line.indexOf(":");
    if (colon < 0) return [];
    return [{ label: line.slice(0, colon).trim().toLowerCase().replace(/\.$/, ""), value: line.slice(colon + 1).trim() }];
  });
  const suggestions: { name: string; label: string; value: string }[] = [];
  const unresolved: string[] = [];
  for (const field of scanFields[kind]) {
    const hits = lines.filter((line) => field.aliases.includes(line.label));
    if (!hits.length) continue;
    const values = new Set(hits.map((hit) => scanValue(hit.value, field.type, currency)));
    const value = values.size === 1 ? values.values().next().value : null;
    if (value) suggestions.push({ name: field.name, label: field.label, value });
    else unresolved.push(field.label);
  }
  return { suggestions, unresolved };
}
