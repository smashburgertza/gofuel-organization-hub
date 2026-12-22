import { useId } from "react";
import { Plus, Trash2 } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  emptyProcurementLine,
  procurementLineErrors,
  type PriceMode,
  type ProcurementLineDraft,
} from "@/lib/procurement-line-draft";

interface ProductOption {
  id: string;
  label: string;
}

/** Controlled editor shared by future purchase-request, quotation and order forms.
 * It deliberately does not fetch, save, calculate totals or assume a server contract.
 */
export function ProcurementLineEditor({
  lines,
  products,
  onChange,
  priceMode = "optional",
  unitPriceLabel = "Unit price",
  currency,
  disabled = false,
  showErrors = false,
}: {
  lines: readonly ProcurementLineDraft[];
  products: readonly ProductOption[];
  onChange: (lines: ProcurementLineDraft[]) => void;
  priceMode?: PriceMode;
  unitPriceLabel?: string;
  currency: string;
  disabled?: boolean;
  showErrors?: boolean;
}) {
  const id = useId();
  const update = (key: string, values: Partial<Omit<ProcurementLineDraft, "key">>) => {
    onChange(lines.map((line) => (line.key === key ? { ...line, ...values } : line)));
  };
  return (
    <section aria-labelledby={`${id}-heading`} className="space-y-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h3 id={`${id}-heading`} className="font-semibold">
          Fuel products
        </h3>
        <Button
          type="button"
          variant="outline"
          disabled={disabled || products.length === 0}
          onClick={() => onChange([...lines, emptyProcurementLine(crypto.randomUUID())])}
          className="min-h-11"
        >
          <Plus aria-hidden="true" /> Add product
        </Button>
      </div>
      {products.length === 0 && (
        <p className="text-sm text-muted-foreground">
          No fuel products are available in the selected scope.
        </p>
      )}
      {lines.length === 0 && showErrors && (
        <p role="alert" className="text-sm text-destructive">
          Add at least one fuel product.
        </p>
      )}
      {lines.map((line, index) => {
        const prefix = `${id}-${line.key}`;
        const errors = showErrors
          ? procurementLineErrors(
              line,
              products.map((product) => product.id),
              priceMode,
            )
          : {};
        const available = products.some((product) => product.id === line.productId);
        return (
          <fieldset
            key={line.key}
            disabled={disabled}
            className="min-w-0 space-y-3 rounded-lg border p-3"
          >
            <legend className="px-1 text-sm font-semibold">Product {index + 1}</legend>
            <div className="grid gap-3 sm:grid-cols-2">
              <div className="min-w-0 space-y-1 sm:col-span-2">
                <Label htmlFor={`${prefix}-product`}>Fuel product</Label>
                <select
                  id={`${prefix}-product`}
                  value={line.productId}
                  onChange={(event) => update(line.key, { productId: event.target.value })}
                  aria-invalid={!!errors.productId}
                  aria-describedby={errors.productId ? `${prefix}-product-error` : undefined}
                  className="min-h-11 w-full rounded-md border border-input bg-background px-3 text-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
                >
                  <option value="">Choose a fuel product</option>
                  {!available && line.productId && (
                    <option value={line.productId} disabled>
                      Previously selected product is unavailable
                    </option>
                  )}
                  {products.map((product) => (
                    <option value={product.id} key={product.id}>
                      {product.label}
                    </option>
                  ))}
                </select>
                {errors.productId && (
                  <p id={`${prefix}-product-error`} className="text-xs text-destructive">
                    {errors.productId}
                  </p>
                )}
              </div>
              <div className="space-y-1">
                <Label htmlFor={`${prefix}-quantity`}>Quantity (L)</Label>
                <Input
                  id={`${prefix}-quantity`}
                  inputMode="decimal"
                  value={line.quantity}
                  onChange={(event) => update(line.key, { quantity: event.target.value })}
                  aria-invalid={!!errors.quantity}
                  aria-describedby={errors.quantity ? `${prefix}-quantity-error` : undefined}
                  className="min-h-11"
                />
                {errors.quantity && (
                  <p id={`${prefix}-quantity-error`} className="text-xs text-destructive">
                    {errors.quantity}
                  </p>
                )}
              </div>
              {priceMode !== "hidden" && (
                <div className="space-y-1">
                  <Label htmlFor={`${prefix}-price`}>
                    {unitPriceLabel} ({currency}/L){priceMode === "optional" ? " — optional" : ""}
                  </Label>
                  <Input
                    id={`${prefix}-price`}
                    inputMode="decimal"
                    value={line.unitPrice}
                    onChange={(event) => update(line.key, { unitPrice: event.target.value })}
                    aria-invalid={!!errors.unitPrice}
                    aria-describedby={errors.unitPrice ? `${prefix}-price-error` : undefined}
                    className="min-h-11"
                  />
                  {errors.unitPrice && (
                    <p id={`${prefix}-price-error`} className="text-xs text-destructive">
                      {errors.unitPrice}
                    </p>
                  )}
                </div>
              )}
            </div>
            <div className="flex justify-end">
              <Button
                type="button"
                variant="ghost"
                disabled={disabled}
                aria-label={`Remove product ${index + 1}`}
                onClick={() => onChange(lines.filter((item) => item.key !== line.key))}
                className="min-h-11"
              >
                <Trash2 aria-hidden="true" /> Remove
              </Button>
            </div>
          </fieldset>
        );
      })}
    </section>
  );
}
