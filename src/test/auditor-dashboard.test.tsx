import type { ReactNode } from "react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { AuditorDashboard } from "@/components/app/auditor-dashboard";

const mocks = vi.hoisted(() => ({
  permissions: new Set<string>(),
  select: vi.fn(),
  eq: vi.fn(),
  inFilter: vi.fn(),
  from: vi.fn(),
  rpc: vi.fn(),
}));

vi.mock("@tanstack/react-router", async (importOriginal) => ({
  ...await importOriginal<typeof import("@tanstack/react-router")>(),
  Link: ({ to, children }: { to: string; children: ReactNode }) => <a href={to}>{children}</a>,
}));
vi.mock("@/integrations/supabase/client", () => ({ supabase: { from: mocks.from } }));
vi.mock("@/lib/workspace", () => ({
  useWorkspace: () => ({
    org: { id: "org", timezone: "Africa/Dar_es_Salaam" },
    entityId: "entity", stationId: "station", stations: [{ id: "station", name: "Selected station" }],
    canAnywhere: (permission: string) => mocks.permissions.has(permission),
  }),
}));
vi.mock("@/lib/ops", async (importOriginal) => ({
  ...await importOriginal<typeof import("@/lib/ops")>(),
  rpc: mocks.rpc,
}));

function renderAuditor() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(<QueryClientProvider client={client}><AuditorDashboard /></QueryClientProvider>);
}

describe("Auditor dashboard", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.permissions.clear();
    mocks.from.mockImplementation((table: string) => ({
      select(columns: string, options?: unknown) {
        mocks.select(table, columns, options);
        return this;
      },
      eq(column: string, value: string) { mocks.eq(table, column, value); return this; },
      in(column: string, values: string[]) { mocks.inFilter(table, column, values); return this; },
      order() { return this; },
      limit() { return Promise.resolve({ data: [], count: 0, error: null }); },
    }));
    mocks.rpc.mockResolvedValue({ counts: { awaiting_accounting: 0, posted: 2, reversed: 0, superseded: 0 }, rows: [] });
  });

  it("loads audit metadata without requesting restricted cases or ledger postings", async () => {
    renderAuditor();
    await screen.findByText("No audit activity recorded.");
    expect(mocks.from).toHaveBeenCalledTimes(1);
    expect(mocks.select).toHaveBeenCalledWith("audit_logs", "id, action, table_name, source, created_at", undefined);
    expect(mocks.rpc).not.toHaveBeenCalled();
  });

  it("scopes cases and ledger counts to the station while keeping the audit activity organization-wide", async () => {
    mocks.permissions.add("assurance.view");
    mocks.permissions.add("ledger.view");
    renderAuditor();
    await screen.findByRole("link", { name: "Posted 2" });
    expect(mocks.inFilter).toHaveBeenCalledWith("discrepancy_cases", "station_id", ["station"]);
    expect(mocks.eq).toHaveBeenCalledWith("audit_logs", "organization_id", "org");
    expect(mocks.inFilter).not.toHaveBeenCalledWith("audit_logs", "station_id", ["station"]);
    expect(mocks.rpc).toHaveBeenCalledWith("posting_queue", { _org: "org", _station: "station", _limit: 1 });
  });
});
