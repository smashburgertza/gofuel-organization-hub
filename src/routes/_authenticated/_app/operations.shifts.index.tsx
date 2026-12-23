import { createFileRoute, Link } from "@tanstack/react-router";

import { resolveRange, validateRange, type RangeSearch } from "@/lib/ops";
import { businessToday } from "@/lib/dates";
import { pageHead } from "@/lib/head";
import { EmptyState, PageHeader, Panel } from "@/components/app/page";
import { RangeInputs } from "@/components/app/ops";
import { ShiftTable, useShifts } from "@/components/app/shift-table";
import { ShiftCrewReview } from "@/components/app/shift-crew-review";
import { Button } from "@/components/ui/button";
import { canViewShiftCrew, crewMemberFilter } from "@/lib/shift-crew";
import { useWorkspace } from "@/lib/workspace";

interface ShiftHistorySearch extends RangeSearch { view?: "crew"; member?: string }

export const Route = createFileRoute("/_authenticated/_app/operations/shifts/")({
  validateSearch: (search: Record<string, unknown>): ShiftHistorySearch => {
    const range = validateRange(search);
    if (search["view"] !== "crew") return range;
    const member = crewMemberFilter(search["member"]);
    return { ...range, view: "crew", ...(member ? { member } : {}) };
  },
  head: () => pageHead("Shift History", "Every shift report with its status and reconciliation result."),
  component: ShiftHistory,
});

function ShiftHistory() {
  const ws = useWorkspace();
  const navigate = Route.useNavigate();
  const search = Route.useSearch();
  const crew = search.view === "crew";
  const allowed = canViewShiftCrew(ws.canAnywhere);
  const { from, to } = resolveRange({ ...search, to: search.to ?? businessToday(new Date(), ws.org.timezone) }, 14);
  return (
    <div>
      <PageHeader section={crew ? "People and shifts" : "Fuel Operations"} title={crew ? "Shift Crew Review" : "Shift History"}
        description={crew ? "Review who was assigned a duty on recorded shifts in the selected scope." : "Reports for the stations you can see. Open one for its readings, records, reconciliation, review and history."}
        actions={<>
          {(crew || allowed) && <Button asChild variant="outline"><Link to="/operations/shifts" search={crew ? { from, to } : { from, to, view: "crew" }}>
            {crew ? "Shift history" : "Review shift crew"}
          </Link></Button>}
          <RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: (prev) => ({ ...prev, from: f, to: t }) })} />
        </>} />
      {crew ? (allowed
        ? <ShiftCrewReview key={JSON.stringify([ws.org.id, ws.entityId, ws.stationId, from, to, search.member])} from={from} to={to}
            {...(search.member ? { memberId: search.member } : {})} />
        : <EmptyState title="Shift crew is unavailable for your role" description="Ask an organization owner about station shift access." />)
        : <ShiftReports from={from} to={to} />}
    </div>
  );
}

function ShiftReports({ from, to }: { from: string; to: string }) {
  const query = useShifts({ from, to });
  return <Panel><ShiftTable query={query} empty="No shifts in this period." /></Panel>;
}
