import { createFileRoute } from "@tanstack/react-router";
import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { ChevronLeft, ChevronRight, X } from "lucide-react";

import { supabase } from "@/integrations/supabase/client";
import { useWorkspace } from "@/lib/workspace";
import { isIsoDate } from "@/lib/dates";
import { formatAmount, formatCount, formatDate, formatMoney, formatQuantity, isNegative } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, ErrorState, errorMessage, PageHeader, Panel, StatusPill } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Skeleton } from "@/components/ui/skeleton";

const TYPES = ["asset", "liability", "equity", "revenue", "cost_of_sales", "expense"] as const;
const TYPE_LABEL: Record<string, string> = {
  asset: "Assets", liability: "Liabilities", equity: "Equity", revenue: "Revenue", cost_of_sales: "Cost of sales", expense: "Expenses",
};
const PAGE_SIZE = 50;

interface LedgerSearch { type?: string; subtype?: string; section?: string; from?: string; to?: string; page?: number }

export const Route = createFileRoute("/_authenticated/_app/finance/general-ledger")({
  validateSearch: (s: Record<string, unknown>): LedgerSearch => {
    const type = s["type"];
    const subtype = s["subtype"];
    const section = s["section"];
    const from = s["from"];
    const to = s["to"];
    const page = Number(s["page"]);
    return {
      ...(typeof type === "string" && (TYPES as readonly string[]).includes(type) ? { type } : {}),
      ...(typeof subtype === "string" && /^[a-z_,]{1,80}$/.test(subtype) ? { subtype } : {}),
      ...(typeof section === "string" && /^[a-z_,]{1,140}$/.test(section) ? { section } : {}),
      ...(isIsoDate(from) ? { from } : {}),
      ...(isIsoDate(to) ? { to } : {}),
      ...(Number.isInteger(page) && page > 1 ? { page } : {}),
    };
  },
  head: () => pageHead("General Ledger", "Posted journal lines behind every figure, filterable by account type, date and station."),
  component: GeneralLedgerPage,
});

function GeneralLedgerPage() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const page = search.page ?? 1;
  const subtypes = search.subtype ? search.subtype.split(",").filter(Boolean) : null;
  const sections = search.section ? search.section.split(",").filter(Boolean) : null;
  const allowed = ws.canAnywhere("ledger.view");

  // One shared scope rule on the server decides which lines this person may see.
  const args = {
    _org: ws.org.id,
    ...(search.type ? { _types: [search.type] } : {}),
    ...(subtypes ? { _subtypes: subtypes } : {}),
    ...(sections ? { _sections: sections } : {}),
    ...(search.from ? { _from: search.from } : {}),
    ...(search.to ? { _to: search.to } : {}),
    ...(ws.entityId && !ws.stationId ? { _entity: ws.entityId } : {}),
    ...(ws.stationId ? { _station: ws.stationId } : {}),
  };

  const lines = useQuery({
    queryKey: ["ledger-lines", args, page],
    enabled: allowed,
    placeholderData: keepPreviousData,
    queryFn: async () => {
      const { data, error } = await supabase.rpc("ledger_lines", { ...args, _limit: PAGE_SIZE, _offset: (page - 1) * PAGE_SIZE });
      if (error) throw error;
      return data ?? [];
    },
  });

  const totals = useQuery({
    queryKey: ["ledger-totals", args],
    enabled: allowed,
    queryFn: async () => {
      const { data, error } = await supabase.rpc("ledger_totals", args);
      if (error) throw error;
      const row = data?.[0];
      if (!row) throw new Error("Totals are not available.");
      return { debit: row.total_debit, credit: row.total_credit, net: row.net_debit, count: Number(row.line_count), currency: row.currency_code };
    },
  });

  const update = (patch: Partial<LedgerSearch>, remove: (keyof LedgerSearch)[] = []) =>
    void navigate({
      search: (prev) => {
        const next: LedgerSearch = { ...prev, ...patch };
        delete next.page;
        for (const key of remove) delete next[key];
        return next;
      },
    });

  const header = <PageHeader section="Finance and Accounting" title="General Ledger" description="Posted journal lines. Posted entries are never edited; corrections are made by reversal." />;
  if (!allowed) return <div>{header}<EmptyState title="The ledger is not part of your role" description="Ask an organization owner for a role that includes ledger viewing." /></div>;

  const pageCount = Math.max(1, Math.ceil((totals.data?.count ?? 0) / PAGE_SIZE));
  const hasFilters = !!(search.type || search.subtype || search.section || search.from || search.to);
  const cur = totals.data?.currency ?? ws.org.currency;
  const netCredit = isNegative(totals.data?.net);

  return (
    <div>
      {header}
      <Panel className="mb-4">
        <div className="flex flex-wrap items-end gap-3">
          <div className="space-y-1">
            <Label className="text-xs">Account type</Label>
            <Select value={search.type ?? "all"} onValueChange={(v) => (v === "all" ? update({}, ["type"]) : update({ type: v }, ["subtype", "section"]))}>
              <SelectTrigger className="h-9 w-44" aria-label="Account type"><SelectValue /></SelectTrigger>
              <SelectContent>
                <SelectItem value="all">All account types</SelectItem>
                {TYPES.map((t) => <SelectItem key={t} value={t}>{TYPE_LABEL[t]}</SelectItem>)}
              </SelectContent>
            </Select>
          </div>
          <div className="space-y-1">
            <Label htmlFor="gl-from" className="text-xs">From</Label>
            <Input id="gl-from" type="date" className="h-9 w-40" value={search.from ?? ""} onChange={(e) => (isIsoDate(e.target.value) ? update({ from: e.target.value }) : update({}, ["from"]))} />
          </div>
          <div className="space-y-1">
            <Label htmlFor="gl-to" className="text-xs">To</Label>
            <Input id="gl-to" type="date" className="h-9 w-40" value={search.to ?? ""} onChange={(e) => (isIsoDate(e.target.value) ? update({ to: e.target.value }) : update({}, ["to"]))} />
          </div>
          {search.subtype && <StatusPill tone="gold">Accounts: {search.subtype.replace(/_/g, " ").replace(/,/g, ", ")}</StatusPill>}
          {search.section && <StatusPill tone="gold">Profit and loss: {search.section.replace(/_/g, " ").replace(/,/g, ", ")}</StatusPill>}
          {hasFilters && <Button variant="ghost" size="sm" onClick={() => void navigate({ search: {} })}><X /> Clear filters</Button>}
        </div>
        <dl className="mt-4 grid grid-cols-2 gap-3 border-t pt-3 text-sm md:grid-cols-4">
          {[
            ["Lines", totals.data ? formatCount(totals.data.count) : null],
            ["Total debits", totals.data ? formatMoney(totals.data.debit, cur) : null],
            ["Total credits", totals.data ? formatMoney(totals.data.credit, cur) : null],
            [netCredit ? "Net credit" : "Net debit", totals.data ? formatMoney(totals.data.net.replace(/^-/, ""), cur) : null],
          ].map(([label, value]) => (
            <div key={label}>
              <dt className="text-xs text-muted-foreground">{label}</dt>
              <dd className="font-semibold tabular-nums">{value ?? <Skeleton className="mt-1 h-4 w-28" />}</dd>
            </div>
          ))}
        </dl>
      </Panel>

      {totals.isError ? <ErrorState message={errorMessage(totals.error)} onRetry={() => void totals.refetch()} />
        : lines.isError ? <ErrorState message={errorMessage(lines.error)} onRetry={() => void lines.refetch()} /> : !lines.data ? (
        <div className="space-y-2">{Array.from({ length: 10 }, (_, i) => <Skeleton key={i} className="h-9" />)}</div>
      ) : lines.data.length === 0 ? (
        <EmptyState title="No ledger lines match" description="Change the filters or the station selected in the top bar to see more." />
      ) : (
        <Panel>
          <div className="-m-4 overflow-x-auto">
            <table className="w-full min-w-[920px] text-sm">
              <thead>
                <tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
                  <th className="px-3 py-2">Date</th><th className="px-3 py-2">Journal</th><th className="px-3 py-2">Account</th>
                  <th className="px-3 py-2">Description</th><th className="px-3 py-2">Station</th>
                  <th className="px-3 py-2 text-right">Quantity</th><th className="px-3 py-2 text-right">Debit</th><th className="px-3 py-2 text-right">Credit</th>
                </tr>
              </thead>
              <tbody>
                {lines.data.map((r) => (
                  <tr key={r.id} className="border-b last:border-0 hover:bg-accent/40">
                    <td className="whitespace-nowrap px-3 py-1.5 tabular-nums">{formatDate(r.entry_date)}</td>
                    <td className="whitespace-nowrap px-3 py-1.5 tabular-nums">
                      #{r.entry_number}
                      {r.is_reversal && <span className="ml-1.5 text-xs text-warning">reversal</span>}
                      {r.is_reversed && <span className="ml-1.5 text-xs text-muted-foreground">reversed</span>}
                    </td>
                    <td className="px-3 py-1.5"><span className="mr-1.5 text-xs tabular-nums text-muted-foreground">{r.account_code}</span>{r.account_name}</td>
                    <td className="max-w-[260px] truncate px-3 py-1.5 text-muted-foreground" title={r.memo ?? r.description ?? ""}>{r.memo ?? r.description}</td>
                    <td className="whitespace-nowrap px-3 py-1.5">{r.station_name ?? "—"}</td>
                    <td className="whitespace-nowrap px-3 py-1.5 text-right tabular-nums">{r.quantity === null ? "" : `${formatQuantity(r.quantity)} L`}</td>
                    <td className="whitespace-nowrap px-3 py-1.5 text-right tabular-nums">{/[1-9]/.test(r.debit) ? formatAmount(r.debit) : ""}</td>
                    <td className="whitespace-nowrap px-3 py-1.5 text-right tabular-nums">{/[1-9]/.test(r.credit) ? formatAmount(r.credit) : ""}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <div className="mt-8 flex items-center justify-between text-sm">
            <span className="text-muted-foreground tabular-nums">Page {page} of {formatCount(pageCount)}</span>
            <div className="flex gap-2">
              <Button variant="outline" size="sm" disabled={page <= 1} onClick={() => void navigate({ search: (prev) => { const next: LedgerSearch = { ...prev }; if (page - 1 > 1) next.page = page - 1; else delete next.page; return next; } })}><ChevronLeft /> Previous</Button>
              <Button variant="outline" size="sm" disabled={page >= pageCount} onClick={() => void navigate({ search: (prev) => ({ ...prev, page: page + 1 }) })}>Next <ChevronRight /></Button>
            </div>
          </div>
        </Panel>
      )}
    </div>
  );
}
