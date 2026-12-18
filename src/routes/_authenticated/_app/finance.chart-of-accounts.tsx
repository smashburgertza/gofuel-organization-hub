import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { ACCOUNT_TYPE, PL_SECTION, type ChartRow } from "@/lib/finance";
import { rpc } from "@/lib/ops";
import { formatCount } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, useAct } from "@/components/app/ops";
import { Amount, EntityChooser, NotAllowed, useEntity } from "@/components/app/finance";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/finance/chart-of-accounts")({
  head: () => pageHead("Chart of Accounts", "The accounts of a legal entity, their type, profit and loss section and balance."),
  component: Chart,
});

function Chart() {
  const ws = useWorkspace();
  const entity = useEntity();
  const allowed = ws.canAnywhere("ledger.view");
  const [edit, setEdit] = useState<ChartRow | "new" | null>(null);
  const query = useQuery({
    queryKey: ["ops", "fin", "chart", ws.org.id, entity?.id], enabled: allowed && !!entity,
    queryFn: () => rpc<{ can_configure: boolean; currency: string; rows: ChartRow[] }>("chart_list", { _org: ws.org.id, _entity: entity?.id }),
  });
  const save = useAct((v: Record<string, string>) => rpc("save_account", {
    _entity: entity?.id, _id: edit && edit !== "new" ? edit.id : null, _code: v["code"], _name: v["name"], _type: v["type"], _subtype: v["subtype"] || null,
    _pl_section: ["revenue", "cost_of_sales", "expense"].includes(v["type"] ?? "") ? v["section"] || null : null, _active: v["active"] !== "no",
  }), "Account saved", () => setEdit(null));
  const header = <PageHeader section="Finance and Accounting" title="Chart of Accounts" description={entity ? `Accounts of ${entity.name}. Balances are debit minus credit of all posted journals.` : "Accounts of a legal entity."}
    actions={query.data?.can_configure ? <Button onClick={() => setEdit("new")}><Plus /> Add account</Button> : undefined} />;
  if (!allowed) return <div>{header}<NotAllowed what="The ledger" /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  const row = edit && edit !== "new" ? edit : null;
  return (
    <div>
      {header}
      <Panel>
        <Loadable query={query}>
          {(d) => (
            <DataTable rows={d.rows} rowKey={(r) => r.id} empty="No accounts." minWidth={900}
              columns={[
                { header: "Code", cell: (r) => <span className="tabular-nums">{r.code}</span> },
                { header: "Account", cell: (r) => <><div className="font-medium">{r.name}</div>{r.used_for && <div className="text-xs text-muted-foreground">Posting rules: {r.used_for}</div>}</> },
                { header: "Type", cell: (r) => <>{ACCOUNT_TYPE[r.account_type] ?? r.account_type}{r.pl_section && <div className="text-xs text-muted-foreground">{PL_SECTION[r.pl_section] ?? r.pl_section}</div>}</> },
                { header: "Lines", align: "right", cell: (r) => formatCount(r.line_count) },
                { header: `Balance (${d.currency})`, align: "right", cell: (r) => <Amount value={r.balance} blankZero /> },
                { header: "Status", cell: (r) => <StatusPill tone={r.is_active ? "success" : "neutral"}>{r.is_active ? "Active" : "Inactive"}</StatusPill> },
                { header: "", align: "right", cell: (r) => (d.can_configure ? <Button size="sm" variant="ghost" onClick={() => setEdit(r)}>Edit</Button> : null) },
              ]} />
          )}
        </Loadable>
      </Panel>
      <FormDialog open={!!edit} onOpenChange={(o) => { if (!o) setEdit(null); }} wide pending={save.isPending} title={row ? `Account ${row.code}` : "Add an account"}
        description="An account with postings keeps its code and type. An account used by the posting rules cannot be made inactive."
        initial={row ? { code: row.code, name: row.name, type: row.account_type, section: row.pl_section ?? "", subtype: row.subtype, active: row.is_active ? "yes" : "no" } : { type: "expense", section: "operating_expense", subtype: "operating", active: "yes" }}
        onSubmit={(v) => save.mutate(v)}
        fields={[
          { name: "code", label: "Code", required: true, placeholder: "6200" },
          { name: "name", label: "Name", required: true },
          { name: "type", label: "Type", type: "select", required: true, options: Object.entries(ACCOUNT_TYPE).map(([value, label]) => ({ value, label })) },
          { name: "section", label: "Profit and loss section", type: "select", required: true, show: (v) => ["revenue", "cost_of_sales", "expense"].includes(v["type"] ?? ""),
            options: Object.entries(PL_SECTION).map(([value, label]) => ({ value, label })), hint: "Must fit the type: revenue or other income for revenue; an expense section for expenses." },
          { name: "subtype", label: "Group", placeholder: "operating", hint: "Lower-case letters, for example cash, bank, inventory, operating." },
          { name: "active", label: "Status", type: "select", required: true, options: [{ value: "yes", label: "Active" }, { value: "no", label: "Inactive" }] },
        ]} />
    </div>
  );
}
