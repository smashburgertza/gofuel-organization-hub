import { useState } from "react";
import { APPROVAL_SUBJECT, type PendingItem } from "@/lib/money";
import { formatCount, formatDate, formatMoney } from "@/lib/format";
import { ApprovalNote } from "@/components/app/money";
import { DecideButtons } from "@/components/app/ops";
import { StatusPill } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { canDecideItem, canPostItem, type ApprovalFilter } from "@/lib/approval-queue";

/** The checked RPC decides eligibility. The browser only filters and displays its rows. */
export function ApprovalQueue({
  rows,
  currency,
  pending,
  onDecide,
  onPost,
  filter: controlledFilter,
  onFilterChange,
}: {
  rows: PendingItem[];
  currency: string;
  pending: boolean;
  filter?: ApprovalFilter;
  onFilterChange?: (filter: ApprovalFilter) => void;
  onDecide: (item: PendingItem, approve: boolean, reason: string) => void;
  onPost: (item: PendingItem) => void;
}) {
  const [localFilter, setLocalFilter] = useState<ApprovalFilter>("all");
  const filter = controlledFilter ?? localFilter;
  const setFilter = onFilterChange ?? setLocalFilter;
  const [search, setSearch] = useState("");
  const filters: { key: ApprovalFilter; label: string; matches: (row: PendingItem) => boolean }[] =
    [
      { key: "all", label: "All waiting", matches: () => true },
      { key: "decision", label: "My decisions", matches: canDecideItem },
      { key: "posting", label: "Ready to post", matches: canPostItem },
      {
        key: "other",
        label: "No action for you",
        matches: (row) => !canDecideItem(row) && !canPostItem(row),
      },
    ];
  const terms = search.trim().toLowerCase().split(/\s+/).filter(Boolean);
  const filtered = rows.filter((row) => {
    if (!filters.find((item) => item.key === filter)?.matches(row)) return false;
    const fields = [
      row.title,
      row.detail,
      row.station_name,
      row.created_by,
      APPROVAL_SUBJECT[row.subject],
    ];
    return terms.every((term) => fields.some((field) => field?.toLowerCase().includes(term)));
  });
  return (
    <div className="space-y-4">
      <div role="group" aria-label="Filter approval queue" className="flex flex-wrap gap-2">
        {filters.map((item) => (
          <Button
            key={item.key}
            type="button"
            variant={filter === item.key ? "default" : "outline"}
            aria-pressed={filter === item.key}
            className="min-h-11 whitespace-normal"
            onClick={() => setFilter(item.key)}
          >
            {item.label} ({formatCount(rows.filter(item.matches).length)})
          </Button>
        ))}
      </div>
      <div className="space-y-1">
        <Label htmlFor="approval-search">Find an approval</Label>
        <Input
          id="approval-search"
          type="search"
          value={search}
          onChange={(event) => setSearch(event.target.value)}
          placeholder="Description, person or station"
          className="h-11 sm:max-w-md"
        />
      </div>
      <p role="status" className="text-sm text-muted-foreground">
        Showing {formatCount(filtered.length)} of {formatCount(rows.length)} waiting records
      </p>
      {filtered.length === 0 ? (
        <p className="py-6 text-center text-sm text-muted-foreground">
          {rows.length === 0
            ? "Nothing is waiting in this company's approval queue."
            : "No records match this filter."}
        </p>
      ) : (
        <ul className="space-y-2">
          {filtered.map((row) => (
            <li
              key={`${row.subject}:${row.id}`}
              className="grid min-w-0 gap-3 rounded-lg border p-3 lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)_minmax(0,1fr)_auto] lg:items-center"
            >
              <div className="min-w-0 space-y-1 break-words">
                <p className="text-xs text-muted-foreground">
                  {APPROVAL_SUBJECT[row.subject] ?? row.subject} · {formatDate(row.date)}
                </p>
                <h3 className="font-semibold">{row.title}</h3>
                <p className="text-sm text-muted-foreground">
                  {[row.detail, row.station_name].filter(Boolean).join(" · ")}
                </p>
                <p className="text-xs text-muted-foreground">Recorded by {row.created_by || "—"}</p>
              </div>
              <div>
                <p className="text-xs text-muted-foreground">Amount</p>
                <p className="font-semibold tabular-nums [overflow-wrap:anywhere]">
                  {formatMoney(row.amount, currency)}
                </p>
              </div>
              <div>
                <StatusPill tone={row.state === "approved" ? "gold" : "warning"}>
                  {row.state === "approved" ? "Approved, not posted" : "Waiting for approval"}
                </StatusPill>
                <ApprovalNote item={row} waiting={row.state !== "approved"} />
              </div>
              <div className="flex flex-wrap justify-end gap-2 [&_button]:min-h-11">
                {canDecideItem(row) ? (
                  <DecideButtons
                    pending={pending}
                    onDecide={(approve, reason) => onDecide(row, approve, reason)}
                  />
                ) : canPostItem(row) ? (
                  <Button disabled={pending} onClick={() => onPost(row)}>
                    Post
                  </Button>
                ) : (
                  <span className="text-xs text-muted-foreground">No action available to you</span>
                )}
              </div>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
