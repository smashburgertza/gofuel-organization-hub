import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

const { from, rpc, useWorkspace } = vi.hoisted(() => ({
  from: vi.fn(),
  rpc: vi.fn(),
  useWorkspace: vi.fn(),
}));
vi.mock("@/lib/workspace", () => ({ useWorkspace }));
vi.mock("@/integrations/supabase/client", () => ({ supabase: { from, rpc } }));

import { Route as Users } from "@/routes/_authenticated/_app/settings.users";
import { Route as Roles } from "@/routes/_authenticated/_app/settings.roles";

function renderRoute(Page: NonNullable<typeof Users.options.component>) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(<QueryClientProvider client={client}><Page /></QueryClientProvider>);
}

afterEach(() => {
  cleanup();
  vi.resetAllMocks();
});

describe("team access screens", () => {
  it.each([
    [Users.options.component!, "Team access is restricted"],
    [Roles.options.component!, "Role review is restricted"],
  ] as const)("opens a restricted view without requesting access data", (Page, message) => {
    useWorkspace.mockReturnValue({ can: () => false, canAnywhere: () => false });
    renderRoute(Page);
    expect(screen.getByText(message)).toBeVisible();
    expect(from).not.toHaveBeenCalled();
  });

  it("requests role metadata for an account with role review permission", async () => {
    useWorkspace.mockReturnValue({ org: { id: "org" }, canAnywhere: (permission: string) => permission === "roles.view" });
    const result = Promise.resolve({ data: [], error: null });
    from.mockReturnValue({ select: () => Object.assign(result, { order: () => result, range: () => result }) });
    renderRoute(Roles.options.component!);
    expect(await screen.findByText("Roles")).toBeVisible();
    expect(from.mock.calls.map(([table]) => table)).toEqual(["roles", "permissions", "role_permissions"]);
  });

  it("names the affected member and waits for confirmation before suspending access", async () => {
    useWorkspace.mockReturnValue({
      org: { id: "org", name: "Test organization" }, user: { id: "manager" }, stations: [], entities: [],
      can: (permission: string) => permission === "users.manage", canAnywhere: () => false,
    });
    from.mockImplementation((table: string) => {
      const data = table === "organization_members"
        ? [{ id: "member", user_id: "staff", status: "active", profiles: { full_name: "Test Staff", email: "staff@example.org" } }]
        : [];
      const result = Promise.resolve({ data, error: null });
      const query = Object.assign(result, { select: () => query, eq: () => query, is: () => query, order: () => query });
      return query;
    });
    rpc.mockResolvedValue({ error: null });
    renderRoute(Users.options.component!);
    fireEvent.click(await screen.findByRole("button", { name: "Suspend" }));
    const decision = await screen.findByRole("alertdialog", { name: "Suspend access?" });
    expect(within(decision).getByText("Suspend access to Test organization for Test Staff.")).toBeVisible();
    expect(rpc).not.toHaveBeenCalled();
    fireEvent.click(within(decision).getByRole("button", { name: "Go back" }));
    expect(rpc).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole("button", { name: "Suspend" }));
    fireEvent.click(within(await screen.findByRole("alertdialog")).getByRole("button", { name: "Confirm change" }));
    await waitFor(() => expect(rpc).toHaveBeenCalledExactlyOnceWith("set_member_status", { _member: "member", _status: "suspended" }));
  });
});
