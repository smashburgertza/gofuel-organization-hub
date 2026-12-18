import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { APPROVAL_SUBJECT, type Pending, type PendingItem } from "@/lib/money";
import { rpc } from "@/lib/ops";
import { formatCount, formatDate, formatMoney } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, DecideButtons, FormDialog, Loadable, Notice, useAct } from "@/components/app/ops";
import { Amount, EntityChooser, useEntity } from "@/components/app/finance";
import { ApprovalNote, useFinSetup } from "@/components/app/money";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/finance/approvals")({
  head: () => pageHead("Pending Approvals", "Expenses, movements of money, supplier payments and write-offs waiting for a decision, and the approval rules."),
  component: Approvals,
});

const DECIDE: Record<string, { fn: string; id: string }> = {
  expense: { fn: "decide_expense", id: "_id" }, cash_transfer: { fn: "decide_cash_transfer", id: "_id" },
  supplier_payment: { fn: "decide_supplier_payment", id: "_doc" }, difference_writeoff: { fn: "decide_difference_writeoff", id: "_id" },
};

function Approvals() {
  const ws = useWorkspace();
  const entity = useEntity();
  const setup = useFinSetup();
  const [rule, setRule] = useState<string | null>(null);
  const query = useQuery({ queryKey: ["ops", "money", "pending", ws.org.id, entity?.id], enabled: !!entity, queryFn: () => rpc<Pending>("pending_approvals", { _org: ws.org.id, _entity: entity?.id }) });
  const decide = useAct((a: { item: PendingItem; approve: boolean; reason: string }) => {
    const d = DECIDE[a.item.subject];
    if (!d) return Promise.reject(new Error("Unknown kind of approval"));
    return rpc(d.fn, { [d.id]: a.item.id, _approve: a.approve, _reason: a.reason });
  }, "Decision recorded");
  const post = useAct((i: PendingItem) => rpc(i.subject === "expense" ? "post_expense" : "post_cash_transfer", { _id: i.id }), "Posted to the ledger");
  const saveRule = useAct((v: Record<string, string>) => rpc("save_approval_rule", { _entity: entity?.id, _subject: rule, _second_from: v["amount"] ? v["amount"] : null }), "Approval rule saved", () => setRule(null));
  const header = <PageHeader section="Overview" title="Pending Approvals" description="Everything in accounting that waits for a decision in this legal entity. The person who recorded an item can never approve it." />;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  const canConfigure = setup.data?.can["finance.configure"] ?? false;
  const current = setup.data?.approval_rules.find((r) => r.subject === rule);
  return (
    <div>
      {header}
      <div className="space-y-4">
        <Loadable query={query}>
          {(d) => (
            <>
              {d.operations_waiting > 0 && <Notice>{formatCount(d.operations_waiting)} approved operational records wait to be posted to the ledger. <Link to="/finance/postings" className="font-medium underline">Open Operational Postings</Link>. Approvals of shifts, deliveries and stock adjustments are on their own operations screens.</Notice>}
              <Panel title={`${formatCount(d.rows.length)} waiting`}>
                <DataTable rows={d.rows} rowKey={(r) => r.id} empty="Nothing is waiting for a decision." minWidth={940}
                  columns={[
                    { header: "Kind", cell: (r) => APPROVAL_SUBJECT[r.subject] ?? r.subject },
                    { header: "Date", cell: (r) => formatDate(r.date) },
                    { header: "What", cell: (r) => <><div className="font-medium">{r.title}</div><div className="text-xs text-muted-foreground">{[r.detail, r.station_name].filter(Boolean).join(" · ")}</div></> },
                    { header: "Amount", align: "right", cell: (r) => <Amount value={r.amount} /> },
                    { header: "Status", cell: (r) => <><StatusPill tone={r.state === "approved" ? "gold" : "warning"}>{r.state === "approved" ? "Approved, not posted" : "Waiting for approval"}</StatusPill><ApprovalNote item={r} waiting={r.state !== "approved"} /></> },
                    { header: "Recorded by", cell: (r) => r.created_by || "—" },
                    { header: "", align: "right", cell: (r) => (r.can_decide ? <DecideButtons pending={decide.isPending} onDecide={(approve, reason) => decide.mutate({ item: r, approve, reason })} />
                      : r.can_post ? <Button size="sm" disabled={post.isPending} onClick={() => post.mutate(r)}>Post</Button> : null) },
                  ]} />
              </Panel>
            </>
          )}
        </Loadable>
        <Panel title="Approval rules" description="One approval by another person is always required. From the amount set here, a second, different person must approve as well.">
          <Loadable query={setup}>
            {(s) => (
              <DataTable rows={s.approval_rules} rowKey={(r) => r.subject} empty="No rule." minWidth={520}
                columns={[
                  { header: "Applies to", cell: (r) => <span className="font-medium">{APPROVAL_SUBJECT[r.subject] ?? r.subject}</span> },
                  { header: "Approvals needed", cell: (r) => (r.second_approval_from === null ? "One, for every amount" : `One below ${formatMoney(r.second_approval_from, s.currency)}, two from that amount`) },
                  { header: "", align: "right", cell: (r) => (canConfigure ? <Button size="sm" variant="ghost" onClick={() => setRule(r.subject)}>Change</Button> : null) },
                ]} />
            )}
          </Loadable>
        </Panel>
        <Notice>Not built: approval chains by role or by station, delegation while someone is away, and reminders. Who may approve is set by each person's role under Roles and Permissions.</Notice>
      </div>
      <FormDialog open={rule !== null} onOpenChange={(o) => !o && setRule(null)} pending={saveRule.isPending} title={`Approval rule: ${APPROVAL_SUBJECT[rule ?? ""] ?? ""}`}
        description="Leave the amount empty to require one approval for every amount."
        initial={{ amount: current?.second_approval_from ?? "" }}
        fields={[{ name: "amount", label: "Second approval from this amount", type: "decimal", unit: setup.data?.currency ?? "" }]}
        onSubmit={(v) => saveRule.mutate(v)} />
    </div>
  );
}
