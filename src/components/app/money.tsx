import { useState, type ReactNode } from "react";
import { useQuery } from "@tanstack/react-query";
import { Download } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { DOC_STATUS, finSetupQuery, toCsv, type Approvable } from "@/lib/money";
import { StatusPill } from "@/components/app/page";
import { FormDialog, Notice } from "@/components/app/ops";
import { useEntity } from "@/components/app/finance";
import { Button } from "@/components/ui/button";

/** Accounts, tax codes and what the signed-in person may do for the legal entity in use. */
export function useFinSetup() {
  const ws = useWorkspace();
  const entity = useEntity();
  return useQuery(finSetupQuery(ws.org.id, entity?.id));
}

export function DocStatus({ status }: { status: string }) {
  const s = DOC_STATUS[status] ?? { label: status, tone: "neutral" as const };
  return <StatusPill tone={s.tone}>{s.label}</StatusPill>;
}

/** How many approvals an item has out of those it needs, and why the signed-in person cannot give one. */
export function ApprovalNote({ item, waiting }: { item: Approvable; waiting: boolean }) {
  if (!waiting) return null;
  return (
    <div className="mt-1 text-xs text-muted-foreground">
      {item.approvals} of {item.approvals_needed} approvals
      {item.is_mine ? " · you recorded this, so another person must approve it" : item.i_approved ? " · you have approved; a second person is needed" : ""}
    </div>
  );
}

/** A button that asks for a reason before it acts (reversals and rejections). */
export function ReasonButton({ label, title, description, onSubmit, pending, variant = "outline" }: {
  label: string; title: string; description: string; onSubmit: (reason: string) => void; pending: boolean; variant?: "outline" | "ghost";
}) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <Button size="sm" variant={variant} disabled={pending} onClick={() => setOpen(true)}>{label}</Button>
      <FormDialog open={open} onOpenChange={setOpen} pending={pending} title={title} description={description} submitLabel={label}
        fields={[{ name: "reason", label: "Reason", type: "textarea", required: true }]} onSubmit={(v) => { onSubmit(v["reason"] ?? ""); setOpen(false); }} />
    </>
  );
}

/** Saves what is on screen as a CSV file that spreadsheet programs open. The figures are the database's own text. */
export function CsvButton({ name, rows }: { name: string; rows: () => (string | number | null | undefined)[][] }) {
  return (
    <Button variant="outline" size="sm" onClick={() => {
      const url = URL.createObjectURL(new Blob(["\uFEFF" + toCsv(rows())], { type: "text/csv;charset=utf-8" }));
      const a = document.createElement("a");
      a.href = url; a.download = `${name}.csv`; a.click();
      URL.revokeObjectURL(url);
    }}><Download /> Download CSV</Button>
  );
}

export function PrintButton() {
  return <Button variant="outline" size="sm" onClick={() => window.print()}>Print or save as PDF</Button>;
}

/** Shown on every posting screen until the account mapping of the legal entity is confirmed. */
export function MappingNotice({ confirmed, children }: { confirmed: boolean; children?: ReactNode }) {
  if (confirmed) return <>{children}</>;
  return <Notice tone="warning">Nothing can be posted for this legal entity yet: its account mapping has new accounts that must be reviewed and confirmed in Accounting Settings.</Notice>;
}

export const noneOption = { value: "none", label: "None" };
export const pick = (v: string | undefined): string | null => (v && v !== "none" ? v : null);
