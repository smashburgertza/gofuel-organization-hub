import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { useWorkspace } from "@/lib/workspace";
import { monthToDate } from "@/lib/finance";
import { type Combined } from "@/lib/money";
import { rpc, validateRange } from "@/lib/ops";
import { formatDate } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel } from "@/components/app/page";
import { Loadable, Notice, RangeInputs } from "@/components/app/ops";
import { Amount, NotAllowed } from "@/components/app/finance";
import { CsvButton, PrintButton } from "@/components/app/money";

export const Route = createFileRoute("/_authenticated/_app/finance/consolidation")({
  validateSearch: validateRange,
  head: () => pageHead("Consolidation", "The statements of the legal entities side by side, with their total."),
  component: Consolidation,
});

const ROWS: [string, string, boolean][] = [["revenue", "Revenue", false], ["cost_of_sales", "Cost of sales", false], ["gross_profit", "Gross profit", true], ["operating_expenses", "Operating expenses", false],
  ["net_profit", "Net profit for the period", true], ["assets", "Assets at the end", false], ["liabilities", "Liabilities at the end", false], ["equity", "Equity and result at the end", true]];

function Consolidation() {
  const ws = useWorkspace();
  const search = Route.useSearch();
  const navigate = Route.useNavigate();
  const { from, to } = monthToDate(search, ws.org.timezone);
  const allowed = ws.canAnywhere("finance.view");
  const query = useQuery({ queryKey: ["ops", "money", "combined", ws.org.id, from, to], enabled: allowed, queryFn: () => rpc<Combined>("consolidated_statements", { _org: ws.org.id, _from: from, _to: to }) });
  const header = <PageHeader section="Finance and Accounting" title="Consolidation" description="Every legal entity you can see, side by side, with the total. Each entity keeps its own books."
    actions={<><RangeInputs from={from} to={to} onChange={(f, t) => void navigate({ search: { from: f, to: t } })} />
      {query.data && <CsvButton name={`combined-${from}-${to}`} rows={() => [["Line", ...query.data.entities.map((e) => e.name), "Total"], ...ROWS.map(([k, label]) => [label, ...query.data.entities.map((e) => e[k]), query.data.total[k]])]} />}
      <PrintButton /></>} />;
  if (!allowed) return <div>{header}<NotAllowed what="Financial statements" /></div>;
  return (
    <div>
      {header}
      <Loadable query={query} height="h-96">
        {(d) => (
          <div className="space-y-3">
            <div className="text-xs text-muted-foreground">{formatDate(d.from)} – {formatDate(d.to)} · Currency: {d.currency} · Not audited{d.all_entities ? "" : " · Only the legal entities your role covers"}</div>
            <Notice tone="warning">This is a sum, not a consolidation in the accounting sense: amounts the legal entities owe each other and sales between them are not removed. Fuel transfers between legal entities are still refused by operations, and no foreign currency translation exists.</Notice>
            <Panel>
              <div className="-m-4 overflow-x-auto">
                <table className="w-full text-sm" style={{ minWidth: 320 + d.entities.length * 170 }}>
                  <thead><tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground"><th scope="col" className="px-4 py-2">Line</th>
                    {d.entities.map((e) => <th key={e.legal_entity_id} scope="col" className="px-4 py-2 text-right">{e.name}</th>)}<th scope="col" className="px-4 py-2 text-right">Total</th></tr></thead>
                  <tbody>
                    {ROWS.map(([k, label, strong]) => (
                      <tr key={k} className={`border-b last:border-0 ${strong ? "bg-secondary/60 font-semibold" : ""}`}>
                        <td className="px-4 py-2">{label}</td>
                        {d.entities.map((e) => <td key={e.legal_entity_id} className="whitespace-nowrap px-4 py-2 text-right"><Amount value={e[k]} /></td>)}
                        <td className="whitespace-nowrap px-4 py-2 text-right"><Amount value={d.total[k]} /></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </Panel>
          </div>
        )}
      </Loadable>
    </div>
  );
}
