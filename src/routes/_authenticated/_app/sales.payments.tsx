import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { MONEY_CATEGORY, opsDashboardQuery, resolveRange, validateRange } from "@/lib/ops";
import { formatMoney, isNegative } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { EmptyState, PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, Loadable, Notice, RangeInputs, Stat } from "@/components/app/ops";

export const Route = createFileRoute("/_authenticated/_app/sales/payments")({
  validateSearch: validateRange,
  head: () => pageHead("Payment Breakdown", "Sales declared by payment type, cash movements that are not sales, and the fiscal comparison."),
  component: Payments,
});

const SALES = ["sale_cash", "sale_mobile_money", "sale_card", "sale_bank_transfer", "sale_credit", "sale_other"];
const NOT_SALES = ["debtor_collection_cash", "debtor_collection_electronic", "prepayment_cash", "prepayment_electronic", "cash_transfer_in", "cash_expense", "cash_deposit", "cash_transfer_out", "cash_refund"];
const AWAITING = ["sale_mobile_money", "sale_card", "sale_bank_transfer", "cash_deposit", "debtor_collection_electronic", "prepayment_electronic"];

function Payments() {
  const ws = useWorkspace();
  const navigate = Route.useNavigate();
  const { from, to } = resolveRange(Route.useSearch());
  const query = useQuery(opsDashboardQuery(ws.org.id, from, to, ws.entityId, ws.stationId));
  const cur = ws.org.currency;
  return (
    <div>
      <PageHeader section="Sales" title="Payment Breakdown" description="How the stations say fuel was paid for, compared with what the meters say was sold."
        actions={<RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />} />
      <Loadable query={query} height="h-96">
        {(d) => {
          if (!d.can.sales || !d.fiscal) return <EmptyState title="Sales figures are not part of your role" description="Your role shows readings and fuel stock. Sales, payment types and cash are shown to cashiers, managers, accountants and auditors." />;
          const fiscal = d.fiscal;
          const row = (k: string) => ({ key: k, label: MONEY_CATEGORY[k] ?? k, amount: d.tenders[k] ?? "0.00" });
          return (
            <div className="space-y-4">
              <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
                <Stat label="Expected from meters" value={formatMoney(d.totals.expected_sales, cur)} note={`Declared discounts ${formatMoney(d.tenders["sale_discount"] ?? "0.00", cur)}`} />
                <Stat label="Declared by payment type" value={formatMoney(d.totals.declared_sales, cur)} />
                <Stat label="Sales allocation gap" value={formatMoney(d.totals.sales_gap, cur)} note="Declared minus expected after discounts" {...(isNegative(d.totals.sales_gap) ? { tone: "danger" as const } : {})} />
                {d.can.cash && <Stat label="Cash variance" value={formatMoney(d.totals.cash_variance, cur)} note="Counted minus expected cash, kept separate from the sales gap" {...(isNegative(d.totals.cash_variance) ? { tone: "danger" as const } : {})} />}
              </div>
              <Panel title="Sales by payment type" description="Declared by the station. Electronic amounts are not checked against a bank or mobile money statement until those connections are built in Phase 8.">
                <DataTable rows={SALES.map(row)} rowKey={(r) => r.key} empty="" minWidth={480}
                  columns={[
                    { header: "Payment type", cell: (r) => <span className="font-medium">{r.label}</span> },
                    { header: "Declared", align: "right", cell: (r) => formatMoney(r.amount, cur) },
                    { header: "Verification", cell: (r) => (AWAITING.includes(r.key) ? <StatusPill tone="warning">Awaiting independent verification</StatusPill> : <StatusPill tone="neutral">Manager reported</StatusPill>) },
                  ]} />
              </Panel>
              {d.can.cash && <Panel title="Cash and collections that are not sales" description="Debt collections, prepayments, deposits, expenses, transfers and refunds change cash on hand. They are never added to sales.">
                <DataTable rows={NOT_SALES.map(row)} rowKey={(r) => r.key} empty="" minWidth={480}
                  columns={[
                    { header: "Entry", cell: (r) => <span className="font-medium">{r.label}</span> },
                    { header: "Amount", align: "right", cell: (r) => formatMoney(r.amount, cur) },
                    { header: "Verification", cell: (r) => (AWAITING.includes(r.key) ? <StatusPill tone="warning">Awaiting independent verification</StatusPill> : <StatusPill tone="neutral">Manager reported</StatusPill>) },
                  ]} />
              </Panel>}
              <Panel title="Fiscal comparison" description="A fiscal total entered by the station is compared with expected sales of the same reports. It is never added to sales.">
                {fiscal.reports_with_fiscal === 0 ? (
                  <Notice>Unavailable: none of the {fiscal.reports_without_fiscal} report(s) in this period has a fiscal total, and no fiscal device is connected. This is not counted as reconciled.</Notice>
                ) : (
                  <div className="space-y-3">
                    <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
                      <Stat label="Fiscal totals entered" value={formatMoney(fiscal.fiscal_total, cur)} note={`${fiscal.reports_with_fiscal} report(s), manager reported`} />
                      <Stat label="Expected for those reports" value={formatMoney(fiscal.expected_for_those, cur)} />
                      <Stat label="Difference" value={formatMoney(fiscal.gap, cur)} {...(isNegative(fiscal.gap) ? { tone: "danger" as const } : {})} />
                    </div>
                    {fiscal.reports_without_fiscal > 0 && <Notice>{fiscal.reports_without_fiscal} report(s) have no fiscal total and are shown as unavailable.</Notice>}
                  </div>
                )}
              </Panel>
            </div>
          );
        }}
      </Loadable>
    </div>
  );
}
