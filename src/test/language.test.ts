import { describe, expect, it } from "vitest";
import { messages, translate } from "@/lib/language";

describe("GoFuel operational language", () => {
  it("has English and Kiswahili text for each registered label", () => {
    for (const key of Object.keys(messages) as (keyof typeof messages)[]) {
      expect(translate("en", key).trim(), key).not.toBe("");
      expect(translate("sw", key).trim(), key).not.toBe("");
    }
  });
  it("uses the selected language for the shift actions", () => {
    expect(translate("en", "openShift")).toBe("Open shift");
    expect(translate("sw", "openShift")).toBe("Fungua zamu");
    expect(translate("sw", "submit")).toBe("Wasilisha ripoti");
  });
});
