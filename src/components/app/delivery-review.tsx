import { useState, type ReactNode } from "react";

import { formatDateTime, formatQuantity, isNegative } from "@/lib/format";
import { cn } from "@/lib/utils";
import { DataTable, DecisionStatus } from "@/components/app/ops";
import { StatusPill } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

export interface DeliveryReviewRow {
  id: string;
  station_id: string;
  tank_id: string;
  delivery_note_number: string;
  supplier_name: string;
  supplier_reference: string | null;
  ordered_litres: string | null;
  declared_litres: string;
  measured_litres: string;
  variance_litres: string | null;
  measurement_status: string;
  unverified_reason: string | null;
  safety_exception: boolean;
  status: string;
  finished_at: string | null;
  recorded_by: string | null;
  decision_reason: string | null;
}

function DeliveryIdentity({ row }: { row: DeliveryReviewRow }) {
  return (
    <>
      <span className="font-semibold [overflow-wrap:anywhere]">{row.delivery_note_number}</span>
      <p className="text-sm [overflow-wrap:anywhere]">{row.supplier_name}</p>
      <p className="text-xs text-muted-foreground [overflow-wrap:anywhere]">
        Supplier reference: {row.supplier_reference?.trim() || "Not recorded"}
      </p>
    </>
  );
}

function Measurement({ row }: { row: DeliveryReviewRow }) {
  return (
    <div className="flex flex-wrap gap-1">
      {row.measurement_status === "measured" ? (
        <StatusPill tone="neutral">Measured, manager reported</StatusPill>
      ) : (
        <StatusPill tone="warning">Not verified{row.unverified_reason ? `: ${row.unverified_reason}` : ""}</StatusPill>
      )}
      {row.safety_exception && <StatusPill tone="danger">Above safe capacity</StatusPill>}
    </div>
  );
}

function Quantity({ value, highlight }: { value: string | null; highlight?: boolean }) {
  return <span className={cn("tabular-nums [overflow-wrap:anywhere]", highlight && "text-destructive")}>{formatQuantity(value)}</span>;
}

export function DeliveryReview({ rows, tankName, recordedBy, timeZone, actions, limit }: {
  rows: DeliveryReviewRow[];
  tankName: (id: string) => string;
  recordedBy: (id: string | null) => string;
  timeZone: string;
  actions: (row: DeliveryReviewRow) => ReactNode;
  limit: number;
}) {
  const [search, setSearch] = useState("");
  const [missingOrderDetails, setMissingOrderDetails] = useState(false);
  const [decision, setDecision] = useState("all");
  const [exceptionsOnly, setExceptionsOnly] = useState(false);
  const decisions = [
    { key: "all", label: "All deliveries" },
    { key: "recorded", label: "Awaiting review" },
    { key: "approved", label: "Approved" },
    { key: "rejected", label: "Rejected" },
  ];
  const terms = search.trim().toLowerCase().split(/\s+/).filter(Boolean);
  const filtered = rows.filter((row) => {
    if (decision !== "all" && row.status !== decision) return false;
    if (exceptionsOnly && !row.safety_exception && row.measurement_status === "measured") return false;
    if (missingOrderDetails && row.supplier_reference?.trim() && row.ordered_litres !== null) return false;
    const searchable = [row.delivery_note_number, row.supplier_name, row.supplier_reference];
    return terms.every((term) => searchable.some((value) => value?.toLowerCase().includes(term)));
  });
  const hasFilters = terms.length > 0 || missingOrderDetails || decision !== "all" || exceptionsOnly;
  const empty = hasFilters ? "No deliveries match these filters." : "No deliveries recorded.";
  const finished = (row: DeliveryReviewRow) => row.finished_at ? formatDateTime(row.finished_at, timeZone) : "Time not recorded";
  const status = (row: DeliveryReviewRow) => (
    <>
      <DecisionStatus status={row.status} />
      <p className="mt-1 text-xs text-muted-foreground [overflow-wrap:anywhere]">
        Recorded by {recordedBy(row.recorded_by)}{row.decision_reason ? ` · ${row.decision_reason}` : ""}
      </p>
    </>
  );

  return (
    <>
      <div className="mb-4 space-y-3">
        <div role="group" aria-label="Delivery decision status" className="flex flex-wrap gap-2">
          {decisions.map(({ key, label }) => (
            <Button key={key} type="button" variant={decision === key ? "default" : "outline"}
              aria-pressed={decision === key} className="min-h-11 whitespace-normal" onClick={() => setDecision(key)}>
              {label} ({rows.filter((row) => key === "all" || row.status === key).length})
            </Button>
          ))}
        </div>
        <div className="space-y-1">
          <Label htmlFor="delivery-search">Find deliveries</Label>
          <Input id="delivery-search" type="search" className="h-11 sm:max-w-md" value={search}
            autoComplete="off" onChange={(event) => setSearch(event.target.value)} aria-describedby="delivery-search-scope"
            placeholder="Supplier, reference or delivery note" />
          <p id="delivery-search-scope" className="text-xs text-muted-foreground">
            Searches up to the latest {limit} deliveries in the selected company and station scope.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-x-4">
          <label className="flex min-h-11 items-center gap-2 text-sm">
            <input type="checkbox" className="size-4 accent-primary" checked={missingOrderDetails}
              onChange={(event) => setMissingOrderDetails(event.target.checked)} />
            Missing reference or ordered quantity
          </label>
          <label className="flex min-h-11 items-center gap-2 text-sm">
            <input type="checkbox" className="size-4 accent-primary" checked={exceptionsOnly}
              onChange={(event) => setExceptionsOnly(event.target.checked)} />
            Measurement or capacity exceptions
          </label>
          {hasFilters && (
            <Button type="button" variant="ghost" className="min-h-11" onClick={() => { setSearch(""); setMissingOrderDetails(false); setDecision("all"); setExceptionsOnly(false); }}>
              Clear filters
            </Button>
          )}
        </div>
        <p role="status" className="text-sm text-muted-foreground">Showing {filtered.length} of {rows.length} loaded deliveries</p>
      </div>
      {filtered.length === 0 ? <p className="py-6 text-center text-sm text-muted-foreground">{empty}</p> : (
        <>
          <div className="space-y-3 lg:hidden">
            {filtered.map((row) => (
              <article key={row.id} className="space-y-3 rounded-lg border p-3">
                <div>
                  <DeliveryIdentity row={row} />
                  <p className="mt-1 text-xs text-muted-foreground">{tankName(row.tank_id)} · {finished(row)}</p>
                </div>
                <dl className="grid grid-cols-2 gap-2 text-sm">
                  <div><dt>Ordered (L)</dt><dd><Quantity value={row.ordered_litres} /></dd></div>
                  <div><dt>Delivery note (L)</dt><dd><Quantity value={row.declared_litres} /></dd></div>
                  <div><dt>Measured (L)</dt><dd><Quantity value={row.measured_litres} /></dd></div>
                  <div><dt>Measured vs note (L)</dt><dd><Quantity value={row.variance_litres} highlight={isNegative(row.variance_litres)} /></dd></div>
                </dl>
                <Measurement row={row} />
                <div>{status(row)}</div>
                {actions(row)}
              </article>
            ))}
          </div>
          <div className="hidden rounded-lg border p-4 lg:block">
            <DataTable rows={filtered} rowKey={(row) => row.id} empty={empty} minWidth={990} columns={[
              { header: "Delivery", cell: (row) => <DeliveryIdentity row={row} /> },
              { header: "Tank and time", cell: (row) => <>{tankName(row.tank_id)}<p className="text-xs text-muted-foreground">{finished(row)}</p></> },
              { header: "Ordered (L)", align: "right", cell: (row) => <Quantity value={row.ordered_litres} /> },
              { header: "Delivery note (L)", align: "right", cell: (row) => <Quantity value={row.declared_litres} /> },
              { header: "Measured (L)", align: "right", cell: (row) => <Quantity value={row.measured_litres} /> },
              { header: "Measured vs note (L)", align: "right", cell: (row) => <Quantity value={row.variance_litres} highlight={isNegative(row.variance_litres)} /> },
              { header: "Measurement", cell: (row) => <Measurement row={row} /> },
              { header: "Status", cell: status },
              { header: "Actions", align: "right", cell: actions },
            ]} />
          </div>
        </>
      )}
    </>
  );
}
