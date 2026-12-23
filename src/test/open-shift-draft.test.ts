import { webcrypto } from "node:crypto";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { clearLegacyShiftDrafts, sealShiftDraft, unsealShiftDraft } from "@/lib/open-shift-draft";

const scope = { userId: "user", organizationId: "org", stationId: "station", businessDate: "2026-12-22" };
const fields = {
  key: "00000000-0000-4000-8000-000000000001",
  templateId: "00000000-0000-4000-8000-000000000002",
  excluded: ["00000000-0000-4000-8000-000000000003"],
  tanks: { "00000000-0000-4000-8000-000000000004": "628.05" },
};
const now = Date.UTC(2026, 11, 22, 8);
const eightHours = 8 * 60 * 60 * 1000;

describe("Open Shift drafts", () => {
  beforeEach(() => vi.stubGlobal("crypto", webcrypto));
  afterEach(() => vi.unstubAllGlobals());

  it("round-trips only explicitly supported fields with a non-exportable key", async () => {
    const fullForm = {
      ...fields,
      name: "Custom shift", staff: [{ person_name: "Someone" }], float: "1400",
      floatNote: "Cash detail", notes: "Private note", confirmed: true, metersConfirmed: true, step: 5,
    };
    const draft = await sealShiftDraft(scope, fullForm, now);
    expect(draft.key.extractable).toBe(false);
    expect(await unsealShiftDraft(scope, draft, now)).toEqual(fields);
  });

  it.each([
    { userId: "other-user" },
    { organizationId: "other-org" },
    { stationId: "other-station" },
    { businessDate: "2026-12-23" },
  ])("refuses to restore in another scope (%j)", async (override) => {
    const draft = await sealShiftDraft(scope, fields, now);
    expect(await unsealShiftDraft({ ...scope, ...override }, draft, now)).toBeNull();
  });

  it("expires after eight hours and rejects modified expiry, version or ciphertext", async () => {
    const draft = await sealShiftDraft(scope, fields, now);
    expect(await unsealShiftDraft(scope, draft, now + eightHours - 1)).toEqual(fields);
    expect(await unsealShiftDraft(scope, draft, now + eightHours)).toBeNull();
    expect(await unsealShiftDraft(scope, { ...draft, expiresAt: draft.expiresAt + 1 }, now)).toBeNull();
    expect(await unsealShiftDraft(scope, { ...draft, version: "other-version" }, now)).toBeNull();
    const damaged = new Uint8Array(draft.ciphertext.slice(0));
    damaged[0] = damaged[0]! ^ 1;
    expect(await unsealShiftDraft(scope, { ...draft, ciphertext: damaged.buffer }, now)).toBeNull();
  });

  it("rejects invalid drafts and removes old plaintext entries without changing other storage", async () => {
    await expect(sealShiftDraft(scope, { ...fields, tanks: { bad: "abc" } }, now)).rejects.toThrow("Invalid shift draft");
    localStorage.setItem("gofuel.open-shift.user.station.old", "old plaintext");
    localStorage.setItem("gofuel.open-shift.user.station.new", "old plaintext");
    localStorage.setItem("gofuel.language.user", "sw");
    clearLegacyShiftDrafts(localStorage);
    expect(localStorage.getItem("gofuel.open-shift.user.station.old")).toBeNull();
    expect(localStorage.getItem("gofuel.open-shift.user.station.new")).toBeNull();
    expect(localStorage.getItem("gofuel.language.user")).toBe("sw");
    localStorage.removeItem("gofuel.language.user");
  });
});
