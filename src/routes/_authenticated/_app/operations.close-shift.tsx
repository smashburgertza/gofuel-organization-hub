import { createFileRoute, Link } from "@tanstack/react-router";
import { PlayCircle } from "lucide-react";

import { pageHead } from "@/lib/head";
import { useWorkspace } from "@/lib/workspace";
import { PageHeader, Panel } from "@/components/app/page";
import { Connectivity, Notice } from "@/components/app/ops";
import { ShiftTable, useShifts } from "@/components/app/shift-table";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/operations/close-shift")({
  head: () => pageHead("Close Shift", "Shifts that are open, being closed or sent back for correction."),
  component: CloseShift,
});

function CloseShift() {
  const ws = useWorkspace();
  const query = useShifts({ statuses: ["open", "closing", "correction_requested"] });
  return (
    <div>
      <PageHeader section="Fuel Operations" title="Close Shift" description="Choose a shift to enter closing readings, cash and explanations, review the calculation and submit."
        actions={<><Connectivity />{ws.canAnywhere("operations.create") && <Button asChild variant="outline"><Link to="/operations/open-shift"><PlayCircle /> Open shift</Link></Button>}</>} />
      <div className="space-y-3">
        <Notice>What you enter is saved on the server as you go, so you can leave and come back. A report counts only after you submit it.</Notice>
        <Panel><ShiftTable query={query} empty="No shift is open at the stations you can see." action="Continue" /></Panel>
      </div>
    </div>
  );
}
