import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { FormDialog } from "@/components/app/ops";
import { scanDocumentText } from "@/lib/smart-scan";

describe("Smart Scan", () => {
  it("suggests labelled delivery values with exact decimal text and skips tank readings", () => {
    const result = scanDocumentText("delivery", "Delivery note no.: DN-4\nSupplier: Kifaru Fuels\nDeclared litres: 1,250.050 L\nTank reading before: 120");
    expect(result.suggestions.map(({ name, value }) => [name, value])).toEqual([
      ["note", "DN-4"], ["supplier", "Kifaru Fuels"], ["declared", "1250.050"],
    ]);
  });

  it("leaves conflicting references, ambiguous dates and mismatched currencies for manual review", () => {
    const result = scanDocumentText("supplierInvoice", "Invoice no: INV-7\nInvoice number: INV-8\nInvoice date: 01/02/2026\nTotal including tax: USD 20.50", "TZS");
    expect(result.suggestions).toEqual([]);
    expect(result.unresolved).toEqual(["Invoice number", "Invoice date", "Total including tax"]);
    expect(scanDocumentText("supplierInvoice", "Subtotal: 900\nTotal including tax: TZS 1,000.25", "TZS").suggestions)
      .toEqual([{ name: "amount", label: "Total including tax", value: "1000.25" }]);
  });

  it("fills only empty form fields after review and leaves submission to the user", () => {
    const submit = vi.fn();
    render(<FormDialog open onOpenChange={() => {}} pending={false} onSubmit={submit} title="Record a delivery" description="Review the note."
      smartScan={{ kind: "delivery" }} initial={{ note: "Already entered" }}
      fields={[{ name: "note", label: "Note number", required: true }, { name: "declared", label: "Declared quantity", type: "decimal", required: true }]} />);
    fireEvent.click(screen.getByText("Smart Scan · review document"));
    fireEvent.change(screen.getByLabelText("Pasted document text"), {
      target: { value: "Delivery note number: DN-4\nDeclared litres: 1,250.050" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Find fields" }));
    expect(screen.getByLabelText("Declared quantity")).toHaveValue("");
    fireEvent.click(screen.getByRole("button", { name: "Fill empty fields" }));
    expect(screen.getByLabelText("Note number")).toHaveValue("Already entered");
    expect(screen.getByLabelText("Declared quantity")).toHaveValue("1250.050");
    expect(submit).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole("button", { name: "Save" }));
    expect(submit).toHaveBeenCalledWith({ note: "Already entered", declared: "1250.050" });
  });
});
