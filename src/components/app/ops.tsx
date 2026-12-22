import { useEffect, useState, type FormEvent, type ReactNode } from "react";
import { useMutation, useQuery, useQueryClient, type UseQueryResult } from "@tanstack/react-query";
import { MapPin, Wifi, WifiOff } from "lucide-react";
import { toast } from "sonner";

import { cn } from "@/lib/utils";
import { db, DECIMAL, list, RECON_STATUS, SHIFT_STATUS, SIGNED_DECIMAL, VERIFICATION } from "@/lib/ops";
import { useWorkspace, type StationRow } from "@/lib/workspace";
import { useLanguage } from "@/lib/language-context";
import { EmptyState, ErrorState, errorMessage, StatusPill } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { SmartScanReview } from "@/components/app/smart-scan-review";
import type { ScanKind } from "@/lib/smart-scan";
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription,
  AlertDialogFooter, AlertDialogHeader, AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Skeleton } from "@/components/ui/skeleton";
import { Textarea } from "@/components/ui/textarea";

export interface Column<T> { header: string; cell: (row: T) => ReactNode; align?: "right"; className?: string }

export function DataTable<T>({ columns, rows, rowKey, empty, minWidth = 640 }: {
  columns: Column<T>[]; rows: T[]; rowKey: (row: T) => string; empty: string; minWidth?: number;
}) {
  if (rows.length === 0) return <p className="py-8 text-center text-sm text-muted-foreground">{empty}</p>;
  return (
    <div className="-m-4 overflow-x-auto">
      <table className="w-full text-sm" style={{ minWidth }}>
        <thead>
          <tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
            {columns.map((c) => <th key={c.header} scope="col" className={cn("px-4 py-2", c.align === "right" && "text-right")}>{c.header}</th>)}
          </tr>
        </thead>
        <tbody>
          {rows.map((row) => (
            <tr key={rowKey(row)} className="border-b last:border-0">
              {columns.map((c) => (
                <td key={c.header} className={cn("px-4 py-2.5 align-top", c.align === "right" && "text-right tabular-nums", c.className)}>{c.cell(row)}</td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

/** Loading, error and data states for one query. */
export function Loadable<T>({ query, children, height = "h-48" }: { query: UseQueryResult<T>; children: (data: T) => ReactNode; height?: string }) {
  if (query.isPending) return <Skeleton className={cn("w-full rounded-xl", height)} />;
  if (query.isError) return <ErrorState message={errorMessage(query.error)} onRetry={() => void query.refetch()} />;
  return <>{children(query.data)}</>;
}

export function ShiftStatus({ status }: { status: string }) {
  const s = SHIFT_STATUS[status] ?? { label: status, tone: "neutral" as const };
  return <StatusPill tone={s.tone}>{s.label}</StatusPill>;
}
export function ReconStatus({ status }: { status: string | null | undefined }) {
  if (!status) return <span className="text-xs text-muted-foreground">Not calculated</span>;
  const s = RECON_STATUS[status] ?? { label: status, tone: "neutral" as const };
  return <StatusPill tone={s.tone}>{s.label}</StatusPill>;
}
export function Verification({ value }: { value: string }) {
  const tone = value === "independently_verified" || value === "hardware_sourced" ? "success" : value === "inconsistent" ? "danger" : value === "evidence_attached" ? "gold" : "neutral";
  return <StatusPill tone={tone}>{VERIFICATION[value] ?? value}</StatusPill>;
}
export function DecisionStatus({ status }: { status: string }) {
  const tone = status === "approved" || status === "received" ? "success" : status === "rejected" || status === "received_with_mismatch" ? "danger" : "warning";
  return <StatusPill tone={tone}>{status.replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase())}</StatusPill>;
}

/** Real connection state of this device. Nothing is stored offline: an entry exists only once the server has accepted it. */
export function Connectivity() {
  const [online, setOnline] = useState(() => navigator.onLine);
  useEffect(() => {
    const on = () => setOnline(true);
    const off = () => setOnline(false);
    window.addEventListener("online", on);
    window.addEventListener("offline", off);
    return () => { window.removeEventListener("online", on); window.removeEventListener("offline", off); };
  }, []);
  return (
    <span role="status" className={cn("inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 text-xs font-semibold", online ? "bg-success/10 text-success" : "bg-destructive/10 text-destructive")}>
      {online ? <Wifi className="size-3.5" /> : <WifiOff className="size-3.5" />}
      {online ? "Online" : "Offline — nothing can be saved until the connection returns"}
    </span>
  );
}

/** Screens that record operations need one station. Returns it, or renders a chooser. */
export function useStation(): StationRow | null {
  const ws = useWorkspace();
  if (ws.stationId) return ws.stations.find((s) => s.id === ws.stationId) ?? null;
  return ws.stations.length === 1 ? (ws.stations[0] ?? null) : null;
}
export function StationChooser({ title = "Choose a station" }: { title?: string }) {
  const ws = useWorkspace();
  if (ws.stations.length === 0) return <EmptyState title="No stations" description="No stations have been assigned to you. Ask an organization owner for access." />;
  return (
    <div className="rounded-xl border bg-card p-5">
      <h2 className="text-base font-semibold">{title}</h2>
      <p className="mt-1 text-sm text-muted-foreground">This screen works on one station at a time.</p>
      <div className="mt-4 grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
        {ws.stations.filter((s) => s.status === "active").map((s) => (
          <button key={s.id} type="button" onClick={() => ws.setStationId(s.id)}
            className="flex min-h-12 items-center gap-2 rounded-lg border bg-background px-3 py-2 text-left text-sm font-medium hover:border-gold focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring">
            <MapPin className="size-4 shrink-0 text-gold-deep" /> <span className="truncate">{s.code} – {s.name}</span>
          </button>
        ))}
      </div>
    </div>
  );
}

/** Runs one checked action, shows the server's answer and refreshes operations data. */
export function useAct<A>(fn: (args: A) => Promise<unknown>, success: string, after?: () => void) {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: fn,
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["ops"] });
      toast.success(success);
      after?.();
    },
    onError: (e) => toast.error(errorMessage(e)),
  });
}

export interface Field {
  name: string; label: string;
  type?: "text" | "decimal" | "signed" | "integer" | "select" | "textarea" | "datetime" | "date" | "time";
  options?: { value: string; label: string }[];
  required?: boolean; hint?: string; placeholder?: string; unit?: string;
  show?: (values: Record<string, string>) => boolean;
}

export function formIsDirty(fields: Field[], values: Record<string, string>, initial: Record<string, string> = {}): boolean {
  return fields.some((field) => (values[field.name] ?? "") !== (initial[field.name] ?? ""));
}

export function FormDialog({ open, onOpenChange, title, description, fields, initial, submitLabel, onSubmit, pending, wide, smartScan }: {
  open: boolean; onOpenChange: (open: boolean) => void; title: string; description: string; fields: Field[];
  initial?: Record<string, string>; submitLabel?: string; onSubmit: (values: Record<string, string>) => void; pending: boolean; wide?: boolean;
  smartScan?: { kind: ScanKind; currency?: string | undefined };
}) {
  const { t } = useLanguage();
  const [values, setValues] = useState<Record<string, string>>(initial ?? {});
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [confirmDiscard, setConfirmDiscard] = useState(false);
  useEffect(() => {
    if (open) { setValues(initial ?? {}); setErrors({}); setConfirmDiscard(false); }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);
  const visible = fields.filter((f) => !f.show || f.show(values));
  const dirty = formIsDirty(fields, values, initial);

  useEffect(() => {
    if (!open || !dirty) return;
    const warn = (event: BeforeUnloadEvent) => {
      event.preventDefault();
      event.returnValue = "";
    };
    window.addEventListener("beforeunload", warn);
    return () => window.removeEventListener("beforeunload", warn);
  }, [dirty, open]);

  function requestClose() {
    if (pending) return;
    if (dirty) setConfirmDiscard(true);
    else onOpenChange(false);
  }

  function fillBlank(suggestions: Record<string, string>) {
    if (pending) return;
    const entries = Object.entries(suggestions).filter(([name]) =>
      !values[name]?.trim() && visible.some((field) => field.name === name));
    if (entries.length === 0) return;
    setValues((current) => {
      const next = { ...current };
      for (const [name, value] of entries) {
        if (!next[name]?.trim()) next[name] = value;
      }
      return next;
    });
    setErrors((current) => {
      const next = { ...current };
      for (const [name] of entries) delete next[name];
      return next;
    });
  }

  function submit(e: FormEvent) {
    e.preventDefault();
    if (pending) return;
    const next: Record<string, string> = {};
    for (const f of visible) {
      const v = (values[f.name] ?? "").trim();
      if (f.required && !v) next[f.name] = t("required");
      else if (v && f.type === "decimal" && !DECIMAL.test(v)) next[f.name] = t("decimalError");
      else if (v && f.type === "signed" && !SIGNED_DECIMAL.test(v)) next[f.name] = t("signedError");
      else if (v && f.type === "integer" && !/^\d+$/.test(v)) next[f.name] = t("integerError");
    }
    setErrors(next);
    const firstInvalid = visible.find((field) => next[field.name]);
    if (firstInvalid) {
      e.currentTarget.ownerDocument.getElementById(`f-${firstInvalid.name}`)?.focus();
      return;
    }
    const out: Record<string, string> = {};
    for (const f of visible) out[f.name] = (values[f.name] ?? "").trim();
    onSubmit(out);
  }

  return (
    <>
    <Dialog open={open} onOpenChange={(next) => next ? onOpenChange(true) : requestClose()}>
      <DialogContent className={cn("max-h-[92vh] w-[calc(100vw-1rem)] overflow-y-auto sm:w-full", wide && "sm:max-w-2xl")}>
        <DialogHeader>
          <DialogTitle>{title}</DialogTitle>
          <DialogDescription>{description}</DialogDescription>
        </DialogHeader>
        <form onSubmit={submit} className="space-y-3" noValidate aria-busy={pending}>
          {open && smartScan && <SmartScanReview {...smartScan} values={values} fillBlank={fillBlank} disabled={pending} />}
          {Object.keys(errors).length > 0 && <p role="alert" className="rounded-lg border border-destructive/30 bg-destructive/5 p-3 text-sm text-destructive">{t("formError")}</p>}
          <div className={cn("grid gap-3", wide && "sm:grid-cols-2")}>
            {visible.map((f) => {
              const id = `f-${f.name}`;
              const set = (v: string) => {
                setValues((p) => ({ ...p, [f.name]: v }));
                setErrors((p) => { const next = { ...p }; delete next[f.name]; return next; });
              };
              const v = values[f.name] ?? "";
              return (
                <div key={f.name} className={cn("space-y-1", f.type === "textarea" && wide && "sm:col-span-2")}>
                  <Label htmlFor={id}>{f.label}{f.unit ? ` (${f.unit})` : ""}{f.required ? "" : ` — ${t("optional")}`}</Label>
                  {f.type === "select" ? (
                    <Select value={v} onValueChange={set} disabled={pending}>
                      <SelectTrigger id={id} className="h-12" aria-invalid={!!errors[f.name]} aria-describedby={errors[f.name] ? `${id}-error` : undefined}><SelectValue placeholder={t("choose")} /></SelectTrigger>
                      <SelectContent>{(f.options ?? []).map((o) => <SelectItem key={o.value} value={o.value}>{o.label}</SelectItem>)}</SelectContent>
                    </Select>
                  ) : f.type === "textarea" ? (
                    <Textarea id={id} disabled={pending} aria-invalid={!!errors[f.name]} aria-describedby={errors[f.name] ? `${id}-error` : undefined} value={v} onChange={(e) => set(e.target.value)} rows={3} {...(f.placeholder ? { placeholder: f.placeholder } : {})} />
                  ) : (
                    <Input id={id} disabled={pending} aria-describedby={errors[f.name] ? `${id}-error` : undefined} value={v} onChange={(e) => set(e.target.value)} className="h-12 tabular-nums"
                      type={f.type === "datetime" ? "datetime-local" : f.type === "date" ? "date" : f.type === "time" ? "time" : "text"}
                      inputMode={f.type === "decimal" || f.type === "signed" ? "decimal" : f.type === "integer" ? "numeric" : "text"}
                      {...(f.placeholder ? { placeholder: f.placeholder } : {})}
                      autoComplete="off" aria-invalid={!!errors[f.name]} />
                  )}
                  {f.hint && <p className="text-xs text-muted-foreground">{f.hint}</p>}
                  {errors[f.name] && <p id={`${id}-error`} className="text-xs font-medium text-destructive">{errors[f.name]}</p>}
                </div>
              );
            })}
          </div>
          <DialogFooter>
            <Button type="button" variant="outline" disabled={pending} className="min-h-12 sm:min-h-10" onClick={requestClose}>{t("cancel")}</Button>
            <Button type="submit" className="min-h-12 sm:min-h-10" disabled={pending}>{pending ? t("saving") : submitLabel ?? t("save")}</Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
    <AlertDialog open={confirmDiscard} onOpenChange={setConfirmDiscard}>
      <AlertDialogContent className="w-[calc(100vw-1rem)] sm:w-full">
        <AlertDialogHeader>
          <AlertDialogTitle>{t("discardTitle")}</AlertDialogTitle>
          <AlertDialogDescription>{t("discardDescription")}</AlertDialogDescription>
        </AlertDialogHeader>
        <AlertDialogFooter>
          <AlertDialogCancel>{t("keepEditing")}</AlertDialogCancel>
          <AlertDialogAction onClick={() => { setConfirmDiscard(false); onOpenChange(false); }}>{t("discard")}</AlertDialogAction>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
    </>
  );
}

/** Approve or reject with a reason; the server refuses a decision by the person who entered the record. */
export function DecideButtons({ onDecide, pending, reasonRequiredToApprove = false, approveDisabled = false }: {
  onDecide: (approve: boolean, reason: string) => void; pending: boolean; reasonRequiredToApprove?: boolean; approveDisabled?: boolean;
}) {
  const [mode, setMode] = useState<"approve" | "reject" | null>(null);
  return (
    <>
      <div className="flex justify-end gap-1.5">
        <Button size="sm" disabled={pending || approveDisabled} onClick={() => (reasonRequiredToApprove ? setMode("approve") : onDecide(true, ""))}>Approve</Button>
        <Button size="sm" variant="outline" disabled={pending} onClick={() => setMode("reject")}>Reject</Button>
      </div>
      <FormDialog open={mode !== null} onOpenChange={(o) => !o && setMode(null)} pending={pending}
        title={mode === "approve" ? "Approve" : "Reject"} description="Your decision and reason are recorded and cannot be changed."
        fields={[{ name: "reason", label: "Reason", type: "textarea", required: true }]} submitLabel={mode === "approve" ? "Approve" : "Reject"}
        onSubmit={(v) => { if (mode === "approve" && approveDisabled) return; onDecide(mode === "approve", v["reason"] ?? ""); setMode(null); }} />
    </>
  );
}

export function Stat({ label, value, note, tone }: { label: string; value: string; note?: ReactNode; tone?: "danger" | "success" }) {
  return (
    <div className="rounded-xl border bg-card p-4 shadow-card">
      <div className="text-xs font-medium text-muted-foreground">{label}</div>
      <div className={cn("mt-1 truncate text-xl font-bold tabular-nums tracking-tight", tone === "danger" && "text-destructive", tone === "success" && "text-success")}>{value}</div>
      {note && <div className="mt-1 text-xs text-muted-foreground">{note}</div>}
    </div>
  );
}

export function Notice({ tone = "info", children }: { tone?: "info" | "warning" | "danger"; children: ReactNode }) {
  const cls = tone === "danger" ? "border-destructive/30 bg-destructive/5" : tone === "warning" ? "border-warning/30 bg-warning/5" : "border-border bg-accent/60";
  return <div className={cn("rounded-lg border px-3 py-2 text-[13px] leading-relaxed", cls)}>{children}</div>;
}

export function RangeInputs({ from, to, onChange }: { from: string; to: string; onChange: (from: string, to: string) => void }) {
  return (
    <div className="flex items-center gap-1.5">
      <Input type="date" value={from} max={to} onChange={(e) => e.target.value && onChange(e.target.value, to)} className="h-9 w-[150px] bg-card text-[13px]" aria-label="From date" />
      <span className="text-xs text-muted-foreground">to</span>
      <Input type="date" value={to} min={from} onChange={(e) => e.target.value && onChange(from, e.target.value)} className="h-9 w-[150px] bg-card text-[13px]" aria-label="To date" />
    </div>
  );
}

/** Names of people the signed-in person is allowed to see; anyone else is shown without a name. */
export function usePeople(): (id: string | null | undefined) => string {
  const ws = useWorkspace();
  const q = useQuery({
    queryKey: ["ops", "people", ws.org.id],
    queryFn: () => list<{ id: string; full_name: string; email: string }>(db.from("profiles").select("id, full_name, email")),
    staleTime: 300_000,
  });
  return (id) => {
    if (!id) return "—";
    if (id === ws.user.id) return "You";
    const p = q.data?.find((x) => x.id === id);
    if (p) return p.full_name || p.email;
    return ws.org.isDemo ? "Demonstration staff" : "Another team member";
  };
}

export function stationScope(ws: ReturnType<typeof useWorkspace>): string[] {
  const ids = ws.stationId ? [ws.stationId] : ws.stations.filter((s) => !ws.entityId || s.legal_entity_id === ws.entityId).map((s) => s.id);
  return ids;
}
