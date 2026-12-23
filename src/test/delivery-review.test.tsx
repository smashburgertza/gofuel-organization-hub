import { fireEvent, render, screen, within } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

import { DecideButtons } from "@/components/app/ops";
import { DeliveryReview, type DeliveryReviewRow } from "@/components/app/delivery-review";

const row: DeliveryReviewRow = {
  id: "delivery-1",
  station_id: "station-1",
  tank_id: "tank-1",
  delivery_note_number: "DN-101",
  supplier_name: "Sample Fuel",
  supplier_reference: "PO-008",
  ordered_litres: "1025.125",
  declared_litres: "1000.000",
  measured_litres: "999.875",
  variance_litres: "-0.125",
  measurement_status: "measured",
  unverified_reason: null,
  safety_exception: false,
  status: "approved",
  finished_at: null,
  recorded_by: null,
  decision_reason: null,
};

function renderReview(rows: DeliveryReviewRow[]) {
  render(<DeliveryReview rows={rows} tankName={() => "TEST T1"} recordedBy={() => "Test recorder"}
    timeZone="Africa/Dar_es_Salaam" limit={200} actions={() => null} />);
}

describe("delivery review", () => {
  it("shows the recorded order quantity separately from the delivery note and the server's variance", () => {
    renderReview([row]);
    const card = within(screen.getByRole("article"));
    expect(card.getByText("Supplier reference: PO-008")).toBeInTheDocument();
    expect(card.getByText("1,025.125")).toBeInTheDocument();
    expect(card.getByText("1,000")).toBeInTheDocument();
    expect(card.getByText("999.875")).toBeInTheDocument();
    expect(card.getByText("-0.125")).toBeInTheDocument();
    expect(within(screen.getByRole("table")).getByRole("columnheader", { name: "Measured vs note (L)" })).toBeInTheDocument();
  });

  it("filters loaded delivery decisions and exceptions together", () => {
    renderReview([
      row,
      { ...row, id: "recorded", delivery_note_number: "DN-201", status: "recorded", safety_exception: true },
      { ...row, id: "recorded-2", delivery_note_number: "DN-202", status: "recorded" },
      { ...row, id: "rejected", delivery_note_number: "DN-203", status: "rejected", measurement_status: "unverified" },
    ]);
    fireEvent.click(screen.getByRole("button", { name: "Awaiting review (2)" }));
    expect(screen.getByRole("status")).toHaveTextContent("Showing 2 of 4");
    fireEvent.click(screen.getByRole("checkbox", { name: "Measurement or capacity exceptions" }));
    expect(screen.getByRole("status")).toHaveTextContent("Showing 1 of 4");
    expect(within(screen.getByRole("article")).getByText("DN-201")).toBeInTheDocument();
    expect(within(screen.getByRole("article")).getByText("Above safe capacity")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Clear filters" }));
    expect(screen.getByRole("status")).toHaveTextContent("Showing 4 of 4");
  });

  it("prevents approval of a capacity exception while preserving rejection", () => {
    const onDecide = vi.fn();
    render(<DecideButtons onDecide={onDecide} pending={false} approveDisabled />);
    const approve = screen.getByRole("button", { name: "Approve" });
    expect(approve).toBeDisabled();
    expect(screen.getByRole("button", { name: "Reject" })).toBeEnabled();
    fireEvent.click(approve);
    expect(onDecide).not.toHaveBeenCalled();
  });

  it("searches supplier, delivery note and references and can isolate missing order details", () => {
    renderReview([
      row,
      { ...row, id: "delivery-2", delivery_note_number: "DN-102", ordered_litres: null },
      { ...row, id: "delivery-3", delivery_note_number: "DN-103", supplier_reference: null },
      { ...row, id: "delivery-4", delivery_note_number: "DN-104", supplier_reference: "PO-099", ordered_litres: "0.000" },
    ]);
    const search = screen.getByRole("searchbox", { name: "Find deliveries" });
    const result = screen.getByRole("status");
    expect(result).toHaveTextContent("Showing 4 of 4");
    fireEvent.change(search, { target: { value: "  SAMPLE  po-008 " } });
    expect(result).toHaveTextContent("Showing 2 of 4");
    fireEvent.click(screen.getByRole("checkbox", { name: "Missing reference or ordered quantity" }));
    expect(result).toHaveTextContent("Showing 1 of 4");
    expect(within(screen.getByRole("article")).getByText("DN-102")).toBeInTheDocument();
    fireEvent.change(search, { target: { value: "dn-103" } });
    expect(within(screen.getByRole("article")).getByText("Supplier reference: Not recorded")).toBeInTheDocument();
    fireEvent.change(search, { target: { value: "dn-104" } });
    expect(screen.getByText("No deliveries match these filters.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Clear filters" }));
    expect(search).toHaveValue("");
    expect(result).toHaveTextContent("Showing 4 of 4");
  });
});
