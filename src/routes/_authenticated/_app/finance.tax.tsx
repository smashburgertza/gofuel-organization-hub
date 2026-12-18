import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { monthToDate } from "@/lib/finance";
import { type TaxCode, type TaxReport } from "@/lib/money";
import { rpc, validateRange } from "@/lib/ops";
import { formatDate, formatMoney } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, Notice, RangeInputs, Stat, useAct } from "@/components/app/ops";
import { Amount, EntityChooser, NotAllowed, useEntity } from "@/components/app/finance";
import { CsvButton, useFinSetup } from "@/components/app/money";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/finance/tax")({
  validateSearch: validateRange,
  head: () => pageHead("Tax Management", "Tax on sales and purchases recorded in the ledger for a period, and the tax codes of a legal entity."),
  component: TaxPage,
});

const APPLIES: Record<string, string> = { sales: "Sales", purchases: "Purchases", both: "Sales and purchases" };

function TaxPage() {
  const ws = useWorkspace();
  const entity = useEntity();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const { from, to } = monthToDate(search, ws.org.timezone);
  const allowed = ws.canAnywhere("finance.view");
  const setup = useFinSetup();
  const [editing, setEditing] = useState<TaxCode | "new" | null>(null);
  const query = useQuery({ queryKey: ["ops", "money", "tax", ws.org.id, entity?.id, from, to], enabled: allowed && !!entity, queryFn: () => rpc<TaxReport>("tax_report", { _org: ws.org.id, _entity: entity?.id, _from: from, _to: to }) });
  const save = useAct((v: Record<string, string>) => rpc("save_tax_code", { _entity: entity?.id, _id: editing !== "new" && editing ? editing.id : null, _code: v["code"], _name: v["name"], _rate: v["rate"], _applies: v["applies"], _active: v["active"] === "yes" }), "Tax code saved", () => setEditing(null));
  const canConfigure = setup.data?.can["ledger.configure"] ?? false;
  const header = <PageHeader section="Finance and Accounting" title="Tax Management" description="Tax recorded in the ledger. This is a working paper for your accountant, not a tax return, and nothing is sent to any authority."
    actions={<><RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />
      {query.data && <CsvButton name={`tax-${from}-${to}`} rows={() => [["Code", "Name", "Rate %", "For", "Amount before tax", "Tax"], ...query.data.by_code.map((r) => [r.code, r.name, r.rate_pct, r.side, r.base, r.tax])]} />}</>} />;
  if (!allowed) return <div>{header}<NotAllowed what="Financial statements" /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  const t = editing && editing !== "new" ? editing : null;
  return (
    <div>
      {header}
      <div className="space-y-4">
        <Loadable query={query}>
          {(d) => (
            <>
              <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
                <Stat label="Tax on sales in the period" value={formatMoney(d.tax_on_sales, d.currency)} note={`${formatMoney(d.from_station_reports, d.currency)} from station reports`} />
                <Stat label="Tax on purchases in the period" value={formatMoney(d.tax_on_purchases, d.currency)} note="From expenses and supplier invoices with a tax code" />
                <Stat label="Net for the period" value={formatMoney(d.net_for_period, d.currency)} note="Tax on sales less tax on purchases" />
                <Stat label="Net position in the ledger" value={formatMoney(d.net_position, d.currency)} note={`As at ${formatDate(d.to)}, payments to the authority included`} />
              </div>
              {d.sales_tax_policy === "not_set" && <Notice tone="warning">Tax on fuel sales has not been chosen for this legal entity, so station sales cannot be posted. Choose it in <Link to="/finance/settings" className="font-medium underline">Accounting Settings</Link>.</Notice>}
              <Panel title="By tax code" description="Invoices, credit notes and expenses posted with a tax code in the period. Tax on fuel sales from station reports is not split by code.">
                <DataTable rows={d.by_code} rowKey={(r) => `${r.code}-${r.side}`} empty="No document with a tax code in this period." minWidth={620}
                  columns={[{ header: "Code", cell: (r) => <><span className="font-medium">{r.code}</span> <span className="text-muted-foreground">{r.name}</span></> }, { header: "Rate", align: "right", cell: (r) => `${r.rate_pct}%` },
                    { header: "For", cell: (r) => APPLIES[r.side] ?? r.side }, { header: "Amount before tax", align: "right", cell: (r) => <Amount value={r.base} /> }, { header: "Tax", align: "right", cell: (r) => <Amount value={r.tax} /> }]} />
              </Panel>
            </>
          )}
        </Loadable>
        <Panel title="Tax codes" description="Rates are entered by the business with its accountant. GoFuel supplies none."
          action={canConfigure ? <Button size="sm" onClick={() => setEditing("new")}><Plus /> Add tax code</Button> : undefined}>
          <Loadable query={setup}>
            {(s) => (
              <DataTable rows={s.tax_codes} rowKey={(r) => r.id} empty="No tax code yet." minWidth={560}
                columns={[{ header: "Code", cell: (r) => <span className="font-medium">{r.code}</span> }, { header: "Name", cell: (r) => r.name }, { header: "Rate", align: "right", cell: (r) => `${r.rate_pct}%` },
                  { header: "For", cell: (r) => APPLIES[r.applies_to] ?? r.applies_to }, { header: "Status", cell: (r) => <StatusPill tone={r.is_active ? "success" : "neutral"}>{r.is_active ? "In use" : "Switched off"}</StatusPill> },
                  { header: "", align: "right", cell: (r) => (canConfigure ? <Button size="sm" variant="ghost" onClick={() => setEditing(r)}>Edit</Button> : null) }]} />
            )}
          </Loadable>
        </Panel>
        <Notice>Not built: withholding tax, fuel levies as separate taxes, tax returns and any connection to the revenue authority. No statutory compliance is claimed.</Notice>
      </div>
      <FormDialog open={editing !== null} onOpenChange={(o) => !o && setEditing(null)} pending={save.isPending} title={t ? "Edit tax code" : "Add tax code"}
        description="The rate is taken as included in the amounts entered. A code that has been used keeps its rate: add a new code for a new rate."
        initial={t ? { code: t.code, name: t.name, rate: t.rate_pct, applies: t.applies_to, active: t.is_active ? "yes" : "no" } : { applies: "both", active: "yes" }}
        fields={[{ name: "code", label: "Code", required: true, placeholder: "VAT" }, { name: "name", label: "Name", required: true }, { name: "rate", label: "Rate", type: "decimal", required: true, unit: "%" },
          { name: "applies", label: "For", type: "select", required: true, options: Object.entries(APPLIES).map(([k, v]) => ({ value: k, label: v })) },
          { name: "active", label: "Status", type: "select", required: true, options: [{ value: "yes", label: "In use" }, { value: "no", label: "Switched off" }] }]}
        onSubmit={(v) => save.mutate(v)} />
    </div>
  );
}
