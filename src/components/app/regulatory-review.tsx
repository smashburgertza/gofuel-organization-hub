import { useState } from "react";
import { useQuery } from "@tanstack/react-query";

import { db, addDays } from "@/lib/ops";
import { businessToday } from "@/lib/dates";
import { formatDate, formatMoney } from "@/lib/format";
import { REGULATORY_REVIEW_DAYS, regulatoryWindow, type RegulatoryCap } from "@/lib/regulatory-review";
import { useWorkspace } from "@/lib/workspace";
import { Loadable } from "@/components/app/ops";
import { Panel, StatusPill } from "@/components/app/page";
import { Button } from "@/components/ui/button";

const PAGE_SIZE = 30;
const FILTERS = [
  ["all", "All records"], ["current", "Current"], ["ending", "Ending within 30 days"],
  ["ended", "Ended"], ["scheduled", "Upcoming"], ["no_end", "No end date"],
] as const;
type Filter = (typeof FILTERS)[number][0];

const WINDOW = {
  scheduled: { text: "Upcoming", tone: "neutral" },
  no_end: { text: "No end date recorded", tone: "neutral" },
  ended: { text: "Ended", tone: "neutral" },
  ends_today: { text: "Ends today", tone: "warning" },
  ending: { text: "Ending soon", tone: "warning" },
  current: { text: "Current", tone: "success" },
} as const;

export function RegulatoryReview({ productName }: { productName: (id: string) => string }) {
  const ws = useWorkspace();
  const today = businessToday(new Date(), ws.org.timezone);
  const horizon = addDays(today, REGULATORY_REVIEW_DAYS);
  const [filter, setFilter] = useState<Filter>("all");
  const [page, setPage] = useState(1);
  const query = useQuery({
    queryKey: ["ops", "regulatory-review", ws.org.id, today, filter, page],
    queryFn: async () => {
      let request = db.from("regulatory_price_schedules")
        .select("id, product_id, region, cap_price::text, effective_from, effective_to, source_reference", { count: "exact" })
        .eq("organization_id", ws.org.id);
      if (filter === "current") request = request.lte("effective_from", today).or(`effective_to.is.null,effective_to.gte.${today}`);
      if (filter === "ending") request = request.lte("effective_from", today).gte("effective_to", today).lte("effective_to", horizon);
      if (filter === "ended") request = request.lt("effective_to", today);
      if (filter === "scheduled") request = request.gt("effective_from", today);
      if (filter === "no_end") request = request.is("effective_to", null);
      if (filter === "ending" || filter === "ended") {
        request = request.order("effective_to", { ascending: filter === "ending" });
      } else {
        request = request.order("effective_from", { ascending: filter === "scheduled" });
      }
      const { data, error, count } = await request.order("id").range((page - 1) * PAGE_SIZE, page * PAGE_SIZE - 1);
      if (error) throw error;
      return { rows: (data ?? []) as unknown as RegulatoryCap[], count };
    },
  });
  return (
    <Panel title="Recorded regulatory price caps" description={`Status as of ${formatDate(today)}. Caps apply through their recorded end date. This review covers all regions recorded by your organization.`}>
      <div className="mb-4 flex flex-wrap gap-2" role="group" aria-label="Filter regulatory records">
        {FILTERS.map(([value, label]) => (
          <Button key={value} type="button" variant={filter === value ? "default" : "outline"} aria-pressed={filter === value}
            onClick={() => { setFilter(value); setPage(1); }}>{label}</Button>
        ))}
      </div>
      <Loadable query={query}>
        {({ rows, count }) => (
          <div className="space-y-3">
            {rows.length === 0 ? (
              <p className="text-sm text-muted-foreground">{filter === "all" && page === 1 ? "No regulatory price caps have been recorded." : "No records match this review window."}</p>
            ) : <ul className="grid gap-3 lg:grid-cols-2">
              {rows.map((row) => {
                const status = WINDOW[regulatoryWindow(row.effective_from, row.effective_to, today)];
                return (
                  <li key={row.id} className="min-w-0 space-y-2 rounded-lg border p-3">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <h3 className="font-semibold [overflow-wrap:anywhere]">{productName(row.product_id)} · {row.region ?? "All regions"}</h3>
                      <StatusPill tone={status.tone}>{status.text}</StatusPill>
                    </div>
                    <dl className="grid grid-cols-2 gap-2 text-sm">
                      <div><dt className="text-muted-foreground">Cap per litre</dt><dd>{formatMoney(row.cap_price, ws.org.currency)}</dd></div>
                      <div><dt className="text-muted-foreground">Effective from</dt><dd>{formatDate(row.effective_from)}</dd></div>
                      <div><dt className="text-muted-foreground">Effective through</dt><dd>{row.effective_to ? formatDate(row.effective_to) : "No date recorded"}</dd></div>
                      <div><dt className="text-muted-foreground">Published source reference</dt><dd className="[overflow-wrap:anywhere]">{row.source_reference}</dd></div>
                    </dl>
                  </li>
                );
              })}
            </ul>}
            {(page > 1 || (count !== null && count > PAGE_SIZE)) && (
              <nav className="flex flex-wrap items-center gap-2" aria-label="Regulatory record pages">
                <Button variant="outline" disabled={page <= 1} onClick={() => setPage((p) => p - 1)}>Previous</Button>
                <span className="text-sm">Page {page}</span>
                <Button variant="outline" disabled={count === null || page * PAGE_SIZE >= count} onClick={() => setPage((p) => p + 1)}>Next</Button>
              </nav>
            )}
          </div>
        )}
      </Loadable>
    </Panel>
  );
}
