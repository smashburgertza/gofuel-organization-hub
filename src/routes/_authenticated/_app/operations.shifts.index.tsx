import { createFileRoute } from "@tanstack/react-router";

import { resolveRange, validateRange } from "@/lib/ops";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { RangeInputs } from "@/components/app/ops";
import { ShiftTable, useShifts } from "@/components/app/shift-table";

export const Route = createFileRoute("/_authenticated/_app/operations/shifts/")({
  validateSearch: validateRange,
  head: () => pageHead("Shift History", "Every shift report with its status and reconciliation result."),
  component: ShiftHistory,
});

function ShiftHistory() {
  const navigate = Route.useNavigate();
  const { from, to } = resolveRange(Route.useSearch(), 14);
  const query = useShifts({ from, to });
  return (
    <div>
      <PageHeader section="Fuel Operations" title="Shift History" description="Reports for the stations you can see. Open one for its readings, records, reconciliation, review and history."
        actions={<RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />} />
      <Panel><ShiftTable query={query} empty="No shifts in this period." /></Panel>
    </div>
  );
}
