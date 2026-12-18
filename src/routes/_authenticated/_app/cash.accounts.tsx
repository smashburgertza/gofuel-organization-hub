import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { type FinAccount } from "@/lib/money";
import { rpc } from "@/lib/ops";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, Notice, useAct } from "@/components/app/ops";
import { Amount, EntityChooser, NotAllowed, useEntity } from "@/components/app/finance";
import { noneOption, pick, useFinSetup } from "@/components/app/money";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/cash/accounts")({
  head: () => pageHead("Bank Accounts", "Bank accounts and petty cash boxes of a legal entity, each with its own ledger account."),
  component: BankAccounts,
});

function BankAccounts() {
  const ws = useWorkspace();
  const entity = useEntity();
  const allowed = ws.canAnywhere("cash.view");
  const setup = useFinSetup();
  const [editing, setEditing] = useState<FinAccount | "new" | null>(null);
  const save = useAct((v: Record<string, string>) => rpc("save_financial_account", {
    _entity: entity?.id, _id: editing !== "new" && editing ? editing.id : null, _kind: v["kind"] ?? (editing !== "new" && editing ? editing.kind : "bank"), _name: v["name"],
    _bank_name: v["bank_name"] ?? "", _account_number: v["account_number"] ?? "", _station: pick(v["station"]), _active: (v["active"] ?? "yes") === "yes",
  }), "Account saved", () => setEditing(null));
  const canConfigure = setup.data?.can["cash.configure"] ?? false;
  const header = <PageHeader section="Cash and Bank" title="Bank Accounts" description="Bank accounts and petty cash boxes. Each one gets its own ledger account so that it can be reconciled on its own."
    actions={canConfigure ? <Button onClick={() => setEditing("new")}><Plus /> Add account</Button> : undefined} />;
  if (!allowed) return <div>{header}<NotAllowed what="Cash and bank" /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  const isNew = editing === "new";
  const current = editing && editing !== "new" ? editing : null;
  return (
    <div>
      {header}
      <div className="space-y-3">
        <Notice>Adding an account here does not connect to the bank. Money enters an account through a recorded movement, a customer payment or a manual journal.</Notice>
        <Panel>
          <Loadable query={setup}>
            {(d) => (
              <DataTable rows={d.financial_accounts} rowKey={(r) => r.id} empty="No bank account or petty cash box yet." minWidth={760}
                columns={[
                  { header: "Account", cell: (r) => <><div className="font-medium">{r.name}</div><div className="text-xs text-muted-foreground">Ledger account {r.account_code}</div></> },
                  { header: "Kind", cell: (r) => (r.kind === "bank" ? "Bank account" : "Petty cash box") },
                  { header: "Bank and number", cell: (r) => [r.bank_name, r.account_number].filter(Boolean).join(" · ") || "—" },
                  { header: "Station", cell: (r) => r.station_name ?? "Head office" },
                  { header: "Status", cell: (r) => <StatusPill tone={r.is_active ? "success" : "neutral"}>{r.is_active ? "In use" : "Switched off"}</StatusPill> },
                  { header: "Balance", align: "right", cell: (r) => <Amount value={r.balance} /> },
                  { header: "", align: "right", cell: (r) => (canConfigure ? <Button size="sm" variant="ghost" onClick={() => setEditing(r)}>Edit</Button> : null) },
                ]} />
            )}
          </Loadable>
        </Panel>
      </div>
      <FormDialog open={editing !== null} onOpenChange={(o) => !o && setEditing(null)} pending={save.isPending} wide
        title={isNew ? "Add account" : "Edit account"} description="The account's ledger account is created for you and keeps the same name."
        initial={current ? { name: current.name, bank_name: current.bank_name ?? "", account_number: current.account_number ?? "", station: current.station_id ?? "none", active: current.is_active ? "yes" : "no" } : { kind: "bank", station: "none", active: "yes" }}
        fields={[
          ...(isNew ? [{ name: "kind", label: "Kind", type: "select" as const, required: true, options: [{ value: "bank", label: "Bank account" }, { value: "petty_cash", label: "Petty cash box" }] }] : []),
          { name: "name", label: "Name", required: true, placeholder: "CRDB main account" },
          { name: "bank_name", label: "Bank", show: (v) => (isNew ? v["kind"] === "bank" : current?.kind === "bank"), hint: "Required for a bank account" },
          { name: "account_number", label: "Account number", show: (v) => (isNew ? v["kind"] === "bank" : current?.kind === "bank") },
          { name: "station", label: "Station", type: "select", required: true, options: [{ ...noneOption, label: "Head office" }, ...(setup.data?.stations ?? []).map((s) => ({ value: s.id, label: s.name }))] },
          { name: "active", label: "Status", type: "select", required: true, options: [{ value: "yes", label: "In use" }, { value: "no", label: "Switched off" }] },
        ]}
        onSubmit={(v) => save.mutate(v)} />
    </div>
  );
}
