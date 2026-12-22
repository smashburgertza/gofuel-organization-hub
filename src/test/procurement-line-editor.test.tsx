import { useState } from "react";
import { fireEvent, render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { ProcurementLineEditor } from "@/components/app/procurement-line-editor";
import { emptyProcurementLine, procurementLineErrors } from "@/lib/procurement-line-draft";

const products = [
  { id: "diesel", label: "Diesel" },
  { id: "petrol", label: "Petrol" },
];
const valid = { key: "one", productId: "diesel", quantity: "1250.500", unitPrice: "2550.123456" };

function Harness({ disabled = false }: { disabled?: boolean }) {
  const [lines, setLines] = useState([emptyProcurementLine("first")]);
  return (
    <>
      <ProcurementLineEditor
        lines={lines}
        products={products}
        onChange={setLines}
        currency="TZS"
        priceMode="required"
        showErrors
        disabled={disabled}
      />
      <output aria-label="Draft values">{JSON.stringify(lines)}</output>
    </>
  );
}

describe("procurement line preparation", () => {
  it("preserves exact entered quantity and price text without rounding or totals", () => {
    render(<Harness />);
    fireEvent.change(screen.getByLabelText("Fuel product"), { target: { value: "diesel" } });
    fireEvent.change(screen.getByLabelText("Quantity (L)"), { target: { value: "1250.500" } });
    fireEvent.change(screen.getByLabelText("Unit price (TZS/L)"), {
      target: { value: "2550.123456" },
    });
    expect(screen.getByLabelText("Draft values")).toHaveTextContent('"quantity":"1250.500"');
    expect(screen.getByLabelText("Draft values")).toHaveTextContent('"unitPrice":"2550.123456"');
    expect(
      screen.queryByText("Enter a quantity greater than zero, for example 1250.5."),
    ).not.toBeInTheDocument();
  });
  it("adds and removes independent product lines without changing existing values", () => {
    render(<Harness />);
    fireEvent.change(screen.getByLabelText("Fuel product"), { target: { value: "diesel" } });
    fireEvent.click(screen.getByRole("button", { name: "Add product" }));
    fireEvent.change(
      within(screen.getByRole("group", { name: "Product 2" })).getByLabelText("Fuel product"),
      { target: { value: "petrol" } },
    );
    expect(screen.getByLabelText("Draft values")).toHaveTextContent('"productId":"diesel"');
    expect(screen.getByLabelText("Draft values")).toHaveTextContent('"productId":"petrol"');
    fireEvent.click(screen.getByRole("button", { name: "Remove product 1" }));
    expect(screen.getByLabelText("Draft values")).not.toHaveTextContent('"productId":"diesel"');
    expect(screen.getByLabelText("Draft values")).toHaveTextContent('"productId":"petrol"');
  });
  it("validates only input format, with no inferred price or invented availability", () => {
    expect(procurementLineErrors(valid, ["diesel"], "required")).toEqual({});
    expect(
      procurementLineErrors(
        { ...valid, quantity: "0.000", unitPrice: "1e3" },
        ["petrol"],
        "required",
      ),
    ).toEqual({
      productId: "Choose an available fuel product.",
      quantity: "Enter a quantity greater than zero, for example 1250.5.",
      unitPrice: "Enter a non-negative unit price, for example 2500.25.",
    });
    expect(procurementLineErrors({ ...valid, unitPrice: "" }, ["diesel"], "optional")).toEqual({});
    expect(procurementLineErrors({ ...valid, unitPrice: "" }, ["diesel"], "hidden")).toEqual({});
  });
  it("prevents editing and adding or removing lines during an external save", () => {
    render(<Harness disabled />);
    expect(screen.getByLabelText("Fuel product")).toBeDisabled();
    expect(screen.getByLabelText("Quantity (L)")).toBeDisabled();
    expect(screen.getByRole("button", { name: "Add product" })).toBeDisabled();
    expect(screen.getByRole("button", { name: "Remove product 1" })).toBeDisabled();
  });
});
