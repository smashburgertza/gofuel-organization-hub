import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { CheckCircle2 } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { type Setup } from "@/lib/finance";
import { rpc } from "@/lib/ops";
import { formatDate, formatDateTime } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { FormDialog, Loadable, Notice, useAct } from "@/components/app/ops";
import { EntityChooser, NotAllowed, useEntity } from "@/components/app/finance";
import { Button } from "@/components/ui/button";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

export const Route = createFileRoute("/_authenticated/_app/finance/settings")({
  head: () => pageHead("Accounting Settings", "Tax treatment of sales, posting start date and the accounts used when operational records are posted."),
  component: AccountingSettings,
});

const TAX: Record<string, string> = { not_set: "Not chosen yet", none: "No tax separated from sales", inclusive: "Tax is included in pump prices" };

function AccountingSettings() {
  const ws = useWorkspace();
  const entity = useEntity();
  const allowed = ws.canAnywhere("ledger.view");
  const [edit, setEdit] = useState(false);
  const query = useQuery({
    queryKey: ["ops", "fin", "setup", ws.org.id, entity?.id], enabled: allowed && !!entity,
    queryFn: () => rpc<Setup>("accounting_setup", { _org: ws.org.id, _entity: entity?.id }),
  });
  const save = useAct((v: Record<string, string>) => rpc("save_accounting_settings", {
    _entity: entity?.id, _tax_policy: v["policy"], _tax_rate: v["policy"] === "inclusive" ? v["rate"] : null, _posting_from: v["from"] || null,
  }), "Settings saved", () => setEdit(false));
  const map = useAct((a: { role: string; product: string | null; account: string }) => rpc("set_account_mapping", { _entity: entity?.id, _role: a.role, _product: a.product, _account: a.account }), "Account mapped. Confirm the mapping again before posting");
  const confirm = useAct(() => rpc("confirm_account_mappings", { _entity: entity?.id }), "Account mapping confirmed");

  const header = <PageHeader section="Finance and Accounting" title="Accounting Settings" description={entity ? `How operational records of ${entity.name} are posted to its ledger.` : "How operational records are posted to the ledger."} />;
  if (!allowed) return <div>{header}<NotAllowed what="The ledger" /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;

  return (
    <div>
      {header}
      <Loadable query={query}>
        {(s) => {
          const st = s.settings;
          const missing = s.mappings.filter((m) => !m.usable).length;
          return (
            <div className="space-y-4">
              <Notice tone="warning">These settings decide how sales, stock and cash reach the financial statements. Have them reviewed by a qualified accountant. GoFuel AI does not claim tax or statutory compliance and assumes no tax rate.</Notice>
              <Panel title="Posting rules" description="Stock is valued at a moving weighted average by station and product."
                action={s.can_configure ? <Button variant="outline" size="sm" onClick={() => setEdit(true)}>Change</Button> : undefined}>
                <dl className="grid gap-4 text-sm sm:grid-cols-3">
                  <div><dt className="text-xs text-muted-foreground">Tax on sales</dt><dd className="font-medium">{TAX[st.sales_tax_policy] ?? st.sales_tax_policy}{st.sales_tax_rate_pct ? ` at ${st.sales_tax_rate_pct.replace(/\.?0+$/, "")}%` : ""}</dd></div>
                  <div><dt className="text-xs text-muted-foreground">Operational records are posted from</dt><dd className="font-medium">{st.operational_posting_from ? formatDate(st.operational_posting_from) : "Not set yet"}</dd></div>
                  <div><dt className="text-xs text-muted-foreground">Records posted so far</dt><dd className="font-medium tabular-nums">{st.posted_count}</dd></div>
                </dl>
                {st.posted_count > 0 && <p className="mt-3 text-xs text-muted-foreground">The start date can no longer be changed because records have been posted.</p>}
              </Panel>
              <Panel title="Account mapping" description="The account each posting uses. Changing one withdraws the confirmation until it is confirmed again."
                action={st.mappings_confirmed_at
                  ? <StatusPill tone="success"><CheckCircle2 className="mr-1 size-3.5" />Confirmed by {st.mappings_confirmed_by ?? "—"}, {formatDateTime(st.mappings_confirmed_at, ws.org.timezone)}</StatusPill>
                  : s.can_configure ? <Button size="sm" disabled={confirm.isPending || missing > 0} onClick={() => confirm.mutate(undefined)}>Confirm mapping</Button> : <StatusPill tone="warning">Not confirmed</StatusPill>}>
                {missing > 0 && <div className="mb-3"><Notice tone="warning">{missing} posting {missing === 1 ? "account is" : "accounts are"} not mapped. Records that need them cannot be posted.</Notice></div>}
                <div className="-m-4 overflow-x-auto">
                  <table className="w-full min-w-[560px] text-sm">
                    <thead><tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground"><th scope="col" className="px-4 py-2">Used for</th><th scope="col" className="px-4 py-2">Account</th></tr></thead>
                    <tbody>
                      {s.mappings.map((m) => {
                        const label = `${m.label}${m.product_name ? ` — ${m.product_name}` : ""}`;
                        return (
                          <tr key={`${m.role}:${m.product_id ?? ""}`} className="border-b last:border-0">
                            <td className="px-4 py-2">{label}</td>
                            <td className="px-4 py-2">
                              {s.can_configure ? (
                                <Select value={m.account_id ?? ""} onValueChange={(v) => map.mutate({ role: m.role, product: m.product_id, account: v })}>
                                  <SelectTrigger className="h-9 w-full max-w-sm" aria-label={`Account for ${label}`}><SelectValue placeholder="Choose an account…" /></SelectTrigger>
                                  <SelectContent>{s.accounts.map((a) => <SelectItem key={a.id} value={a.id}>{a.code} {a.name}</SelectItem>)}</SelectContent>
                                </Select>
                              ) : m.account_code ? <><span className="mr-1.5 text-xs tabular-nums text-muted-foreground">{m.account_code}</span>{m.account_name}</> : <span className="text-warning">Not mapped</span>}
                            </td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              </Panel>
              <FormDialog open={edit} onOpenChange={setEdit} title="Posting rules" description="Choose how tax on sales is treated and from which date operational records are posted. Records dated earlier stay out of this ledger."
                pending={save.isPending} initial={{ policy: st.sales_tax_policy, rate: st.sales_tax_rate_pct?.replace(/\.?0+$/, "") ?? "", from: st.operational_posting_from ?? "" }} onSubmit={(v) => save.mutate(v)}
                fields={[
                  { name: "policy", label: "Tax on sales", type: "select", required: true, options: Object.entries(TAX).map(([value, label]) => ({ value, label })), hint: "Ask your accountant which applies to your products." },
                  { name: "rate", label: "Tax rate included in prices", unit: "%", type: "decimal", required: true, show: (v) => v["policy"] === "inclusive" },
                  { name: "from", label: "Post operational records from", type: "date", required: true, hint: "Usually the first day GoFuel operations data is complete." },
                ]} />
            </div>
          );
        }}
      </Loadable>
    </div>
  );
}
