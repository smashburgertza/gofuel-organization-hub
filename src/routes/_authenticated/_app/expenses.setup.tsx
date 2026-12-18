import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { type ExpenseSetup } from "@/lib/money";
import { rpc } from "@/lib/ops";
import { formatCount, formatDate } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, Notice, useAct } from "@/components/app/ops";
import { Amount, EntityChooser, NotAllowed, useEntity } from "@/components/app/finance";
import { noneOption, pick } from "@/components/app/money";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/expenses/setup")({
  head: () => pageHead("Expense Categories", "Expense categories with their ledger accounts, and expenses that repeat every month."),
  component: ExpenseSetupPage,
});

type Category = ExpenseSetup["categories"][number];
type Template = ExpenseSetup["templates"][number];
const yesNo = [{ value: "yes", label: "In use" }, { value: "no", label: "Switched off" }];

function ExpenseSetupPage() {
  const ws = useWorkspace();
  const entity = useEntity();
  const allowed = ws.canAnywhere("expenses.view");
  const [cat, setCat] = useState<Category | "new" | null>(null);
  const [tpl, setTpl] = useState<Template | "new" | null>(null);
  const setup = useQuery({ queryKey: ["ops", "money", "expense-setup", ws.org.id, entity?.id], enabled: allowed && !!entity, queryFn: () => rpc<ExpenseSetup>("expense_setup", { _org: ws.org.id, _entity: entity?.id }) });
  const saveCat = useAct((v: Record<string, string>) => rpc("save_expense_category", { _entity: entity?.id, _id: cat !== "new" && cat ? cat.id : null, _name: v["name"], _account: v["account"], _active: v["active"] === "yes" }), "Category saved", () => setCat(null));
  const saveTpl = useAct((v: Record<string, string>) => rpc("save_expense_template", { _entity: entity?.id, _id: tpl !== "new" && tpl ? tpl.id : null, _name: v["name"], _category: v["category"], _station: pick(v["station"]),
    _payee: v["payee"], _amount: v["amount"], _day: Number(v["day"]), _active: v["active"] === "yes" }), "Recurring expense saved", () => setTpl(null));
  const record = useAct((id: string) => rpc("expense_from_template", { _template: id, _month: setup.data?.today }), "Draft created under Expense Requests");
  const header = <PageHeader section="Expenses" title="Expense Categories" description="Each category posts to one expense account. Recurring expenses create a draft each month when someone asks for it." />;
  if (!allowed) return <div>{header}<NotAllowed what="Expenses" /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  const c = cat && cat !== "new" ? cat : null;
  const t = tpl && tpl !== "new" ? tpl : null;
  return (
    <div>
      {header}
      <Loadable query={setup} height="h-96">
        {(d) => (
          <div className="space-y-4">
            <Panel title="Categories" action={d.can_configure ? <Button size="sm" onClick={() => setCat("new")}><Plus /> Add category</Button> : undefined}>
              <DataTable rows={d.categories} rowKey={(r) => r.id} empty="No category yet." minWidth={620}
                columns={[
                  { header: "Category", cell: (r) => <span className="font-medium">{r.name}</span> },
                  { header: "Expense account", cell: (r) => <><span className="mr-1.5 text-xs tabular-nums text-muted-foreground">{r.account_code}</span>{r.account_name}</> },
                  { header: "Expenses", align: "right", cell: (r) => formatCount(r.used) },
                  { header: "Status", cell: (r) => <StatusPill tone={r.is_active ? "success" : "neutral"}>{r.is_active ? "In use" : "Switched off"}</StatusPill> },
                  { header: "", align: "right", cell: (r) => (d.can_configure ? <Button size="sm" variant="ghost" onClick={() => setCat(r)}>Edit</Button> : null) },
                ]} />
            </Panel>
            <Panel title="Recurring expenses" description="Rent, security and similar expenses. Nothing is recorded automatically: a person creates the month's draft, which then follows the normal approval."
              action={d.can_configure ? <Button size="sm" onClick={() => setTpl("new")}><Plus /> Add recurring expense</Button> : undefined}>
              <DataTable rows={d.templates} rowKey={(r) => r.id} empty="No recurring expense yet." minWidth={860}
                columns={[
                  { header: "Name", cell: (r) => <><div className="font-medium">{r.name}</div><div className="text-xs text-muted-foreground">{r.payee}</div></> },
                  { header: "Category", cell: (r) => <><div>{r.category_name}</div><div className="text-xs text-muted-foreground">{r.station_name ?? "Head office"}</div></> },
                  { header: "Amount", align: "right", cell: (r) => <Amount value={r.amount} /> },
                  { header: "Day of month", align: "right", cell: (r) => r.day_of_month },
                  { header: "Last recorded for", cell: (r) => (r.last_month ? formatDate(r.last_month) : "Never") },
                  { header: "", align: "right", cell: (r) => <div className="flex justify-end gap-1.5">
                    {r.is_active && !r.recorded_this_month && <Button size="sm" variant="outline" disabled={record.isPending} onClick={() => record.mutate(r.id)}>Create this month's draft</Button>}
                    {r.recorded_this_month && <StatusPill tone="success">Recorded this month</StatusPill>}
                    {d.can_configure && <Button size="sm" variant="ghost" onClick={() => setTpl(r)}>Edit</Button>}</div> },
                ]} />
            </Panel>
            <Notice>There is no scheduler behind recurring expenses yet, so no reminder is sent when a month has not been recorded.</Notice>
          </div>
        )}
      </Loadable>
      <FormDialog open={cat !== null} onOpenChange={(o) => !o && setCat(null)} pending={saveCat.isPending} title={c ? "Edit category" : "Add category"} description="Expenses of this category are posted to the chosen expense account."
        initial={c ? { name: c.name, account: c.account_id, active: c.is_active ? "yes" : "no" } : { active: "yes" }}
        fields={[{ name: "name", label: "Name", required: true },
          { name: "account", label: "Expense account", type: "select", required: true, options: (setup.data?.expense_accounts ?? []).map((a) => ({ value: a.id, label: `${a.code} ${a.name}` })) },
          { name: "active", label: "Status", type: "select", required: true, options: yesNo }]}
        onSubmit={(v) => saveCat.mutate(v)} />
      <FormDialog open={tpl !== null} onOpenChange={(o) => !o && setTpl(null)} pending={saveTpl.isPending} wide title={t ? "Edit recurring expense" : "Add recurring expense"} description="Used to create one draft expense per month."
        initial={t ? { name: t.name, category: t.category_id, station: t.station_id ?? "none", payee: t.payee, amount: t.amount, day: String(t.day_of_month), active: t.is_active ? "yes" : "no" } : { station: "none", day: "1", active: "yes" }}
        fields={[{ name: "name", label: "Name", required: true, placeholder: "Office rent" },
          { name: "category", label: "Category", type: "select", required: true, options: (setup.data?.categories ?? []).filter((x) => x.is_active).map((x) => ({ value: x.id, label: x.name })) },
          { name: "station", label: "For", type: "select", required: true, options: [{ ...noneOption, label: "Head office" }, ...(setup.data?.stations ?? []).map((x) => ({ value: x.id, label: x.name }))] },
          { name: "payee", label: "Paid to", required: true },
          { name: "amount", label: "Amount each month", type: "decimal", required: true, unit: setup.data?.currency ?? "" },
          { name: "day", label: "Day of the month (1 to 28)", type: "integer", required: true },
          { name: "active", label: "Status", type: "select", required: true, options: yesNo }]}
        onSubmit={(v) => saveTpl.mutate(v)} />
    </div>
  );
}
