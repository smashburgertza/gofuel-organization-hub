import { useEffect, useMemo, useState } from "react";
import { createFileRoute, Link, useNavigate } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Check, ChevronLeft, ChevronRight, Plus, Trash2 } from "lucide-react";

import { useWorkspace, type StationRow } from "@/lib/workspace";
import { useLanguage } from "@/lib/language-context";
import type { MessageKey } from "@/lib/language";
import { db, DECIMAL, fuelOverviewQuery, list, newKey, rpc, type OverviewNozzle } from "@/lib/ops";
import { formatDate, formatMoney, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { cn } from "@/lib/utils";
import { EmptyState, PageHeader } from "@/components/app/page";
import { Connectivity, Loadable, Notice, StationChooser, useAct, useStation } from "@/components/app/ops";
import { TankInput } from "@/components/app/tank-input";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Textarea } from "@/components/ui/textarea";

export const Route = createFileRoute("/_authenticated/_app/operations/open-shift")({
  head: () => pageHead("Open Shift", "Guided opening of a shift: people, carried-forward meter readings, tank readings and cash float."),
  component: OpenShiftPage,
});

interface Draft {
  key: string; step: number; templateId: string; name: string;
  staff: { person_name: string; duty: string }[]; excluded: string[]; metersConfirmed: boolean;
  tanks: Record<string, string>; float: string; floatNote: string; notes: string; confirmed: boolean;
}
const STEPS: MessageKey[] = ["shift", "people", "pumps", "tanks", "float", "review"];
const draftKey = (userId: string, stationId: string, day: string) => `gofuel.open-shift.${userId}.${stationId}.${day}`;

function OpenShiftPage() {
  const { t } = useLanguage();
  const ws = useWorkspace();
  const station = useStation();
  if (!station) return <div><PageHeader section="Fuel Operations" title={t("openShift")} description="Guided opening of a shift." /><StationChooser /></div>;
  if (!ws.can("operations.create", { entityId: station.legal_entity_id, stationId: station.id })) {
    return <div><PageHeader section="Fuel Operations" title={t("openShift")} description="Guided opening of a shift." /><EmptyState title="Opening shifts is not part of your role at this station" description="A station manager or supervisor opens shifts." /></div>;
  }
  return <Gate key={station.id} station={station} />;
}

interface BusinessDay { business_date: string; day_start: string; locked: boolean }

/** The business day is worked out by the server from the station's day start and the organization's time zone; it is never chosen here. */
function Gate({ station }: { station: StationRow }) {
  const { t } = useLanguage();
  const day = useQuery({ queryKey: ["ops", "business-day", station.id], queryFn: () => rpc<BusinessDay>("station_business_day", { _station: station.id }), refetchOnWindowFocus: true });
  const head = <PageHeader section="Fuel Operations" title={t("openShift")} description={`${station.code} – ${station.name}`} actions={<Connectivity />} />;
  return (
    <div className="mx-auto max-w-3xl">
      {head}
      <Loadable query={day}>
        {(d) => (d.locked ? (
          <EmptyState title={`The business day ${formatDate(d.business_date)} is closed`}
            description={`Its daily report is approved and locked, so no shift can be added to it. The next business day starts at ${d.day_start.slice(0, 5)}. A late entry for a closed day needs a separately authorised correction, which is not available yet.`} />
        ) : <Wizard key={d.business_date} station={station} day={d} />)}
      </Loadable>
    </div>
  );
}

function nozzleProblem(n: OverviewNozzle): string | null {
  if (n.status !== "active") return "Inactive";
  if (n.open_shift_id) return "Already in an open shift";
  if (n.tanks.length === 0) return "Not connected to a tank";
  if (!n.price) return "No selling price in effect";
  if (n.current_reading === null) return "No approved opening meter reading";
  return null;
}

function Wizard({ station, day }: { station: StationRow; day: BusinessDay }) {
  const ws = useWorkspace();
  const { t } = useLanguage();
  const storageKey = draftKey(ws.user.id, station.id, day.business_date);
  const navigate = useNavigate();
  const canCash = ws.can("cash.create", { entityId: station.legal_entity_id, stationId: station.id });
  const fuel = useQuery(fuelOverviewQuery(ws.org.id, null, station.id));
  const config = useQuery({
    queryKey: ["ops", "open-config", station.id],
    queryFn: async () => {
      const [settings, templates] = await Promise.all([
        list<{ standard_float: string }>(db.from("station_settings").select("standard_float::text").eq("station_id", station.id)),
        list<{ id: string; name: string; start_time: string; end_time: string }>(db.from("shift_templates").select("id, name, start_time, end_time").eq("station_id", station.id).eq("is_active", true).order("start_time")),
      ]);
      return { standardFloat: settings[0]?.standard_float ?? "0.00", templates };
    },
  });
  const [draft, setDraft] = useState<Draft>(() => {
    const blank: Draft = { key: newKey(), step: 0, templateId: "", name: "", staff: [{ person_name: "", duty: "supervisor" }], excluded: [], metersConfirmed: false, tanks: {}, float: "", floatNote: "", notes: "", confirmed: false };
    try {
      const saved = window.localStorage.getItem(storageKey);
      if (saved) { const d = JSON.parse(saved) as Draft & { day?: string }; if (d.day === day.business_date) return { ...blank, ...d, confirmed: false }; }
    } catch { /* an unreadable draft is ignored */ }
    return blank;
  });
  const [resumed] = useState(() => { try { return window.localStorage.getItem(storageKey) !== null; } catch { return false; } });
  const [error, setError] = useState<string | null>(null);
  useEffect(() => { try { window.localStorage.setItem(storageKey, JSON.stringify({ ...draft, day: day.business_date })); } catch { /* Local storage may be unavailable; keep the current form in memory. */ } }, [draft, storageKey, day.business_date]);
  const set = (patch: Partial<Draft>) => { setDraft((d) => ({ ...d, ...patch })); setError(null); };

  const nozzles = useMemo(() => fuel.data?.nozzles ?? [], [fuel.data]);
  const usable = nozzles.filter((n) => nozzleProblem(n) === null);
  const chosen = usable.filter((n) => !draft.excluded.includes(n.id));
  const tankIds = [...new Set(chosen.flatMap((n) => n.tanks.map((t) => t.tank_id)))];
  const tanks = (fuel.data?.tanks ?? []).filter((t) => tankIds.includes(t.id));
  const staff = draft.staff.filter((s) => s.person_name.trim());
  const standardFloat = config.data?.standardFloat ?? "0.00";

  const open = useAct(() => rpc<string>("open_shift", {
    _station: station.id, _business_date: day.business_date, _name: draft.name.trim(), _template: draft.templateId || null,
    _nozzles: chosen.map((n) => ({ nozzle_id: n.id, reading: n.current_reading })),
    _tanks: tanks.map((t) => (t.measurement_method === "manual_dip" ? { tank_id: t.id, dip_mm: draft.tanks[t.id] } : { tank_id: t.id, volume_litres: draft.tanks[t.id] })),
    _float: canCash ? draft.float : null, _float_note: canCash ? draft.floatNote : null, _staff: staff, _notes: draft.notes, _idempotency_key: draft.key,
  }).then((id) => { try { window.localStorage.removeItem(storageKey); } catch { /* Server already accepted the shift. */ } void navigate({ to: "/operations/shifts/$shiftId", params: { shiftId: id } }); }), "Shift opened");

  function check(step: number): string | null {
    if (step === 0 && !draft.name.trim()) return "Choose a shift or type its name.";
    if (step === 1 && staff.length === 0) return "Enter at least one person on duty.";
    if (step === 2 && chosen.length === 0) return "Choose at least one nozzle.";
    if (step === 2 && !draft.metersConfirmed) return "Confirm that the carried-forward readings match the meters.";
    if (step === 3) { const missing = tanks.find((t) => !DECIMAL.test((draft.tanks[t.id] ?? "").trim())); if (missing) return `Enter the opening reading for tank ${missing.code}.`; }
    if (step === 4 && canCash && !DECIMAL.test(draft.float.trim())) return "Enter the opening cash float (0 if there is none).";
    return null;
  }
  function next() { const e = check(draft.step); if (e) setError(e); else set({ step: draft.step + 1 }); }

  return (
    <div>
      <ol className="mb-4 flex gap-1" aria-label="Steps">
        {STEPS.map((s, i) => (
          <li key={s} className={cn("h-1.5 flex-1 rounded-full", i <= draft.step ? "bg-primary" : "bg-border")} aria-current={i === draft.step ? "step" : undefined}><span className="sr-only">{t(s)}</span></li>
        ))}
      </ol>
      <Loadable query={fuel}>
        {() => (
          <div className="rounded-xl border bg-card p-4 shadow-card sm:p-6">
            <div className="mb-4 flex items-baseline justify-between gap-2">
              <h2 className="text-lg font-bold">{t("step")} {draft.step + 1} {t("of")} {STEPS.length}: {t(STEPS[draft.step]!)}</h2>
              {resumed && draft.step < 5 && <span className="text-xs font-medium text-muted-foreground">{t("notSaved")}</span>}
            </div>

            {draft.step === 0 && (
              <div className="space-y-4">
                <div className="rounded-lg border bg-accent/60 px-3 py-2 text-sm">
                  <div className="text-xs font-medium text-muted-foreground">Business date</div>
                  <div className="font-semibold">{formatDate(day.business_date)}</div>
                  <p className="mt-0.5 text-xs text-muted-foreground">Set by the station's day start ({day.day_start.slice(0, 5)}). It cannot be chosen: a shift always belongs to the business day in which it opens.</p>
                </div>
                {(config.data?.templates.length ?? 0) > 0 && (
                  <div className="space-y-1">
                    <Label htmlFor="tpl">Shift</Label>
                    <Select value={draft.templateId || "other"} onValueChange={(v) => { const t = config.data?.templates.find((x) => x.id === v); set({ templateId: t ? t.id : "", name: t ? t.name : "" }); }}>
                      <SelectTrigger id="tpl" className="h-12"><SelectValue /></SelectTrigger>
                      <SelectContent>
                        {config.data?.templates.map((t) => <SelectItem key={t.id} value={t.id}>{t.name} ({t.start_time.slice(0, 5)}–{t.end_time.slice(0, 5)})</SelectItem>)}
                        <SelectItem value="other">Another shift</SelectItem>
                      </SelectContent>
                    </Select>
                  </div>
                )}
                {!draft.templateId && (
                  <div className="space-y-1">
                    <Label htmlFor="nm">Shift name</Label>
                    <Input id="nm" className="h-12" value={draft.name} onChange={(e) => set({ name: e.target.value })} placeholder="For example Day or Night" maxLength={60} />
                  </div>
                )}
              </div>
            )}

            {draft.step === 1 && (
              <div className="space-y-3">
                <p className="text-sm text-muted-foreground">Enter the people on duty. Full staff records arrive with the People module; names typed here are kept with this shift.</p>
                {draft.staff.map((s, i) => (
                  <div key={i} className="grid grid-cols-[minmax(0,1fr)_130px_auto] gap-2">
                    <Input className="h-12" value={s.person_name} aria-label={`Name of person ${i + 1}`} placeholder="Name" onChange={(e) => set({ staff: draft.staff.map((x, j) => (j === i ? { ...x, person_name: e.target.value } : x)) })} />
                    <Select value={s.duty} onValueChange={(v) => set({ staff: draft.staff.map((x, j) => (j === i ? { ...x, duty: v } : x)) })}>
                      <SelectTrigger className="h-12" aria-label={`Duty of person ${i + 1}`}><SelectValue /></SelectTrigger>
                      <SelectContent><SelectItem value="supervisor">Supervisor</SelectItem><SelectItem value="cashier">Cashier</SelectItem><SelectItem value="attendant">Attendant</SelectItem><SelectItem value="other">Other</SelectItem></SelectContent>
                    </Select>
                    <Button type="button" variant="ghost" size="icon" className="size-12" aria-label="Remove person" disabled={draft.staff.length === 1} onClick={() => set({ staff: draft.staff.filter((_, j) => j !== i) })}><Trash2 /></Button>
                  </div>
                ))}
                <Button type="button" variant="outline" onClick={() => set({ staff: [...draft.staff, { person_name: "", duty: "attendant" }] })}><Plus /> Add person</Button>
              </div>
            )}

            {draft.step === 2 && (
              <div className="space-y-3">
                <Notice>Opening readings are carried forward from the last accepted closing reading or approved meter event. They cannot be typed over: if a meter shows something else, record a meter event under Pumps → Meter History and have it approved.</Notice>
                {nozzles.length === 0 && <p className="text-sm text-muted-foreground">No nozzles are configured for this station.</p>}
                <ul className="divide-y rounded-lg border">
                  {nozzles.map((n) => {
                    const problem = nozzleProblem(n);
                    const on = !problem && !draft.excluded.includes(n.id);
                    return (
                      <li key={n.id} className="flex items-center gap-3 p-3">
                        <Checkbox id={`n-${n.id}`} className="size-5" checked={on} disabled={!!problem}
                          onCheckedChange={(c) => set({ excluded: c ? draft.excluded.filter((x) => x !== n.id) : [...draft.excluded, n.id], metersConfirmed: false })} />
                        <label htmlFor={`n-${n.id}`} className="min-w-0 flex-1">
                          <div className="font-semibold">{n.pump_code} / {n.code} <span className="font-normal text-muted-foreground">{n.product_name}</span></div>
                          {problem ? <div className="text-xs font-medium text-destructive">{problem}</div> : <div className="truncate text-xs text-muted-foreground">{n.reading_source}</div>}
                        </label>
                        <div className="text-right text-lg font-bold tabular-nums">{n.current_reading === null ? "—" : formatQuantity(n.current_reading)}</div>
                      </li>
                    );
                  })}
                </ul>
                <label className="flex items-start gap-3 rounded-lg border p-3 text-sm">
                  <Checkbox className="mt-0.5 size-5" checked={draft.metersConfirmed} onCheckedChange={(c) => set({ metersConfirmed: c === true })} />
                  <span>I have compared these readings with the meters of the chosen nozzles and they match.</span>
                </label>
              </div>
            )}

            {draft.step === 3 && (
              <div className="space-y-4">
                {tanks.map((t) => <TankInput key={t.id} tank={t} value={draft.tanks[t.id] ?? ""} onChange={(v) => set({ tanks: { ...draft.tanks, [t.id]: v } })} />)}
                {tanks.length === 0 && <p className="text-sm text-muted-foreground">Choose nozzles first.</p>}
              </div>
            )}

            {draft.step === 4 && (
              <div className="space-y-4">
                {canCash ? (
                  <>
                    <div className="space-y-1">
                      <Label htmlFor="fl">Opening cash float ({ws.org.currency})</Label>
                      <Input id="fl" className="h-14 text-xl font-bold tabular-nums" inputMode="decimal" value={draft.float} onChange={(e) => set({ float: e.target.value })} placeholder="0" />
                      <p className="text-xs text-muted-foreground">Standard float for this station: {formatMoney(standardFloat, ws.org.currency)}.</p>
                    </div>
                    <div className="space-y-1">
                      <Label htmlFor="fn">Explanation — required when the float differs from the standard float</Label>
                      <Textarea id="fn" rows={2} value={draft.floatNote} onChange={(e) => set({ floatNote: e.target.value })} />
                    </div>
                  </>
                ) : <Notice>Recording cash is not part of your role, so you do not declare a float. The station's standard float is carried and marked as not confirmed until a cashier or manager counts it.</Notice>}
                <div className="space-y-1">
                  <Label htmlFor="nt">Opening notes or issues — optional</Label>
                  <Textarea id="nt" rows={2} value={draft.notes} onChange={(e) => set({ notes: e.target.value })} />
                </div>
              </div>
            )}

            {draft.step === 5 && (
              <div className="space-y-3 text-sm">
                <dl className="grid grid-cols-[auto_minmax(0,1fr)] gap-x-4 gap-y-2">
                  <dt className="text-muted-foreground">Shift</dt><dd className="font-medium">{draft.name} — business date {formatDate(day.business_date)}</dd>
                  <dt className="text-muted-foreground">On duty</dt><dd>{staff.map((s) => `${s.person_name} (${s.duty})`).join(", ")}</dd>
                  <dt className="text-muted-foreground">Nozzles</dt><dd className="tabular-nums">{chosen.map((n) => `${n.code} ${formatQuantity(n.current_reading)}`).join(" · ")}</dd>
                  <dt className="text-muted-foreground">Tanks</dt><dd className="tabular-nums">{tanks.map((t) => `${t.code} ${formatQuantity(draft.tanks[t.id])} ${t.measurement_method === "manual_dip" ? "mm" : "L"}`).join(" · ")}</dd>
                  <dt className="text-muted-foreground">Float</dt><dd className="tabular-nums">{canCash ? <>{formatMoney(draft.float, ws.org.currency)}{draft.floatNote ? ` — ${draft.floatNote}` : ""}</> : "Standard float, not confirmed"}</dd>
                </dl>
                <label className="flex items-start gap-3 rounded-lg border p-3">
                  <Checkbox className="mt-0.5 size-5" checked={draft.confirmed} onCheckedChange={(c) => set({ confirmed: c === true })} />
                  <span>I confirm these opening details are correct. Opening the shift records my name and the time.</span>
                </label>
              </div>
            )}

            {error && <p role="alert" className="mt-4 text-sm font-medium text-destructive">{error}</p>}
            <div className="mt-6 flex items-center justify-between gap-2">
              {draft.step === 0 ? <Button asChild variant="ghost"><Link to="/operations/daily">{t("cancel")}</Link></Button>
                : <Button type="button" variant="outline" className="h-12" onClick={() => set({ step: draft.step - 1 })}><ChevronLeft /> {t("back")}</Button>}
              {draft.step < 5 ? <Button type="button" className="h-12 px-6" onClick={next}>{t("next")} <ChevronRight /></Button>
                : <Button type="button" className="h-12 px-6" disabled={!draft.confirmed || open.isPending} onClick={() => open.mutate(undefined)}><Check /> {open.isPending ? t("opening") : t("openShift")}</Button>}
            </div>
          </div>
        )}
      </Loadable>
    </div>
  );
}
