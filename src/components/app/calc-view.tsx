import { formatAmount, formatMoney, formatQuantity, isNegative } from "@/lib/format";
import { MONEY_CATEGORY, SOURCE_LABEL, type ShiftCalc } from "@/lib/ops";
import { cn } from "@/lib/utils";
import { DataTable, Notice, ReconStatus, Stat, Verification } from "@/components/app/ops";
import { Panel } from "@/components/app/page";

function signed(v: string | null | undefined, unit: "TZS" | "L", currency: string): string {
  if (v === null || v === undefined) return "—";
  return unit === "L" ? `${formatQuantity(v)} L` : formatMoney(v, currency);
}

/** Shows one calculation exactly as the database produced it: every line can be traced to a reading, a price or a record. */
export function CalcView({ calc, currency }: { calc: ShiftCalc; currency: string }) {
  const t = calc.totals;
  const cashKeys = ["opening_float", "sale_cash", "debtor_collection_cash", "prepayment_cash", "cash_transfer_in", "cash_expense", "cash_deposit", "cash_transfer_out", "cash_refund"];
  const sign: Record<string, string> = { cash_expense: "−", cash_deposit: "−", cash_transfer_out: "−", cash_refund: "−" };
  const tenderKeys = ["sale_cash", "sale_mobile_money", "sale_card", "sale_bank_transfer", "sale_credit", "sale_other"];
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <ReconStatus status={calc.overall_status} />
        <span className="text-xs text-muted-foreground">Formula {calc.formula_version}. Operational figures, not posted to the financial ledger.</span>
      </div>
      <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <Stat label="Gross litres dispensed" value={`${formatQuantity(t["gross_litres"])} L`} note={`Non-sale ${formatQuantity(t["non_sale_litres"])} L`} />
        <Stat label="Saleable litres" value={`${formatQuantity(t["saleable_litres"])} L`} />
        <Stat label="Expected sales" value={formatMoney(t["expected_sales"], currency)} note={`Declared ${formatMoney(t["declared_sales"], currency)}`} />
        <Stat label="Sales allocation gap" value={formatMoney(t["sales_gap"], currency)} {...(isNegative(t["sales_gap"]) ? { tone: "danger" as const } : {})} note="Declared minus expected" />
        <Stat label="Expected closing cash" value={formatMoney(t["expected_cash"], currency)} />
        <Stat label="Counted cash" value={formatMoney(t["counted_cash"], currency)} />
        <Stat label="Cash variance" value={formatMoney(t["cash_variance"], currency)} {...(isNegative(t["cash_variance"]) ? { tone: "danger" as const } : {})} note="Counted minus expected; negative is a shortage" />
        <Stat label="Fuel variance" value={`${formatQuantity(t["fuel_variance_litres"])} L`} {...(isNegative(t["fuel_variance_litres"]) ? { tone: "danger" as const } : {})} note="Physical minus book; negative is a shortage" />
      </div>

      <Panel title="Comparison by source" description="Each source is compared on its own. A missing source is shown as unavailable, never as reconciled.">
        <DataTable rows={calc.results} rowKey={(r) => r.source + (r.tank_id ?? "")} empty="No comparisons." minWidth={860}
          columns={[
            { header: "Source", cell: (r) => <><div className="font-medium">{SOURCE_LABEL[r.source] ?? r.source}{r.tank_id ? ` — tank ${calc.tanks.find((x) => x.tank_id === r.tank_id)?.code ?? ""}` : ""}</div><div className="max-w-xs text-xs text-muted-foreground">{r.note}</div></> },
            { header: "Verification", cell: (r) => <Verification value={r.verification} /> },
            { header: "Expected", align: "right", cell: (r) => signed(r.expected, r.unit as "TZS" | "L", currency) },
            { header: "Actual", align: "right", cell: (r) => signed(r.actual, r.unit as "TZS" | "L", currency) },
            { header: "Variance", align: "right", cell: (r) => <span className={cn(isNegative(r.variance) && "font-semibold text-destructive")}>{signed(r.variance, r.unit as "TZS" | "L", currency)}{r.variance_pct ? ` (${r.variance_pct}%)` : ""}</span> },
            { header: "Tolerance", align: "right", cell: (r) => (r.tolerance === null ? "—" : signed(r.tolerance, r.unit as "TZS" | "L", currency)) },
            { header: "Status", cell: (r) => <ReconStatus status={r.status} /> },
          ]} />
      </Panel>

      <Panel title="Meters and expected sales" description="Gross litres = closing − opening for each stretch between readings. Each stretch is priced at the price in effect during it.">
        <DataTable rows={calc.nozzles.flatMap((n) => n.segments.map((s, i) => ({ n, s, i })))} rowKey={(r) => r.n.nozzle_id + r.i} empty="No nozzles." minWidth={900}
          columns={[
            { header: "Nozzle", cell: (r) => <span className="font-medium">{r.n.pump_code} / {r.n.code} <span className="text-muted-foreground">{r.n.product_code}</span></span> },
            { header: "From", align: "right", cell: (r) => formatQuantity(r.s.from_reading) },
            { header: "To", align: "right", cell: (r) => <>{formatQuantity(r.s.to_reading)}{r.s.meter_event ? <div className="text-xs text-muted-foreground">approved {r.s.meter_event}</div> : null}</> },
            { header: "Gross L", align: "right", cell: (r) => formatQuantity(r.s.gross_litres) },
            { header: "Non-sale L", align: "right", cell: (r) => formatQuantity(r.s.non_sale_litres) },
            { header: "Saleable L", align: "right", cell: (r) => formatQuantity(r.s.saleable_litres) },
            { header: "Price", align: "right", cell: (r) => formatAmount(r.s.price) },
            { header: "Value", align: "right", cell: (r) => formatAmount(r.s.value) },
          ]} />
      </Panel>

      <Panel title="Tanks" description="Expected book stock = opening book + received + transfers in + returns − gross dispensed − transfers out ± approved adjustments. The book is never replaced by the physical reading.">
        <DataTable rows={calc.tanks} rowKey={(r) => r.tank_id} empty="No tanks." minWidth={980}
          columns={[
            { header: "Tank", cell: (r) => <span className="font-medium">{r.code}</span> },
            { header: "Opening book", align: "right", cell: (r) => formatQuantity(r.opening_book) },
            { header: "Received", align: "right", cell: (r) => formatQuantity(r.received) },
            { header: "Transfers", align: "right", cell: (r) => `${formatQuantity(r.transfer_in)} / ${formatQuantity(r.transfer_out)}` },
            { header: "Adjustments", align: "right", cell: (r) => formatQuantity(r.adjustments) },
            { header: "Dispensed", align: "right", cell: (r) => formatQuantity(r.gross_dispensed) },
            { header: "Returned", align: "right", cell: (r) => formatQuantity(r.returned_to_tank) },
            { header: "Expected", align: "right", cell: (r) => formatQuantity(r.expected_book) },
            { header: "Physical", align: "right", cell: (r) => formatQuantity(r.physical) },
            { header: "Variance", align: "right", cell: (r) => <span className={cn(isNegative(r.variance) && "font-semibold text-destructive")}>{formatQuantity(r.variance)}{r.variance_pct ? ` (${r.variance_pct}%)` : ""}</span> },
            { header: "Status", cell: (r) => <ReconStatus status={r.status} /> },
          ]} />
        {calc.tanks.some((x) => x.above_safe_capacity) && <div className="mt-6"><Notice tone="danger">A physical reading is above the safe working capacity. Follow the site emergency procedure and arrange an inspection by a qualified person.</Notice></div>}
      </Panel>

      <div className="grid gap-4 lg:grid-cols-2">
        <Panel title="Sales by payment type" description="What the station declared, compared with expected sales net of approved discounts.">
          <dl className="space-y-1.5 text-sm">
            {tenderKeys.map((k) => <div key={k} className="flex justify-between gap-3"><dt className="text-muted-foreground">{MONEY_CATEGORY[k]}</dt><dd className="tabular-nums">{formatAmount(calc.money[k])}</dd></div>)}
            <div className="flex justify-between gap-3 border-t pt-1.5 font-semibold"><dt>Declared sales</dt><dd className="tabular-nums">{formatAmount(calc.money["declared_sales"])}</dd></div>
            <div className="flex justify-between gap-3"><dt className="text-muted-foreground">Expected net of discounts ({formatAmount(calc.money["discounts"])})</dt><dd className="tabular-nums">{formatAmount(calc.money["expected_net_sales"])}</dd></div>
            <div className="flex justify-between gap-3 font-semibold"><dt>Gap</dt><dd className={cn("tabular-nums", isNegative(calc.money["sales_gap"]) && "text-destructive")}>{formatAmount(calc.money["sales_gap"])}</dd></div>
          </dl>
        </Panel>
        <Panel title="Cash on hand" description="Debt collections and deposits are cash movements, not sales. Card, mobile money and credit sales are not cash.">
          <dl className="space-y-1.5 text-sm">
            {cashKeys.map((k) => <div key={k} className="flex justify-between gap-3"><dt className="text-muted-foreground">{sign[k] ?? "+"} {k === "opening_float" ? "Opening float" : MONEY_CATEGORY[k]}</dt><dd className="tabular-nums">{formatAmount(calc.money[k])}</dd></div>)}
            <div className="flex justify-between gap-3 border-t pt-1.5 font-semibold"><dt>Expected closing cash</dt><dd className="tabular-nums">{formatAmount(calc.money["expected_cash"])}</dd></div>
            <div className="flex justify-between gap-3"><dt className="text-muted-foreground">Counted</dt><dd className="tabular-nums">{formatAmount(calc.money["counted_cash"])}</dd></div>
            <div className="flex justify-between gap-3 font-semibold"><dt>Variance</dt><dd className={cn("tabular-nums", isNegative(calc.money["cash_variance"]) && "text-destructive")}>{formatAmount(calc.money["cash_variance"])}</dd></div>
          </dl>
        </Panel>
      </div>
    </div>
  );
}
