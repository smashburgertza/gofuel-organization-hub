import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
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
import { WorkspaceProvider } from "@/lib/workspace";
import { cancelAuthenticatorSetup, readMfaStatus } from "@/lib/owner-mfa";

let level: "aal1" | "aal2";
let owner: boolean;
let factors: { id: string; status: "unverified" | "verified"; factor_type: "totp" }[];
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
