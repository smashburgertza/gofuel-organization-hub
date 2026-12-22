/** UI-only fuel purchase line. This is not an RPC payload or persisted database record. */
export interface ProcurementLineDraft {
  key: string;
  productId: string;
  quantity: string;
  unitPrice: string;
}

export type PriceMode = "hidden" | "optional" | "required";
export type LineErrors = Partial<Record<"productId" | "quantity" | "unitPrice", string>>;

const decimal = /^\d+(\.\d+)?$/;

export function emptyProcurementLine(key: string): ProcurementLineDraft {
  return { key, productId: "", quantity: "", unitPrice: "" };
}

/** Format checks only. Product eligibility, precision, prices and business rules remain server-validated. */
export function procurementLineErrors(
  line: ProcurementLineDraft,
  availableProductIds: readonly string[],
  priceMode: PriceMode,
): LineErrors {
  const errors: LineErrors = {};
  if (!line.productId || !availableProductIds.includes(line.productId)) {
    errors.productId = "Choose an available fuel product.";
  }
  if (!decimal.test(line.quantity) || !/[1-9]/.test(line.quantity)) {
    errors.quantity = "Enter a quantity greater than zero, for example 1250.5.";
  }
  if (
    priceMode !== "hidden" &&
    (line.unitPrice !== "" || priceMode === "required") &&
    !decimal.test(line.unitPrice)
  ) {
    errors.unitPrice = "Enter a non-negative unit price, for example 2500.25.";
  }
  return errors;
}
