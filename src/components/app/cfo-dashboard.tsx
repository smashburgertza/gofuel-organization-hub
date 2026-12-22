import { Link } from "@tanstack/react-router";
import { ArrowRight } from "lucide-react";

import { Panel } from "@/components/app/page";
import { cfoReviewItems } from "@/lib/cfo-review";
import { formatDate, formatMoney, formatPct, isNegative } from "@/lib/format";
import type { Overview } from "@/lib/overview";
import { cn } from "@/lib/utils";

export function CfoDashboard({ overview, canViewLedger }: { overview: Overview; canViewLedger: boolean }) {
  const { pl, previous, change, balances, scope } = overview;
  const { from, to, currency } = scope;
  const items = cfoReviewItems(overview);
  const performance = [
    { label: "Revenue", current: pl.revenue, prior: previous.revenue, change: change.revenue_pct, section: "revenue" },
    { label: "Gross profit", current: pl.gross_profit, prior: previous.gross_profit, change: change.gross_profit_pct, section: "revenue,cost_of_sales" },
    { label: "Operating profit", current: pl.operating_profit, prior: previous.operating_profit, change: change.operating_profit_pct, section: "revenue,cost_of_sales,operating_expense" },
    ...(scope.includes_unallocated ? [{
      label: "Profit before tax", current: pl.profit_before_tax, prior: previous.profit_before_tax, change: change.profit_before_tax_pct,
      section: "revenue,cost_of_sales,operating_expense,other_income,other_expense,financing_expense",
    }] : []),
  ];
  const position = [
    { label: "Cash and bank", value: balances.cash_and_bank, subtype: "cash,bank" },
    { label: "Customer receivables", value: balances.receivables, subtype: "receivable" },
    { label: "Supplier payables", value: balances.payables, subtype: "payable" },
    { label: "Fuel inventory", value: balances.inventory, subtype: "inventory" },
  ];

  return (
    <div className="space-y-4">
      <Panel title="Profit and revenue" description="Compare the selected period with the reference period above.">
        {overview.meta.journal_count === 0 ? <p className="text-sm text-muted-foreground">Period performance appears after journals are posted.</p> : (
          <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
            {performance.map((metric) => (
              <li key={metric.label} className="min-w-0 rounded-lg border p-3">
                <h3 className="text-sm font-semibold">{metric.label}</h3>
                <dl className="mt-3 space-y-2 text-sm">
                  <div><dt className="text-muted-foreground">Selected period</dt><dd className="text-lg font-semibold tabular-nums [overflow-wrap:anywhere]">{formatMoney(metric.current, currency)}</dd></div>
                  <div><dt className="text-muted-foreground">Comparison period</dt><dd className="tabular-nums [overflow-wrap:anywhere]">{formatMoney(metric.prior, currency)}</dd></div>
                  <div><dt className="text-muted-foreground">Change</dt><dd className={cn("font-semibold tabular-nums", isNegative(metric.change) && "text-destructive")}>{formatPct(metric.change)}</dd></div>
                </dl>
                {canViewLedger && <LedgerLink label={metric.label} search={{ section: metric.section, from, to }} />}
              </li>
            ))}
          </ul>
        )}
      </Panel>
      <Panel title="Cash and working capital" description={`Ledger balances as of ${formatDate(to)}.`}>
        <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          {position.map((metric) => (
            <li key={metric.label} className="min-w-0 rounded-lg border p-3">
              <h3 className="text-sm text-muted-foreground">{metric.label}</h3>
              <p className="mt-1 text-lg font-semibold tabular-nums [overflow-wrap:anywhere]">{formatMoney(metric.value, currency)}</p>
              {canViewLedger && <LedgerLink label={metric.label} search={{ subtype: metric.subtype, to }} />}
            </li>
          ))}
        </ul>
      </Panel>
      <Panel title="Period review" description="Checks based on the posted figures and period status.">
        {items.length > 0
          ? <ul className="list-disc space-y-2 pl-5 text-sm">{items.map((item) => <li key={item}>{item}</li>)}</ul>
          : <p className="text-sm text-muted-foreground">These checks found nothing to flag for this period.</p>}
      </Panel>
    </div>
  );
}

function LedgerLink({ label, search }: { label: string; search: { section?: string; subtype?: string; from?: string; to: string } }) {
  return (
    <Link to="/finance/general-ledger" search={search} aria-label={`Open ledger for ${label}`}
      className="mt-2 inline-flex min-h-9 items-center gap-1 text-sm font-semibold text-gold-deep underline-offset-4 hover:underline">
      Open ledger <ArrowRight aria-hidden className="size-4" />
    </Link>
  );
}
