import { fireEvent, render, screen, within } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { ApprovalQueue } from "@/components/app/approval-queue";
import { parseApprovalFilter } from "@/lib/approval-queue";
import type { PendingItem } from "@/lib/money";

const item: PendingItem = {
  id: "1",
  subject: "expense",
  title: "Test expense",
  date: "2026-12-22",
  detail: "Generator fuel",
  station_name: "Station A",
  created_by: "Test recorder",
  amount: "1234567890123456.78",
  state: "submitted",
  can_decide: true,
  can_post: false,
  is_mine: false,
  approvals: 0,
  approvals_needed: 2,
};
const ready: PendingItem = {
  ...item,
  id: "2",
  title: "Ready expense",
  state: "approved",
  can_decide: false,
  can_post: true,
};
const own: PendingItem = {
  ...item,
  id: "3",
  title: "My expense",
  is_mine: true,
  can_decide: false,
};
const unsupported: PendingItem = {
  ...item,
  id: "4",
  title: "Unknown subject",
  subject: "future",
  state: "approved",
  can_decide: false,
  can_post: true,
};

function setup(rows = [item, ready, own, unsupported], pending = false) {
  const onDecide = vi.fn();
  const onPost = vi.fn();
  render(
    <ApprovalQueue
      rows={rows}
      currency="TZS"
      pending={pending}
      onDecide={onDecide}
      onPost={onPost}
    />,
  );
  return { onDecide, onPost };
}

describe("Approval queue", () => {
  it("validates bookmarked queue filters and safely defaults unknown values", () => {
    expect(parseApprovalFilter("decision")).toBe("decision");
    expect(parseApprovalFilter("posting")).toBe("posting");
    expect(parseApprovalFilter("unrecognized")).toBe("all");
    expect(parseApprovalFilter(["decision"])).toBe("all");
  });
  it("filters using the checked RPC's eligibility flags and supported actions", () => {
    setup();
    fireEvent.click(screen.getByRole("button", { name: "My decisions (1)" }));
    expect(screen.getByRole("status")).toHaveTextContent("Showing 1 of 4");
    expect(screen.getByText("Test expense")).toBeInTheDocument();
    expect(screen.getByText("TZS 1,234,567,890,123,456.78")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Ready to post (1)" }));
    expect(screen.getByText("Ready expense")).toBeInTheDocument();
    expect(screen.queryByText("Unknown subject")).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "No action for you (2)" }));
    expect(screen.getByText("My expense")).toBeInTheDocument();
    expect(screen.getByText("Unknown subject")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Approve" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Post" })).not.toBeInTheDocument();
  });
  it("combines search with the filter and shows the exact record for an action", () => {
    const { onDecide, onPost } = setup();
    fireEvent.change(screen.getByRole("searchbox"), { target: { value: " STATION  generator " } });
    expect(screen.getByRole("status")).toHaveTextContent("Showing 4 of 4");
    fireEvent.click(screen.getByRole("button", { name: "My decisions (1)" }));
    fireEvent.click(screen.getByRole("button", { name: "Approve" }));
    expect(onDecide).toHaveBeenCalledWith(item, true, "");
    fireEvent.click(screen.getByRole("button", { name: "Ready to post (1)" }));
    fireEvent.click(screen.getByRole("button", { name: "Post" }));
    expect(onPost).toHaveBeenCalledWith(ready);
    fireEvent.change(screen.getByRole("searchbox"), { target: { value: "not present" } });
    expect(screen.getByText("No records match this filter.")).toBeInTheDocument();
  });
  it("disables all active actions while a decision or posting is pending", () => {
    setup([item, ready], true);
    expect(screen.getByRole("button", { name: "Approve" })).toBeDisabled();
    expect(screen.getByRole("button", { name: "Reject" })).toBeDisabled();
    expect(screen.getByRole("button", { name: "Post" })).toBeDisabled();
    expect(within(screen.getByRole("list")).getAllByRole("listitem")).toHaveLength(2);
  });
  it("does not allow an inconsistent decision flag on an already approved record", () => {
    setup([{ ...ready, can_decide: true }]);
    expect(screen.queryByRole("button", { name: "Approve" })).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Post" })).toBeInTheDocument();
  });
  it("does not allow self-approval even if the display flag is inconsistent", () => {
    setup([{ ...own, can_decide: true }]);
    expect(screen.queryByRole("button", { name: "Approve" })).not.toBeInTheDocument();
  });
});
