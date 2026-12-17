import { createFileRoute } from "@tanstack/react-router";
import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { ChevronLeft, ChevronRight, X } from "lucide-react";

import { supabase } from "@/integrations/supabase/client";
import { useWorkspace } from "@/lib/workspace";
import { isIsoDate } from "@/lib/dates";
import { formatDate, formatMoney, formatNumber } from "@/lib/format";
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

interface LedgerSearch { type?: string; subtype?: string; from?: string; to?: string; page?: number }

export const Route = createFileRoute("/_authenticated/_app/finance/general-ledger")({
  validateSearch: (s: Record<string, unknown>): LedgerSearch => {
    const type = s["type"];
    const subtype = s["subtype"];
    const from = s["from"];
    const to = s["to"];
    const page = Number(s["page"]);
    return {
      ...(typeof type === "string" && (TYPES as readonly string[]).includes(type) ? { type } : {}),
      ...(typeof subtype === "string" && /^[a-z_,]{1,80}$/.test(subtype) ? { subtype } : {}),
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
  const allowed = ws.canAnywhere("ledger.view");
  const cur = ws.org.currency;

  const filters = { org: ws.org.id, type: search.type ?? null, subtypes, from: search.from ?? null, to: search.to ?? null, station: ws.stationId };

  const lines = useQuery({
    queryKey: ["ledger-lines", filters, page],
    enabled: allowed,
    placeholderData: keepPreviousData,
    queryFn: async () => {
      let q = supabase.from("ledger_lines_view").select("*", { count: "exact" }).eq("organization_id", filters.org);
      if (filters.type) q = q.eq("account_type", filters.type);
      if (filters.subtypes) q = q.in("subtype", filters.subtypes);
      if (filters.from) q = q.gte("entry_date", filters.from);
      if (filters.to) q = q.lte("entry_date", filters.to);
      if (filters.station) q = q.eq("station_id", filters.station);
      const { data, error, count } = await q
        .order("entry_date", { ascending: false })
        .order("entry_number", { ascending: false })
        .order("line_no", { ascending: true })
        .order("id", { ascending: true })
        .range((page - 1) * PAGE_SIZE, page * PAGE_SIZE - 1);
      if (error) throw error;
      return { rows: data ?? [], count: count ?? 0 };
    },
  });

  const totals = useQuery({
    queryKey: ["ledger-totals", filters],
    enabled: allowed,
    queryFn: async () => {
      const { data, error } = await supabase.rpc("ledger_totals", {
        _org: filters.org,
        ...(filters.type ? { _types: [filters.type] } : {}),
        ...(filters.subtypes ? { _subtypes: filters.subtypes } : {}),
        ...(filters.from ? { _from: filters.from } : {}),
        ...(filters.to ? { _to: filters.to } : {}),
        ...(filters.station ? { _station: filters.station } : {}),
      });
      if (error) throw error;
      const row = data?.[0];
      return { debit: Number(row?.total_debit ?? 0), credit: Number(row?.total_credit ?? 0), count: Number(row?.line_count ?? 0) };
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

  const pageCount = Math.max(1, Math.ceil((lines.data?.count ?? 0) / PAGE_SIZE));
  const hasFilters = !!(search.type || search.subtype || search.from || search.to);
  const net = totals.data ? totals.data.debit - totals.data.credit : 0;

  return (
    <div>
      {header}
      <Panel className="mb-4">
        <div className="flex flex-wrap items-end gap-3">
          <div className="space-y-1">
            <Label className="text-xs">Account type</Label>
            <Select value={search.type ?? "all"} onValueChange={(v) => (v === "all" ? update({}, ["type"]) : update({ type: v }, ["subtype"]))}>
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
          {hasFilters && <Button variant="ghost" size="sm" onClick={() => void navigate({ search: {} })}><X /> Clear filters</Button>}
        </div>
        <dl className="mt-4 grid grid-cols-2 gap-3 border-t pt-3 text-sm md:grid-cols-4">
          {[
            ["Lines", totals.data ? formatNumber(totals.data.count) : null],
            ["Total debits", totals.data ? formatMoney(totals.data.debit, cur) : null],
            ["Total credits", totals.data ? formatMoney(totals.data.credit, cur) : null],
            [net >= 0 ? "Net debit" : "Net credit", totals.data ? formatMoney(Math.abs(net), cur) : null],
          ].map(([label, value]) => (
            <div key={label}>
              <dt className="text-xs text-muted-foreground">{label}</dt>
              <dd className="font-semibold tabular-nums">{value ?? <Skeleton className="mt-1 h-4 w-28" />}</dd>
            </div>
          ))}
        </dl>
      </Panel>

      {lines.isError ? <ErrorState message={errorMessage(lines.error)} onRetry={() => void lines.refetch()} /> : !lines.data ? (
        <div className="space-y-2">{Array.from({ length: 10 }, (_, i) => <Skeleton key={i} className="h-9" />)}</div>
      ) : lines.data.rows.length === 0 ? (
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
                {lines.data.rows.map((r) => (
                  <tr key={r.id} className="border-b last:border-0 hover:bg-accent/40">
                    <td className="whitespace-nowrap px-3 py-1.5 tabular-nums">{formatDate(r.entry_date)}</td>
                    <td className="whitespace-nowrap px-3 py-1.5 tabular-nums">
                      #{r.entry_number}
                      {r.reverses_entry_id && <span className="ml-1.5 text-xs text-warning">reversal</span>}
                      {r.reversed_by_entry_id && <span className="ml-1.5 text-xs text-muted-foreground">reversed</span>}
                    </td>
                    <td className="px-3 py-1.5"><span className="mr-1.5 text-xs tabular-nums text-muted-foreground">{r.account_code}</span>{r.account_name}</td>
                    <td className="max-w-[260px] truncate px-3 py-1.5 text-muted-foreground" title={r.memo ?? r.description ?? ""}>{r.memo ?? r.description}</td>
                    <td className="whitespace-nowrap px-3 py-1.5">{r.station_name ?? "—"}</td>
                    <td className="whitespace-nowrap px-3 py-1.5 text-right tabular-nums">{r.quantity === null ? "" : `${formatNumber(Number(r.quantity))} L`}</td>
                    <td className="whitespace-nowrap px-3 py-1.5 text-right tabular-nums">{Number(r.debit) ? formatNumber(Number(r.debit)) : ""}</td>
                    <td className="whitespace-nowrap px-3 py-1.5 text-right tabular-nums">{Number(r.credit) ? formatNumber(Number(r.credit)) : ""}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <div className="mt-8 flex items-center justify-between text-sm">
            <span className="text-muted-foreground tabular-nums">Page {page} of {formatNumber(pageCount)}</span>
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
