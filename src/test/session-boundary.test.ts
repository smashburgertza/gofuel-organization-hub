import { describe, expect, it, vi } from "vitest";

import { observeSessionChange } from "@/lib/session-boundary";
import { signInReturnPath } from "@/lib/sign-in-redirect";

function sessionObserver() {
  const closeWorkspace = vi.fn();
  const refreshAccess = vi.fn();
  return { closeWorkspace, refreshAccess, onSession: observeSessionChange({ closeWorkspace, refreshAccess }) };
}

describe("browser session boundary", () => {
  it("keeps the workspace during a normal sign-in and same-user refresh", () => {
    const { onSession, closeWorkspace, refreshAccess } = sessionObserver();
    onSession("INITIAL_SESSION", null);
    onSession("SIGNED_IN", "user-a");
    onSession("TOKEN_REFRESHED", "user-a");
    onSession("USER_UPDATED", "user-a");
    expect(closeWorkspace).not.toHaveBeenCalled();
    expect(refreshAccess).toHaveBeenCalledTimes(2);
  });

  it("closes an existing workspace once on sign-out and ignores later events during exit", () => {
    const { onSession, closeWorkspace, refreshAccess } = sessionObserver();
    onSession("INITIAL_SESSION", "user-a");
    onSession("SIGNED_OUT", null);
    onSession("SIGNED_OUT", null);
    onSession("SIGNED_IN", "user-b");
    expect(closeWorkspace).toHaveBeenCalledTimes(1);
    expect(refreshAccess).not.toHaveBeenCalled();
  });

  it("closes the workspace when the browser switches accounts without an intervening logout", () => {
    const { onSession, closeWorkspace, refreshAccess } = sessionObserver();
    onSession("INITIAL_SESSION", "user-a");
    onSession("SIGNED_IN", "user-b");
    expect(closeWorkspace).toHaveBeenCalledTimes(1);
    expect(refreshAccess).not.toHaveBeenCalled();
  });
});

describe("sign-in return path", () => {
  it("keeps valid local routes, query parameters, and anchors", () => {
    expect(signInReturnPath("/invite/example-token")).toBe("/invite/example-token");
    expect(signInReturnPath("/dashboard?range=week#tasks")).toBe("/dashboard?range=week#tasks");
  });

  it.each([
    undefined, "", "https://example.org/", "//example.org/", "//[", "/\\example.org/",
    "/\t/example.org/", "/a/..//example.org", "/auth?mode=signup", "/%61uth",
  ])("refuses an unsafe or recursive destination (%s)", (target) => {
    expect(signInReturnPath(target)).toBeUndefined();
  });
});
