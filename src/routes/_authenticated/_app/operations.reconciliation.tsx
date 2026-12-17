import { createFileRoute } from "@tanstack/react-router";

import { resolveRange, validateRange } from "@/lib/ops";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { Notice, RangeInputs } from "@/components/app/ops";
import { ShiftTable, useShifts } from "@/components/app/shift-table";

export const Route = createFileRoute("/_authenticated/_app/operations/reconciliation")({
  validateSearch: validateRange,
  head: () => pageHead("Shift Reconciliation", "GoFuel Verify results for submitted shift reports."),
  component: Reconciliation,
});

function Reconciliation() {
  const navigate = Route.useNavigate();
  const { from, to } = resolveRange(Route.useSearch(), 14);
  const query = useShifts({ from, to, statuses: ["submitted", "under_review", "approved", "locked"] });
  return (
    <div>
      <PageHeader section="Fuel Operations" title="Shift Reconciliation" description="Each submitted report is reconciled in the database: meters, payment types, cash, fiscal total and every tank."
        actions={<RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />} />
      <div className="space-y-3">
        <Notice>Bank, mobile money and fiscal systems are not connected. Electronic payments and deposits are shown as awaiting independent verification, and a shift without a fiscal total is shown as unavailable.</Notice>
        <Panel><ShiftTable query={query} empty="No submitted reports in this period." action="Drill down" /></Panel>
      </div>
    </div>
  );
}
