import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { APPROVAL_SUBJECT, type Pending, type PendingItem } from "@/lib/money";
import { rpc } from "@/lib/ops";
import { formatCount, formatMoney } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, Notice, useAct } from "@/components/app/ops";
import { EntityChooser, useEntity } from "@/components/app/finance";
import { useFinSetup } from "@/components/app/money";
import { Button } from "@/components/ui/button";
import { ApprovalQueue } from "@/components/app/approval-queue";
import {
  canDecideItem,
  canPostItem,
  parseApprovalFilter,
  type ApprovalFilter,
} from "@/lib/approval-queue";

export const Route = createFileRoute("/_authenticated/_app/finance/approvals")({
  validateSearch: (s: Record<string, unknown>): { queue?: ApprovalFilter } => {
    const queue = parseApprovalFilter(s["queue"]);
    return queue === "all" ? {} : { queue };
  },
  head: () =>
    pageHead(
      "Pending Approvals",
      "Expenses, movements of money, supplier payments and write-offs waiting for a decision, and the approval rules.",
    ),
  component: Approvals,
});

const DECIDE: Record<string, { fn: string; id: string }> = {
  expense: { fn: "decide_expense", id: "_id" },
  cash_transfer: { fn: "decide_cash_transfer", id: "_id" },
  supplier_payment: { fn: "decide_supplier_payment", id: "_doc" },
  difference_writeoff: { fn: "decide_difference_writeoff", id: "_id" },
};

function Approvals() {
  const ws = useWorkspace();
  const entity = useEntity();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const setup = useFinSetup();
  const [rule, setRule] = useState<string | null>(null);
  const query = useQuery({
    queryKey: ["ops", "money", "pending", ws.org.id, entity?.id],
    enabled: !!entity,
    queryFn: () => rpc<Pending>("pending_approvals", { _org: ws.org.id, _entity: entity?.id }),
  });
  const decide = useAct((a: { item: PendingItem; approve: boolean; reason: string }) => {
    const d = DECIDE[a.item.subject];
    if (!d || !canDecideItem(a.item))
      return Promise.reject(new Error("This decision is not available to you"));
    return rpc(d.fn, { [d.id]: a.item.id, _approve: a.approve, _reason: a.reason });
  }, "Decision recorded");
  const post = useAct(
    (i: PendingItem) =>
      canPostItem(i)
        ? rpc(i.subject === "expense" ? "post_expense" : "post_cash_transfer", { _id: i.id })
        : Promise.reject(new Error("This posting is not available to you")),
    "Posted to the ledger",
  );
  const saveRule = useAct(
    (v: Record<string, string>) =>
      rpc("save_approval_rule", {
        _entity: entity?.id,
        _subject: rule,
        _second_from: v["amount"] ? v["amount"] : null,
      }),
    "Approval rule saved",
    () => setRule(null),
  );
  const header = (
    <PageHeader
      section="Overview"
      title="Pending Approvals"
      description="The approval queue covers the registered company, not just the selected station. The person who recorded an item can never approve it."
    />
  );
  if (!entity)
    return (
      <div>
        {header}
        <EntityChooser />
      </div>
    );
  const canConfigure = setup.data?.can["finance.configure"] ?? false;
  const current = setup.data?.approval_rules.find((r) => r.subject === rule);
  return (
    <div>
      {header}
      <div className="space-y-4">
        <Loadable query={query}>
          {(d) => (
            <>
              {d.operations_waiting > 0 && (
                <Notice>
                  {formatCount(d.operations_waiting)} approved operational records wait to be posted
                  to the ledger.{" "}
                  <Link to="/finance/postings" className="font-medium underline">
                    Open Operational Postings
                  </Link>
                  . Approvals of shifts, deliveries and stock adjustments are on their own
                  operations screens.
                </Notice>
              )}
              <Panel title={`Approval queue · ${entity.name}`}>
                <ApprovalQueue
                  key={`${ws.org.id}:${entity.id}`}
                  rows={d.rows}
                  currency={d.currency}
                  pending={decide.isPending || post.isPending}
                  filter={search.queue ?? "all"}
                  onFilterChange={(queue) =>
                    void navigate({ search: queue === "all" ? {} : { queue }, replace: true })
                  }
                  onDecide={(item, approve, reason) => decide.mutate({ item, approve, reason })}
                  onPost={(item) => post.mutate(item)}
                />
              </Panel>
            </>
          )}
        </Loadable>
        <Panel
          title="Approval rules"
          description="One approval by another person is always required. From the amount set here, a second, different person must approve as well."
        >
          <Loadable query={setup}>
            {(s) => (
              <DataTable
                rows={s.approval_rules}
                rowKey={(r) => r.subject}
                empty="No rule."
                minWidth={520}
                columns={[
                  {
                    header: "Applies to",
                    cell: (r) => (
                      <span className="font-medium">
                        {APPROVAL_SUBJECT[r.subject] ?? r.subject}
                      </span>
                    ),
                  },
                  {
                    header: "Approvals needed",
                    cell: (r) =>
                      r.second_approval_from === null
                        ? "One, for every amount"
                        : `One below ${formatMoney(r.second_approval_from, s.currency)}, two from that amount`,
                  },
                  {
                    header: "",
                    align: "right",
                    cell: (r) =>
                      canConfigure ? (
                        <Button size="sm" variant="ghost" onClick={() => setRule(r.subject)}>
                          Change
                        </Button>
                      ) : null,
                  },
                ]}
              />
            )}
          </Loadable>
        </Panel>
        <Notice>
          Not built: approval chains by role or by station, delegation while someone is away, and
          reminders. Who may approve is set by each person's role under Roles and Permissions.
        </Notice>
      </div>
      <FormDialog
        open={rule !== null}
        onOpenChange={(o) => !o && setRule(null)}
        pending={saveRule.isPending}
        title={`Approval rule: ${APPROVAL_SUBJECT[rule ?? ""] ?? ""}`}
        description="Leave the amount empty to require one approval for every amount."
        initial={{ amount: current?.second_approval_from ?? "" }}
        fields={[
          {
            name: "amount",
            label: "Second approval from this amount",
            type: "decimal",
            unit: setup.data?.currency ?? "",
          },
        ]}
        onSubmit={(v) => saveRule.mutate(v)}
      />
    </div>
  );
}
