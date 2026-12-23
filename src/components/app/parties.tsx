import { useState } from "react";
import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { hasOverdueReceivables, isOverdueInvoice } from "@/lib/credit-review";
import { DOC_TYPE, type Aging, type PartyRow, type PartyStatement } from "@/lib/money";
import { newKey, rpc } from "@/lib/ops";
import { formatCount, formatDate, formatMoney } from "@/lib/format";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, DecideButtons, FormDialog, Loadable, Notice, Stat, useAct } from "@/components/app/ops";
import { Amount, EntityChooser, JournalDialog, NotAllowed, useEntity } from "@/components/app/finance";
import { ApprovalNote, CsvButton, DocStatus, MappingNotice, noneOption, pick, ReasonButton, useFinSetup } from "@/components/app/money";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { cn } from "@/lib/utils";

const AGING_COLUMNS = [
  ["not_due", "Not due"], ["d30", "1–30 days"], ["d60", "31–60 days"],
  ["d90", "61–90 days"], ["older", "Over 90 days"], ["unused", "Unused payments and credits"], ["balance", "Balance"],
] as const;

/** Accounts receivable (customers) or accounts payable (suppliers): what is owed by age, and each party's documents. */
export function PartyLedger({ kind }: { kind: "customer" | "supplier" }) {
  const ws = useWorkspace();
  const entity = useEntity();
  const mod = kind === "customer" ? "customers" : "suppliers";
  const side = kind === "customer" ? "receivable" : "payable";
  const who = kind === "customer" ? "customer" : "supplier";
  const allowed = ws.canAnywhere(`${mod}.view`);
  const setup = useFinSetup();
  const [editing, setEditing] = useState<PartyRow | "new" | null>(null);
  const [open, setOpen] = useState<string | null>(null);
  const [invoiceSearch, setInvoiceSearch] = useState("");
  const [invoicesOnly, setInvoicesOnly] = useState(false);
  const [overdueInvoicesOnly, setOverdueInvoicesOnly] = useState(false);
  const [customerSearch, setCustomerSearch] = useState("");
  const [overdueCustomersOnly, setOverdueCustomersOnly] = useState(false);
  const [form, setForm] = useState<"invoice" | "credit_note" | "payment" | null>(null);
  const [key, setKey] = useState(newKey);
  const [journal, setJournal] = useState<string | null>(null);
  const base = { _org: ws.org.id, _entity: entity?.id };
  const parties = useQuery({ queryKey: ["ops", "money", "parties", kind, base], enabled: allowed && !!entity, queryFn: () => rpc<PartyRow[]>("party_list", { ...base, _kind: kind }) });
  const aging = useQuery({ queryKey: ["ops", "money", "aging", side, base], enabled: allowed && !!entity, queryFn: () => rpc<Aging>("party_aging", { ...base, _side: side }) });
  const statement = useQuery({ queryKey: ["ops", "money", "party", ws.org.id, open], enabled: allowed && !!open, queryFn: () => rpc<PartyStatement>("party_statement", { _org: ws.org.id, _party: open }) });
  const can = setup.data?.can ?? {};
  const done = () => { setForm(null); setKey(newKey()); };
  function openStatement(id: string) {
    setInvoiceSearch("");
    setInvoicesOnly(false);
    setOverdueInvoicesOnly(false);
    setOpen(id);
  }
  const saveParty = useAct((v: Record<string, string>) => rpc("save_party", { _entity: entity?.id, _id: editing !== "new" && editing ? editing.id : null, _kind: kind, _name: v["name"], _tin: v["tin"] ?? "", _phone: v["phone"] ?? "",
    _email: v["email"] ?? "", _terms: Number(v["terms"] || "0"), _active: v["active"] === "yes" }), "Saved", () => setEditing(null));
  const saveDoc = useAct((v: Record<string, string>) => rpc("record_party_document", { _party: open, _doc_type: form, _date: v["date"], _due: v["due"] || null, _number: v["number"] ?? "", _description: v["description"], _amount: v["amount"],
    _account: v["account"], _tax_code: pick(v["tax_code"]), _station: pick(v["station"]), _key: key,
    _allocations: form === "credit_note" && pick(v["invoice"]) ? [{ document_id: v["invoice"], amount: v["allocated"] || v["amount"] }] : null }), "Posted to the ledger", done);
  const savePayment = useAct((v: Record<string, string>) => rpc("record_party_payment", { _party: open, _date: v["date"], _amount: v["amount"], _financial_account: v["account"], _reference: v["reference"] ?? "", _key: key,
    _allocations: pick(v["invoice"]) ? [{ document_id: v["invoice"], amount: v["allocated"] || v["amount"] }] : null }), kind === "customer" ? "Payment posted" : "Payment recorded. It waits for another person's approval", done);
  const decide = useAct((a: { id: string; approve: boolean; reason: string }) => rpc("decide_supplier_payment", { _doc: a.id, _approve: a.approve, _reason: a.reason }), "Decision recorded");
  const reverse = useAct((a: { id: string; reason: string }) => rpc("reverse_party_document", { _doc: a.id, _reason: a.reason }), "Document reversed");

  const title = kind === "customer" ? "Accounts Receivable" : "Accounts Payable";
  const header = <PageHeader section="Finance and Accounting" title={title}
    description={kind === "customer" ? "What customers owe, by age, with their invoices and payments." : "What is owed to suppliers, by age, with their invoices and payments."}
    actions={<>{aging.data && <CsvButton name={`${side}-aging-${aging.data.as_of}`} rows={() => [[kind === "customer" ? "Customer" : "Supplier", "Not due", "1-30 days", "31-60 days", "61-90 days", "Over 90 days", "Unused payments and credits", "Balance"],
      ...aging.data.rows.map((r) => [r.name, r.not_due, r.d30, r.d60, r.d90, r.older, r.unused, r.balance])]} />}
      {can[`${mod}.create`] && <Button onClick={() => setEditing("new")}><Plus /> Add {who}</Button>}</>} />;
  if (!allowed) return <div>{header}<NotAllowed what={title} /></div>;
  if (!entity) return <div>{header}<EntityChooser /></div>;
  const p = editing && editing !== "new" ? editing : null;
  const openInvoices = (statement.data?.rows ?? []).filter((r) => r.doc_type === "invoice" && r.status === "posted" && /[1-9]/.test(r.open));
  const invoiceOptions = [{ ...noneOption, label: "Not set against an invoice" }, ...openInvoices.map((r) => ({ value: r.id, label: `${r.number ?? "No number"}, ${formatDate(r.doc_date)}, open ${formatMoney(r.open, setup.data?.currency)}` }))];
  const accountOptions = (setup.data?.accounts ?? []).filter((a) => !["inventory", "cash", "bank", "receivable"].includes(a.subtype)).map((a) => ({ value: a.id, label: `${a.code} ${a.name}` }));
  const taxOptions = [{ ...noneOption, label: "No tax" }, ...(setup.data?.tax_codes ?? []).filter((t) => t.is_active && (t.applies_to === "both" || t.applies_to === (kind === "customer" ? "sales" : "purchases"))).map((t) => ({ value: t.id, label: `${t.code} (${t.rate_pct}%)` }))];
  return (
    <div>
      {header}
      <div className="space-y-4">
        {setup.data && <MappingNotice confirmed={setup.data.mapping_confirmed} />}
        <Loadable query={aging}>
          {(a) => {
            const customer = kind === "customer";
            const term = customerSearch.trim().toLowerCase();
            const rows = customer ? a.rows.filter((row) =>
              row.name.toLowerCase().includes(term) && (!overdueCustomersOnly || hasOverdueReceivables(row))) : a.rows;
            const filtered = customer && (term !== "" || overdueCustomersOnly);
            return (
            <>
              <div className="grid gap-3 sm:grid-cols-3">
                <Stat label={kind === "customer" ? "Owed by named customers" : "Owed to named suppliers"} value={formatMoney(a.totals.balance, a.currency)} note={`As at ${formatDate(a.as_of)}`} />
                <Stat label="In the ledger" value={formatMoney(a.totals.ledger, a.currency)} note={kind === "customer" ? "Balance of the customer debts account" : "Balance of the supplier debts account"} />
                <Stat label={`Not tied to a named ${who}`} value={formatMoney(a.totals.not_assigned, a.currency)} {...(/[1-9]/.test(a.totals.not_assigned) ? { tone: "danger" as const } : {})}
                  note={kind === "customer" ? "Credit sales posted from station reports and manual journals" : "Manual journals on the supplier debts account"} />
              </div>
              <Panel title={customer ? "Customer credit review" : "By age"} description={customer
                ? `Recorded receivables as of ${formatDate(a.as_of)}. Open a customer to review their invoices and payments.`
                : "Days past the due date of each open invoice."}>
                {customer && (
                  <div className="mb-4 space-y-2">
                    <Label htmlFor="customer-credit-search">Find a customer with receivables</Label>
                    <Input id="customer-credit-search" className="h-11 max-w-md" type="search" autoComplete="off"
                      value={customerSearch} onChange={(event) => setCustomerSearch(event.target.value)} />
                    <label className="flex min-h-11 items-center gap-2 text-sm">
                      <input type="checkbox" checked={overdueCustomersOnly} onChange={(event) => setOverdueCustomersOnly(event.target.checked)} />
                      Customers with overdue invoices only
                    </label>
                    <p role="status" className="text-xs text-muted-foreground">Showing {rows.length} of {a.rows.length} customers in the aging report</p>
                  </div>
                )}
                {rows.length === 0 ? <p className="py-8 text-center text-sm text-muted-foreground">{filtered ? "No customers match these filters." : "Nothing is open."}</p> : (
                  <>
                  {customer && <ul className="space-y-2 lg:hidden">
                    {rows.map((row) => (
                      <li key={row.party_id} className="space-y-2 rounded-lg border p-3">
                        <button type="button" onClick={() => openStatement(row.party_id)} className="min-h-11 text-left font-semibold text-gold-deep underline-offset-4 hover:underline [overflow-wrap:anywhere]">{row.name}</button>
                        <dl className="grid grid-cols-2 gap-2 text-sm">
                          {AGING_COLUMNS.map(([key, label]) => <div key={key}>
                            <dt className="text-xs text-muted-foreground">{label}</dt>
                            <dd className="font-medium tabular-nums [overflow-wrap:anywhere]">{formatMoney(row[key], a.currency)}</dd>
                          </div>)}
                        </dl>
                      </li>
                    ))}
                  </ul>}
                  <div className={cn("overflow-x-auto", customer ? "hidden lg:block" : "-m-4")}>
                    <table className="w-full min-w-[880px] text-sm">
                      <thead><tr className="border-b bg-secondary text-left text-xs font-semibold text-muted-foreground">
                        <th scope="col" className="px-4 py-2">{kind === "customer" ? "Customer" : "Supplier"}</th>
                        {AGING_COLUMNS.map(([key, label]) => <th key={key} scope="col" className="px-4 py-2 text-right">{label}</th>)}
                      </tr></thead>
                      <tbody>
                        {rows.map((r) => (
                          <tr key={r.party_id} className="border-b hover:bg-accent/40">
                            <td className="px-4 py-2"><button type="button" className="text-left font-medium hover:underline" onClick={() => openStatement(r.party_id)}>{r.name}</button></td>
                            {AGING_COLUMNS.map(([key]) => <td key={key} className="whitespace-nowrap px-4 py-2 text-right"><Amount value={r[key]} blankZero={key !== "balance"} /></td>)}
                          </tr>
                        ))}
                        {!filtered && <tr className="bg-secondary/60 font-semibold"><td className="px-4 py-2">Total</td>
                          {AGING_COLUMNS.map(([key]) => <td key={key} className="whitespace-nowrap px-4 py-2 text-right"><Amount value={a.totals[key]} /></td>)}</tr>}
                      </tbody>
                    </table>
                  </div>
                  </>
                )}
              </Panel>
            </>
            );
          }}
        </Loadable>
        <Panel title={kind === "customer" ? "Customers" : "Suppliers"} description="Open one to see its documents and to record an invoice, a credit note or a payment.">
          <Loadable query={parties}>
            {(rows) => (
              <DataTable rows={rows} rowKey={(r) => r.id} empty={`No ${who} yet.`} minWidth={760}
                columns={[
                  { header: "Name", cell: (r) => <><button type="button" className="text-left font-medium hover:underline" onClick={() => openStatement(r.id)}>{r.name}</button>
                    <div className="text-xs text-muted-foreground">{[r.tax_identification_number && `TIN ${r.tax_identification_number}`, r.phone, r.email].filter(Boolean).join(" · ")}</div></> },
                  { header: "Payment terms", cell: (r) => (r.payment_terms_days === 0 ? "On the invoice date" : `${r.payment_terms_days} days`) },
                  { header: "Status", cell: (r) => <><StatusPill tone={r.is_active ? "success" : "neutral"}>{r.is_active ? "In use" : "Switched off"}</StatusPill>{r.pending > 0 && <div className="mt-1 text-xs font-semibold text-warning">{formatCount(r.pending)} waiting for approval</div>}</> },
                  { header: "Balance", align: "right", cell: (r) => <Amount value={r.balance} /> },
                  { header: "", align: "right", cell: (r) => <div className="flex justify-end gap-1.5"><Button size="sm" variant="outline" onClick={() => openStatement(r.id)}>Open</Button>{can[`${mod}.create`] && <Button size="sm" variant="ghost" onClick={() => setEditing(r)}>Edit</Button>}</div> },
                ]} />
            )}
          </Loadable>
        </Panel>
        <Notice>{kind === "customer"
          ? "Corporate accounts, vehicles, drivers, credit limits and fuel authorizations belong to a later phase. Credit sales declared in station reports reach the customer debts account without a customer name, which is why part of the ledger balance can be \"not tied to a named customer\"."
          : <>A supplier invoice for delivered fuel is recorded against Goods received not invoiced, the account the delivery was posted to. {ws.canAnywhere("ledger.view") && <Link to="/finance/postings" search={{ deliveries: true }} className="font-semibold text-gold-deep hover:underline">Review delivery costs</Link>}</>}</Notice>
      </div>

      <Dialog open={!!open} onOpenChange={(o) => { if (!o) { setOpen(null); setForm(null); } }}>
        <DialogContent className="max-h-[92vh] overflow-y-auto sm:max-w-4xl">
          <DialogHeader><DialogTitle>{statement.data?.name ?? ""}</DialogTitle><DialogDescription>Documents newest first. Posted documents are never edited; a correction is a reversal.</DialogDescription></DialogHeader>
          <Loadable query={statement}>
            {(st) => {
              const term = invoiceSearch.trim().toLowerCase();
              const documents = st.rows.filter((row) =>
                (!invoicesOnly || row.doc_type === "invoice") &&
                (!overdueInvoicesOnly || isOverdueInvoice(row, aging.data?.as_of)) &&
                (!term || [row.number, row.description].some((value) => value?.toLowerCase().includes(term))));
              return (
              <div className="space-y-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="text-sm">{kind === "customer" ? "Receivables balance" : "Balance"} <span className="ml-1 text-base font-bold tabular-nums">{formatMoney(st.balance, aging.data?.currency ?? setup.data?.currency ?? ws.org.currency)}</span></div>
                  <div className="flex flex-wrap gap-1.5">
                    {can[`${mod}.post`] && <><Button size="sm" onClick={() => setForm("invoice")}>Invoice</Button><Button size="sm" variant="outline" onClick={() => setForm("credit_note")}>Credit note</Button></>}
                    {can[kind === "customer" ? "customers.post" : "suppliers.create"] && <Button size="sm" variant="outline" onClick={() => setForm("payment")}>{kind === "customer" ? "Payment received" : "Payment to supplier"}</Button>}
                  </div>
                </div>
                <div className="space-y-2">
                    <Label htmlFor="party-document-search">Find {who} documents</Label>
                    <Input id="party-document-search" type="search" className="max-w-md" autoComplete="off"
                      placeholder="Document number or description" value={invoiceSearch} onChange={(event) => setInvoiceSearch(event.target.value)} />
                    <label className="flex min-h-10 items-center gap-2 text-sm">
                      <input type="checkbox" checked={invoicesOnly} onChange={(event) => setInvoicesOnly(event.target.checked)} />
                      Invoices only
                    </label>
                    {kind === "customer" && aging.data && <label className="flex min-h-10 items-center gap-2 text-sm">
                      <input type="checkbox" checked={overdueInvoicesOnly} onChange={(event) => setOverdueInvoicesOnly(event.target.checked)} />
                      Overdue invoices only as of {formatDate(aging.data.as_of)}
                    </label>}
                    <p role="status" className="text-xs text-muted-foreground">Showing {documents.length} of {st.rows.length} loaded documents</p>
                </div>
                <div className="p-4">
                <DataTable rows={documents} rowKey={(r) => r.id} empty={st.rows.length ? "No documents match these filters." : "No document yet."} minWidth={820}
                  columns={[
                    { header: "Date", cell: (r) => <>{formatDate(r.doc_date)}{r.due_date && <div className="text-xs text-muted-foreground">due {formatDate(r.due_date)}</div>}</> },
                    { header: "Document", cell: (r) => <><div className="font-medium">{DOC_TYPE[r.doc_type] ?? r.doc_type}{r.number ? ` ${r.number}` : ""}</div><div className="text-xs text-muted-foreground">{r.description}</div></> },
                    { header: "Amount", align: "right", cell: (r) => <><Amount value={r.amount} />{/[1-9]/.test(r.tax_amount) && <div className="text-xs text-muted-foreground">incl. tax <Amount value={r.tax_amount} /></div>}</> },
                    { header: "Open", align: "right", cell: (r) => (r.status === "posted" ? <Amount value={r.open} /> : "") },
                    { header: "Status", cell: (r) => <><DocStatus status={r.status} /><ApprovalNote item={r} waiting={r.status === "pending"} />
                      {r.reversal_reason && <div className="mt-1 text-xs text-muted-foreground">{r.reversal_reason}</div>}
                      {r.entry_number !== null && r.journal_entry_id && <button type="button" className="mt-1 block text-xs font-medium hover:underline" onClick={() => setJournal(r.journal_entry_id)}>Journal #{r.entry_number}</button>}</> },
                    { header: "", align: "right", cell: (r) => (
                      r.status === "pending" && can["suppliers.approve"] && !r.is_mine ? <DecideButtons pending={decide.isPending} onDecide={(approve, reason) => decide.mutate({ id: r.id, approve, reason })} />
                      : r.status === "posted" && !r.from_expense && can[`${mod}.reverse`] ? <ReasonButton label="Reverse" title="Reverse this document" description="A reversal journal is posted today. The original stays in the ledger." pending={reverse.isPending} onSubmit={(reason) => reverse.mutate({ id: r.id, reason })} variant="ghost" />
                      : null) },
                  ]} />
                </div>
              </div>
              );
            }}
          </Loadable>
        </DialogContent>
      </Dialog>

      <FormDialog open={editing !== null} onOpenChange={(o) => !o && setEditing(null)} pending={saveParty.isPending} wide title={p ? `Edit ${who}` : `Add ${who}`} description="Only the details needed for invoices and statements."
        initial={p ? { name: p.name, tin: p.tax_identification_number ?? "", phone: p.phone ?? "", email: p.email ?? "", terms: String(p.payment_terms_days), active: p.is_active ? "yes" : "no" } : { terms: "0", active: "yes" }}
        fields={[{ name: "name", label: "Name", required: true }, { name: "tin", label: "Tax identification number" }, { name: "phone", label: "Phone" }, { name: "email", label: "Email" },
          { name: "terms", label: "Payment terms in days", type: "integer", required: true, hint: "Sets the due date of new invoices" },
          { name: "active", label: "Status", type: "select", required: true, options: [{ value: "yes", label: "In use" }, { value: "no", label: "Switched off" }] }]}
        onSubmit={(v) => saveParty.mutate(v)} />
      <FormDialog open={form === "invoice" || form === "credit_note"} onOpenChange={(o) => !o && setForm(null)} pending={saveDoc.isPending} wide
        {...(kind === "supplier" && form === "invoice" ? { smartScan: { kind: "supplierInvoice" as const, currency: setup.data?.currency } } : {})}
        title={`${form === "credit_note" ? "Credit note" : "Invoice"}: ${statement.data?.name ?? ""}`} description="Posted to the ledger when you save. The amount includes tax when a tax code is chosen." submitLabel="Post"
        initial={{ date: setup.data?.today ?? "", tax_code: "none", station: "none", invoice: "none" }}
        fields={[
          { name: "date", label: "Date", type: "date", required: true }, { name: "number", label: "Document number" },
          ...(form === "invoice" ? [{ name: "due", label: "Due date", type: "date" as const, hint: "Left empty, the payment terms are used" }] : []),
          { name: "amount", label: "Amount, tax included", type: "decimal", required: true, unit: setup.data?.currency ?? "" },
          { name: "account", label: kind === "customer" ? "Income account" : "Expense or liability account", type: "select", required: true, options: accountOptions },
          { name: "tax_code", label: "Tax code", type: "select", required: true, options: taxOptions },
          { name: "station", label: "Station", type: "select", required: true, options: [{ ...noneOption, label: "Head office" }, ...(setup.data?.stations ?? []).map((s) => ({ value: s.id, label: s.name }))] },
          ...(form === "credit_note" ? [{ name: "invoice", label: "Set against invoice", type: "select" as const, required: true, options: invoiceOptions },
            { name: "allocated", label: "Amount set against that invoice", type: "decimal" as const, show: (v: Record<string, string>) => v["invoice"] !== "none" && !!v["invoice"], hint: "Left empty, the whole credit note is used" }] : []),
          { name: "description", label: "What it is for", type: "textarea", required: true },
        ]}
        onSubmit={(v) => saveDoc.mutate(v)} />
      <FormDialog open={form === "payment"} onOpenChange={(o) => !o && setForm(null)} pending={savePayment.isPending} wide
        title={`${kind === "customer" ? "Payment received from" : "Payment to"} ${statement.data?.name ?? ""}`}
        description={kind === "customer" ? "Posted to the ledger when you save. It lowers the customer's debt and creates no sales." : "Another person must approve this payment before it is posted."} submitLabel={kind === "customer" ? "Post" : "Record"}
        initial={{ date: setup.data?.today ?? "", invoice: "none" }}
        fields={[
          { name: "date", label: "Date", type: "date", required: true },
          { name: "amount", label: "Amount", type: "decimal", required: true, unit: setup.data?.currency ?? "" },
          { name: "account", label: kind === "customer" ? "Received into" : "Paid from", type: "select", required: true, options: (setup.data?.financial_accounts ?? []).filter((f) => f.is_active).map((f) => ({ value: f.id, label: f.name })) },
          { name: "reference", label: "Reference", placeholder: "Receipt, cheque or transfer number" },
          { name: "invoice", label: "Set against invoice", type: "select", required: true, options: invoiceOptions },
          { name: "allocated", label: "Amount set against that invoice", type: "decimal", show: (v) => v["invoice"] !== "none" && !!v["invoice"], hint: "Left empty, the whole payment is used" },
        ]}
        onSubmit={(v) => savePayment.mutate(v)} />
      <JournalDialog id={journal} onClose={() => setJournal(null)} />
    </div>
  );
}
