import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Pencil, Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { db, list, rpc } from "@/lib/ops";
import { formatMoney, formatQuantity } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, Notice, StationChooser, useAct, useStation } from "@/components/app/ops";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/stations/configuration")({
  head: () => pageHead("Station Configuration", "Operating calendar, shift patterns, reporting tolerances and opening balances of a station."),
  component: Configuration,
});

interface Settings {
  business_day_start: string; is_24_hours: boolean; standard_float: string; fuel_variance_abs_litres: string; fuel_variance_pct: string; cash_variance_abs: string; sales_gap_abs: string;
  delivery_variance_abs_litres: string; critical_multiplier: string; case_response_hours: number; late_report_hours: number; negative_stock_policy: string;
}
interface Template { id: string; name: string; start_time: string; end_time: string; is_active: boolean }
const DEFAULTS: Settings = { business_day_start: "00:00:00", is_24_hours: false, standard_float: "0.00", fuel_variance_abs_litres: "0.000", fuel_variance_pct: "0.0000", cash_variance_abs: "0.00", sales_gap_abs: "0.00",
  delivery_variance_abs_litres: "0.000", critical_multiplier: "5.00", case_response_hours: 48, late_report_hours: 12, negative_stock_policy: "block" };

function Configuration() {
  const ws = useWorkspace();
  const station = useStation();
  const [editSettings, setEditSettings] = useState(false);
  const [template, setTemplate] = useState<Template | "new" | null>(null);
  const settings = useQuery({
    queryKey: ["ops", "settings", station?.id], enabled: !!station,
    queryFn: async () => (await list<Settings>(db.from("station_settings").select("business_day_start, is_24_hours, standard_float::text, fuel_variance_abs_litres::text, fuel_variance_pct::text, cash_variance_abs::text, sales_gap_abs::text, delivery_variance_abs_litres::text, critical_multiplier::text, case_response_hours, late_report_hours, negative_stock_policy").eq("station_id", station!.id)))[0] ?? null,
  });
  const templates = useQuery({
    queryKey: ["ops", "templates", station?.id], enabled: !!station,
    queryFn: () => list<Template>(db.from("shift_templates").select("id, name, start_time, end_time, is_active").eq("station_id", station!.id).order("start_time")),
  });
  const save = useAct((v: Record<string, string>) => rpc("save_station_settings", { _station: station!.id, _settings: { ...v, is_24_hours: v["is_24_hours"] === "yes" } }), "Configuration saved", () => setEditSettings(false));
  const saveTemplate = useAct((v: Record<string, string>) => rpc("save_shift_template", { _station: station!.id, _id: template && template !== "new" ? template.id : null, _name: v["name"], _start: v["start"], _end: v["end"], _is_active: v["active"] === "yes" }), "Shift pattern saved", () => setTemplate(null));
  const canConfigure = !!station && ws.can("operations.configure", { entityId: station.legal_entity_id, stationId: station.id });
  const cur = ws.org.currency;

  return (
    <div>
      <PageHeader section="Stations" title="Station Configuration" description={station ? `${station.code} – ${station.name}` : "Configuration of one station."} />
      {!station ? <StationChooser /> : (
        <div className="space-y-4">
          <Panel title="Operating calendar and reporting tolerances" description="A difference inside the tolerance is reconciled. Outside it, a case is opened; beyond the critical multiple it is a critical exception."
            action={canConfigure ? <Button size="sm" variant="outline" onClick={() => setEditSettings(true)}><Pencil /> Edit</Button> : undefined}>
            <Loadable query={settings}>
              {(row) => {
                const s = row ?? DEFAULTS;
                const items: [string, string][] = [
                  ["Business day starts", `${s.business_day_start.slice(0, 5)} (${ws.org.timezone})`],
                  ["Open 24 hours", s.is_24_hours ? "Yes" : "No"],
                  ["Standard cash float", formatMoney(s.standard_float, cur)],
                  ["Fuel variance tolerance", `${formatQuantity(s.fuel_variance_abs_litres)} L or ${s.fuel_variance_pct}% of gross litres dispensed from the tank in the shift, whichever is greater`],
                  ["Cash variance tolerance", formatMoney(s.cash_variance_abs, cur)],
                  ["Sales allocation gap tolerance", formatMoney(s.sales_gap_abs, cur)],
                  ["Delivery variance tolerance", `${formatQuantity(s.delivery_variance_abs_litres)} L`],
                  ["Critical beyond", `${s.critical_multiplier} times the tolerance`],
                  ["Response time for a case", `${s.case_response_hours} hours`],
                  ["A report is late after", `${s.late_report_hours} hours from the end of its business date`],
                  ["Book stock below zero", s.negative_stock_policy === "block" ? "Refused" : "Allowed as an exception that opens a case"],
                ];
                return (
                  <>
                    {!row && <div className="mb-3"><Notice tone="warning">Nothing has been configured for this station: every tolerance is zero, so any difference opens a case.</Notice></div>}
                    <dl className="grid gap-x-6 gap-y-2 text-sm sm:grid-cols-[minmax(0,240px)_minmax(0,1fr)]">
                      {items.map(([k, v]) => <div key={k} className="contents"><dt className="text-muted-foreground">{k}</dt><dd className="font-medium">{v}</dd></div>)}
                    </dl>
                  </>
                );
              }}
            </Loadable>
          </Panel>
          <Panel title="Shift patterns" description="The shifts this station normally runs. A pattern with no report for a business date is listed as missing on the daily report. A night shift may end after midnight."
            action={canConfigure ? <Button size="sm" onClick={() => setTemplate("new")}><Plus /> Add shift pattern</Button> : undefined}>
            <Loadable query={templates}>
              {(rows) => (
                <DataTable rows={rows} rowKey={(r) => r.id} empty="No shift patterns. Shifts can still be opened with a typed name." minWidth={480}
                  columns={[
                    { header: "Shift", cell: (r) => <span className="font-semibold">{r.name}</span> },
                    { header: "Starts", cell: (r) => r.start_time.slice(0, 5) },
                    { header: "Ends", cell: (r) => `${r.end_time.slice(0, 5)}${r.end_time <= r.start_time ? " next day" : ""}` },
                    { header: "Status", cell: (r) => <StatusPill tone={r.is_active ? "success" : "neutral"}>{r.is_active ? "Active" : "Inactive"}</StatusPill> },
                    { header: "", align: "right", cell: (r) => (canConfigure ? <Button size="sm" variant="ghost" aria-label={`Edit ${r.name}`} onClick={() => setTemplate(r)}><Pencil /></Button> : null) },
                  ]} />
              )}
            </Loadable>
          </Panel>
          <Panel title="Opening balances" description="Set once when the station starts on GoFuel AI. Each needs approval by a second person.">
            <ul className="space-y-2 text-sm">
              <li><Link to="/inventory/adjustments" className="font-semibold text-gold-deep hover:underline">Opening stock of each tank</Link> — an adjustment of type Opening stock.</li>
              <li><Link to="/pumps/meter-history" className="font-semibold text-gold-deep hover:underline">Opening meter reading of each nozzle</Link> — a meter event of type Opening reading.</li>
              <li>Opening cash float — the standard float above, confirmed when each shift is opened.</li>
              <li><Link to="/inventory/calibration" className="font-semibold text-gold-deep hover:underline">Calibration chart of each dip tank</Link> and <Link to="/sales/prices" className="font-semibold text-gold-deep hover:underline">selling prices</Link>.</li>
            </ul>
          </Panel>
        </div>
      )}
      <FormDialog wide open={editSettings} onOpenChange={setEditSettings} title="Operating calendar and tolerances" description="Changes apply to reports submitted from now on. Earlier reconciliations keep the tolerance they were calculated with." pending={save.isPending}
        initial={(() => { const s = settings.data ?? DEFAULTS; return { business_day_start: s.business_day_start.slice(0, 5), is_24_hours: s.is_24_hours ? "yes" : "no", standard_float: s.standard_float, fuel_variance_abs_litres: s.fuel_variance_abs_litres, fuel_variance_pct: s.fuel_variance_pct,
          cash_variance_abs: s.cash_variance_abs, sales_gap_abs: s.sales_gap_abs, delivery_variance_abs_litres: s.delivery_variance_abs_litres, critical_multiplier: s.critical_multiplier, case_response_hours: String(s.case_response_hours), late_report_hours: String(s.late_report_hours), negative_stock_policy: s.negative_stock_policy }; })()}
        onSubmit={(v) => save.mutate(v)}
        fields={[
          { name: "business_day_start", label: "Business day starts", type: "time", required: true, hint: "A shift opened before this time belongs to the previous business date." },
          { name: "is_24_hours", label: "Open 24 hours", type: "select", required: true, options: [{ value: "no", label: "No" }, { value: "yes", label: "Yes" }] },
          { name: "standard_float", label: "Standard cash float", unit: cur, type: "decimal", required: true },
          { name: "fuel_variance_abs_litres", label: "Fuel variance tolerance", unit: "L", type: "decimal", required: true },
          { name: "fuel_variance_pct", label: "Fuel variance tolerance", unit: "% of gross litres", type: "decimal", required: true },
          { name: "cash_variance_abs", label: "Cash variance tolerance", unit: cur, type: "decimal", required: true },
          { name: "sales_gap_abs", label: "Sales allocation gap tolerance", unit: cur, type: "decimal", required: true },
          { name: "delivery_variance_abs_litres", label: "Delivery variance tolerance", unit: "L", type: "decimal", required: true },
          { name: "critical_multiplier", label: "Critical beyond this multiple of the tolerance", type: "decimal", required: true },
          { name: "case_response_hours", label: "Response time for a case", unit: "hours", type: "integer", required: true },
          { name: "late_report_hours", label: "A report is late after", unit: "hours", type: "integer", required: true },
          { name: "negative_stock_policy", label: "If book stock would go below zero", type: "select", required: true, options: [{ value: "block", label: "Refuse the entry" }, { value: "exception", label: "Allow it and open a case" }] },
        ]} />
      <FormDialog open={template !== null} onOpenChange={(o) => !o && setTemplate(null)} title={template === "new" ? "Add shift pattern" : "Edit shift pattern"} description="An end time earlier than the start time means the shift ends the next day." pending={saveTemplate.isPending}
        initial={template && template !== "new" ? { name: template.name, start: template.start_time.slice(0, 5), end: template.end_time.slice(0, 5), active: template.is_active ? "yes" : "no" } : { active: "yes" }}
        onSubmit={(v) => saveTemplate.mutate(v)}
        fields={[
          { name: "name", label: "Shift name", required: true, placeholder: "Day" },
          { name: "start", label: "Starts", type: "time", required: true },
          { name: "end", label: "Ends", type: "time", required: true },
          { name: "active", label: "Status", type: "select", required: true, options: [{ value: "yes", label: "Active" }, { value: "no", label: "Inactive" }] },
        ]} />
    </div>
  );
}
