import { describe, expect, it } from "vitest";

import { formIsDirty, type Field } from "@/components/app/ops";

describe("shared form safeguards", () => {
  const fields: Field[] = [{ name: "amount", label: "Amount" }, { name: "reason", label: "Reason" }];

  it("does not warn before a field changes", () => {
    expect(formIsDirty(fields, { amount: "100", reason: "" }, { amount: "100" })).toBe(false);
  });

  it("detects edits and clears the warning when the original value is restored", () => {
    expect(formIsDirty(fields, { amount: "125", reason: "" }, { amount: "100" })).toBe(true);
    expect(formIsDirty(fields, { amount: "100", reason: "" }, { amount: "100" })).toBe(false);
  });
});
