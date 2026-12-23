import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const api = vi.hoisted(() => ({
  getSession: vi.fn(), getUser: vi.fn(), getClaims: vi.fn(), onAuthStateChange: vi.fn(), signOut: vi.fn(),
  enroll: vi.fn(), challengeAndVerify: vi.fn(), unenroll: vi.fn(), from: vi.fn(), rpc: vi.fn(),
}));

vi.mock("@/integrations/supabase/client", () => ({
  supabase: {
    auth: { ...api, mfa: { enroll: api.enroll, challengeAndVerify: api.challengeAndVerify, unenroll: api.unenroll } },
    from: api.from,
    rpc: api.rpc,
  },
}));

import { AuthenticatorGate } from "@/components/app/authenticator-gate";
import { AuthenticatorDevices } from "@/components/app/authenticator-devices";
import { WorkspaceProvider } from "@/lib/workspace";
import { beginBackupAuthenticatorSetup, cancelAuthenticatorSetup, readMfaStatus, removeReplacedAuthenticator } from "@/lib/owner-mfa";

let level: "aal1" | "aal2";
let owner: boolean;
let factors: { id: string; status: "unverified" | "verified"; factor_type: "totp"; friendly_name?: string }[];
const user = { id: "user", email: "fixture@example.org", fullName: "Test account" };
const factor = { id: "factor", status: "verified", factor_type: "totp" } as const;

beforeEach(() => {
  level = "aal1";
  owner = true;
  factors = [];
  api.getSession.mockImplementation(async () => ({
    data: { session: { user: { id: user.id }, access_token: level } }, error: null,
  }));
  api.getUser.mockImplementation(async () => ({ data: { user: { id: user.id, factors } }, error: null }));
  api.getClaims.mockImplementation(async (token: string) => ({ data: { claims: { sub: user.id, aal: token } }, error: null }));
  api.onAuthStateChange.mockReturnValue({ data: { subscription: { unsubscribe: vi.fn() } } });
  api.from.mockImplementation((table: string) => {
    const data = table === "organization_members" ? [{
      organizations: { id: "org", name: "Test organization", currency_code: "TZS", timezone: "Africa/Dar_es_Salaam" },
    }] : [];
    const result = Promise.resolve({ data, error: null });
    const query = Object.assign(result, { select: () => query, eq: () => query, order: () => query });
    return query;
  });
  api.rpc.mockImplementation(async (name: string) => ({
    data: name === "my_access" ? {
      member_id: "member", grants: [{ id: "grant", role_key: owner ? "organization_owner" : "station_manager", permissions: [] }],
    } : false,
    error: null,
  }));
});

afterEach(() => {
  cleanup();
  localStorage.clear();
  vi.resetAllMocks();
});

function renderWorkspace() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(<QueryClientProvider client={client}>
    <AuthenticatorGate userId={user.id}>
      <WorkspaceProvider user={user}><h1>Protected workspace</h1></WorkspaceProvider>
    </AuthenticatorGate>
  </QueryClientProvider>);
  return client;
}

function renderDevices() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(<QueryClientProvider client={client}>
    <AuthenticatorGate userId={user.id}>
      <AuthenticatorDevices userId={user.id} onClose={vi.fn()} />
    </AuthenticatorGate>
  </QueryClientProvider>);
}

describe("authenticator steps", () => {
  it("requires owners to verify setup before loading workspace records and keeps the setup key out of the query cache", async () => {
    const setupKey = "TEST-SETUP-KEY";
    api.enroll.mockResolvedValue({ data: { id: "factor", totp: { qr_code: "data:image/svg+xml;utf-8,<svg/>", secret: setupKey } }, error: null });
    api.challengeAndVerify.mockImplementation(async () => {
      level = "aal2";
      factors = [factor];
      return { error: null };
    });
    const client = renderWorkspace();
    const start = await screen.findByRole("button", { name: "Set up authenticator" });
    expect(screen.queryByText("Protected workspace")).not.toBeInTheDocument();
    expect(api.from.mock.calls.map(([name]) => name)).toEqual(["organization_members"]);
    expect(api.enroll).not.toHaveBeenCalled();
    fireEvent.click(start);
    const input = await screen.findByLabelText("Six-digit code");
    expect(screen.getByText(setupKey)).toBeInTheDocument();
    expect(JSON.stringify(client.getQueriesData({}))).not.toContain(setupKey);
    expect(JSON.stringify(localStorage)).not.toContain(setupKey);
    fireEvent.change(input, { target: { value: "012345" } });
    fireEvent.click(screen.getByRole("button", { name: "Verify and continue" }));
    expect(await screen.findByText("Protected workspace")).toBeVisible();
    expect(api.challengeAndVerify).toHaveBeenCalledExactlyOnceWith({ factorId: "factor", code: "012345" });
    expect(screen.queryByText(setupKey)).not.toBeInTheDocument();
  });

  it("keeps an enrolled account in the code prompt when verification is rejected", async () => {
    factors = [factor];
    api.challengeAndVerify.mockResolvedValue({ error: new Error("Invalid code from provider") });
    renderWorkspace();
    fireEvent.change(await screen.findByLabelText("Six-digit code"), { target: { value: "123456" } });
    fireEvent.click(screen.getByRole("button", { name: "Verify and continue" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Could not verify the code");
    expect(screen.queryByText("Protected workspace")).not.toBeInTheDocument();
    expect(api.from).not.toHaveBeenCalled();
  });

  it("allows an unenrolled staff account through its existing sign-in flow", async () => {
    owner = false;
    renderWorkspace();
    expect(await screen.findByText("Protected workspace")).toBeVisible();
    expect(api.enroll).not.toHaveBeenCalled();
  });

  it("requires setup when an owner has a stale verified-session claim and no verified factor", async () => {
    level = "aal2";
    factors = [{ ...factor, status: "unverified" }];
    renderWorkspace();
    expect(await screen.findByRole("heading", { name: "Set up two-step verification" })).toBeVisible();
    expect(screen.queryByText("Protected workspace")).not.toBeInTheDocument();
  });

  it("offers retry when assurance cannot be verified and keeps private routes closed", async () => {
    api.getClaims.mockResolvedValueOnce({ data: null, error: new Error("Unavailable") });
    owner = false;
    renderWorkspace();
    expect(await screen.findByRole("alert")).toHaveTextContent("We could not verify your sign-in");
    expect(api.from).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole("button", { name: "Try again" }));
    expect(await screen.findByText("Protected workspace")).toBeVisible();
  });

  it("cancels only the specified pending authenticator", async () => {
    factors = [factor, { ...factor, id: "pending", status: "unverified" }];
    api.unenroll.mockResolvedValue({ error: null });
    await cancelAuthenticatorSetup(user.id, "pending");
    await cancelAuthenticatorSetup(user.id, "factor");
    expect(api.unenroll).toHaveBeenCalledExactlyOnceWith({ factorId: "pending" });
  });

  it("rejects an assurance check attached to another account", async () => {
    api.getClaims.mockResolvedValue({ data: { claims: { sub: "other", aal: "aal2" } }, error: null });
    await expect(readMfaStatus(user.id)).rejects.toThrow("MFA status unavailable");
    await waitFor(() => expect(api.getUser).toHaveBeenCalledWith("aal1"));
  });
});

describe("lost-device recovery", () => {
  it("accepts a code from the selected verified backup at sign-in", async () => {
    factors = [
      { ...factor, friendly_name: "Lost phone" },
      { ...factor, id: "backup", friendly_name: "Backup tablet" },
      { ...factor, id: "pending", status: "unverified", friendly_name: "Pending setup" },
    ];
    api.challengeAndVerify.mockImplementation(async () => {
      level = "aal2";
      return { error: null };
    });
    renderWorkspace();
    const picker = await screen.findByRole("combobox", { name: "Authenticator" });
    expect(within(picker).queryByRole("option", { name: "Pending setup" })).not.toBeInTheDocument();
    fireEvent.change(picker, { target: { value: "backup" } });
    fireEvent.change(screen.getByLabelText("Six-digit code"), { target: { value: "012345" } });
    fireEvent.click(screen.getByRole("button", { name: "Verify and continue" }));
    expect(await screen.findByText("Protected workspace")).toBeVisible();
    expect(api.challengeAndVerify).toHaveBeenCalledExactlyOnceWith({ factorId: "backup", code: "012345" });
  });

  it("offers support guidance without opening the workspace when verification is unavailable", async () => {
    factors = [factor];
    renderWorkspace();
    fireEvent.click(await screen.findByText("Lost your authenticator device?"));
    expect(screen.getByText(/contact GoFuel support through your usual channel/)).toBeVisible();
    expect(screen.queryByText("Protected workspace")).not.toBeInTheDocument();
    expect(api.enroll).not.toHaveBeenCalled();
    expect(api.unenroll).not.toHaveBeenCalled();
  });

  it("verifies a replacement and asks for separate confirmation before removing the lost factor", async () => {
    level = "aal2";
    factors = [{ ...factor, friendly_name: "Lost phone" }];
    api.enroll.mockResolvedValue({ data: { id: "new", totp: { qr_code: "", secret: "TEST-SETUP-KEY" } }, error: null });
    api.challengeAndVerify
      .mockResolvedValueOnce({ error: new Error("Invalid code") })
      .mockImplementationOnce(async () => {
        factors.push({ ...factor, id: "new", friendly_name: "Replacement phone" });
        return { error: null };
      });
    api.unenroll.mockImplementation(async ({ factorId }) => {
      factors = factors.filter((item) => item.id !== factorId);
      return { error: null };
    });
    renderDevices();
    fireEvent.click(await screen.findByRole("button", { name: "Replace" }));
    fireEvent.change(screen.getByLabelText("Name for the new authenticator"), { target: { value: "Replacement phone" } });
    fireEvent.click(screen.getByRole("button", { name: "Set up authenticator" }));
    fireEvent.change(await screen.findByLabelText("Six-digit code"), { target: { value: "999999" } });
    fireEvent.click(screen.getByRole("button", { name: "Verify and continue" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Could not verify the code");
    expect(api.unenroll).not.toHaveBeenCalled();
    fireEvent.change(screen.getByLabelText("Six-digit code"), { target: { value: "012345" } });
    fireEvent.click(screen.getByRole("button", { name: "Verify and continue" }));
    const remove = await screen.findByRole("button", { name: "Remove lost authenticator" });
    expect(screen.queryByText("TEST-SETUP-KEY")).not.toBeInTheDocument();
    expect(api.unenroll).not.toHaveBeenCalled();
    fireEvent.click(remove);
    expect(await screen.findByRole("status")).toHaveTextContent("Lost authenticator removed");
    expect(screen.getByText("Replacement phone")).toBeVisible();
    expect(api.enroll).toHaveBeenCalledExactlyOnceWith({ factorType: "totp", issuer: "GoFuel", friendlyName: "Replacement phone" });
    expect(api.unenroll).toHaveBeenCalledExactlyOnceWith({ factorId: "factor" });
  });

  it("requires AAL2 to add a backup and refuses deletion when the replacement is unverified or missing", async () => {
    factors = [factor];
    await expect(beginBackupAuthenticatorSetup(user.id, "Backup")).rejects.toThrow("Verify your session first");
    expect(api.enroll).not.toHaveBeenCalled();
    level = "aal2";
    factors.push({ ...factor, id: "pending", status: "unverified" });
    await expect(removeReplacedAuthenticator(user.id, "factor", "pending")).rejects.toThrow("A verified replacement is required");
    await expect(removeReplacedAuthenticator(user.id, "factor", "missing")).rejects.toThrow("A verified replacement is required");
    await expect(removeReplacedAuthenticator(user.id, "factor", "factor")).rejects.toThrow("A verified replacement is required");
    expect(api.unenroll).not.toHaveBeenCalled();
  });
});
