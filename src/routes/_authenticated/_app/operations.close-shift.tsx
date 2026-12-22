import { createFileRoute, Link } from "@tanstack/react-router";
import { PlayCircle } from "lucide-react";

import { pageHead } from "@/lib/head";
import { useWorkspace } from "@/lib/workspace";
import { useLanguage } from "@/lib/language-context";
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
  const { t } = useLanguage();
  const query = useShifts({ statuses: ["open", "closing", "correction_requested"] });
  return (
    <div>
      <PageHeader section="Fuel Operations" title={t("closeShift")} description={t("closingIntro")}
        actions={<><Connectivity />{ws.canAnywhere("operations.create") && <Button asChild variant="outline"><Link to="/operations/open-shift"><PlayCircle /> {t("openShift")}</Link></Button>}</>} />
      <div className="space-y-3">
        <Notice>{t("closingNotice")}</Notice>
        <Panel><ShiftTable query={query} empty={t("noShifts")} action="Continue" /></Panel>
      </div>
    </div>
  );
}
