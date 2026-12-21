import { useState } from "react";
import { useQuery } from "@tanstack/react-query";

import { rpc } from "@/lib/ops";
import { businessToday } from "@/lib/dates";
import { formatCount, formatDate, formatMoney } from "@/lib/format";
import { label, METHOD_OPTIONS, platformQuery, type InvoiceRow, type OrgRow, type Overview } from "@/lib/platform";
import { DataTable, FormDialog, Loadable, Notice, type Column } from "@/components/app/ops";
import { Panel, StatusPill } from "@/components/app/page";
import { Figure, usePlatformAct } from "@/components/platform/shared";
import { Button } from "@/components/ui/button";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

export function BillingTab() {
  const overview = useQuery(platformQuery<Overview>("overview", "platform_overview"));
  const orgs = useQuery(platformQuery<OrgRow[]>("orgs", "platform_org_list"));
  const invoices = useQuery(platformQuery<InvoiceRow[]>("invoices", "platform_invoices_list"));
  const [orgId, setOrgId] = useState("");
  const [issuing, setIssuing] = useState(false);
  const [paying, setPaying] = useState<InvoiceRow | null>(null);
  const [voiding, setVoiding] = useState<InvoiceRow | null>(null);
  const customers = (orgs.data ?? []).filter((o) => !o.is_demo);
  const org = customers.find((o) => o.id === orgId);

  const issue = usePlatformAct((v: Record<string, string>) => rpc("platform_issue_invoice", {
    _org: orgId, _period_start: v["period_start"], _period_end: v["period_end"], _station_count: Number(v["station_count"]),
    _unit_price: v["unit_price"], _due_date: v["due_date"], _note: v["note"] || null,
  }), "Invoice issued", () => setIssuing(false));
  const pay = usePlatformAct((v: Record<string, string>) => rpc("platform_record_payment", {
    _invoice: paying?.id, _amount: v["amount"], _paid_on: v["paid_on"], _method: v["method"], _reference: v["reference"],
  }), "Payment recorded", () => setPaying(null));
  const cancel = usePlatformAct((v: Record<string, string>) => rpc("platform_void_invoice", { _invoice: voiding?.id, _reason: v["reason"] }), "Invoice cancelled", () => setVoiding(null));

  const columns: Column<InvoiceRow>[] = [
    { header: "Invoice", cell: (i) => (
      <div>
        <span className="font-semibold">{i.invoice_no}</span>
        <div className="text-xs text-muted-foreground">{i.organization}</div>
      </div>) },
    { header: "Period", cell: (i) => (
      <div className="whitespace-nowrap">
        {formatDate(i.period_start)} – {formatDate(i.period_end)}
        <div className="text-xs text-muted-foreground">{formatCount(i.station_count)} stations × {formatMoney(i.unit_price, i.currency)}{i.plan_name ? ` · ${i.plan_name}` : ""}</div>
      </div>) },
    { header: "Amount", align: "right", cell: (i) => formatMoney(i.amount, i.currency) },
    { header: "Received", align: "right", cell: (i) => (
      <div>
        {formatMoney(i.paid, i.currency)}
        {i.payments.map((p) => <div key={p.id} className="text-xs text-muted-foreground">{formatDate(p.paid_on)} · {label(p.method)} · {p.reference}</div>)}
      </div>) },
    { header: "Still owed", align: "right", cell: (i) => i.status === "void" ? "—" : formatMoney(i.outstanding, i.currency) },
    { header: "Due", cell: (i) => <span className="whitespace-nowrap">{formatDate(i.due_date)}</span> },
    { header: "Status", cell: (i) => i.status === "paid" ? <StatusPill tone="success">Paid</StatusPill>
      : i.status === "void" ? <span title={i.void_reason ?? ""}><StatusPill tone="neutral">Cancelled</StatusPill></span>
      : i.overdue ? <StatusPill tone="danger">Overdue</StatusPill> : <StatusPill tone="gold">Issued</StatusPill> },
    { header: "", cell: (i) => i.status === "issued" ? (
      <div className="flex justify-end gap-1">
        <Button size="sm" variant="outline" onClick={() => setPaying(i)} aria-label={`Record payment for ${i.invoice_no}`}>Record payment</Button>
        {i.payments.length === 0 && <Button size="sm" variant="ghost" onClick={() => setVoiding(i)} aria-label={`Cancel ${i.invoice_no}`}>Cancel</Button>}
      </div>) : null },
  ];

  return (
    <>
      <Loadable query={overview} height="h-24">
        {(k) => (
          <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
            <Figure label="Recurring revenue per month" value={formatMoney(k.mrr, k.currency)} note={`${formatCount(k.billable_stations)} billable stations`} />
            <Figure label="Recurring revenue per year" value={formatMoney(k.arr, k.currency)} note="Monthly figure × 12" />
            <Figure label="Invoiced and not yet received" value={formatMoney(k.outstanding, k.currency)} />
            <Figure label="Overdue invoices" value={formatCount(k.overdue_invoices)} />
          </div>
        )}
      </Loadable>
      <div className="mt-3">
        <Notice>
          Invoices and payments are recorded by hand. No online payment service is connected, nothing is charged automatically, no tax is added to an invoice,
          and recording a payment does not change a subscription: change it under Organizations.
        </Notice>
      </div>
      <Panel className="mt-4" title="Invoices to customers" description="One invoice per organization and period. A payment can be part of the amount; an invoice with a payment cannot be cancelled."
        action={
          <div className="flex items-center gap-2">
            <Select value={orgId} onValueChange={setOrgId}>
              <SelectTrigger className="h-9 w-56" aria-label="Organization to invoice"><SelectValue placeholder="Choose organization…" /></SelectTrigger>
              <SelectContent>{customers.map((o) => <SelectItem key={o.id} value={o.id}>{o.name}</SelectItem>)}</SelectContent>
            </Select>
            <Button size="sm" disabled={!org} onClick={() => setIssuing(true)}>New invoice</Button>
          </div>}>
        <Loadable query={invoices}>{(rows) => <DataTable columns={columns} rows={rows} rowKey={(i) => i.id} empty="No invoices yet." minWidth={1040} />}</Loadable>
      </Panel>

      <FormDialog open={issuing} onOpenChange={setIssuing} pending={issue.isPending} wide title={`New invoice for ${org?.name ?? ""}`} submitLabel="Issue invoice"
        description="The amount is the number of stations times the price per station for the whole period. It is worked out when the invoice is saved."
        initial={{ station_count: org && org.active_stations > 0 ? String(org.active_stations) : "", unit_price: org?.price ?? "" }} onSubmit={(v) => issue.mutate(v)}
        fields={[
          { name: "period_start", label: "Period from", type: "date", required: true },
          { name: "period_end", label: "Period to", type: "date", required: true },
          { name: "station_count", label: "Stations billed", type: "integer", required: true, hint: "Filled with the active stations today." },
          { name: "unit_price", label: "Price per station for this period", unit: "TZS", type: "decimal", required: true, hint: "Filled with the plan's monthly price." },
          { name: "due_date", label: "Due date", type: "date", required: true },
          { name: "note", label: "Note", type: "textarea" },
        ]} />
      <FormDialog open={!!paying} onOpenChange={(o) => { if (!o) setPaying(null); }} pending={pay.isPending} title={`Payment for ${paying?.invoice_no ?? ""}`} submitLabel="Record payment"
        description={`Still owed: ${paying ? formatMoney(paying.outstanding, paying.currency) : ""}. Record only money GoFuel has received.`}
        initial={{ amount: paying?.outstanding ?? "", paid_on: businessToday(), method: "bank_transfer" }} onSubmit={(v) => pay.mutate(v)}
        fields={[
          { name: "amount", label: "Amount received", unit: "TZS", type: "decimal", required: true },
          { name: "paid_on", label: "Date received", type: "date", required: true },
          { name: "method", label: "How it was paid", type: "select", options: METHOD_OPTIONS, required: true },
          { name: "reference", label: "Reference", required: true, hint: "Bank, cheque or mobile money reference." },
        ]} />
      <FormDialog open={!!voiding} onOpenChange={(o) => { if (!o) setVoiding(null); }} pending={cancel.isPending} title={`Cancel ${voiding?.invoice_no ?? ""}`} submitLabel="Cancel invoice"
        description="The invoice stays on record as cancelled and its period can be invoiced again." onSubmit={(v) => cancel.mutate(v)}
        fields={[{ name: "reason", label: "Reason", type: "textarea", required: true }]} />
    </>
  );
}
