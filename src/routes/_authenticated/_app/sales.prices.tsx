import { useState } from "react";
import { createFileRoute, Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { db, list, nowLocal, rpc, toIso } from "@/lib/ops";
import { formatAmount, formatDate, formatDateTime } from "@/lib/format";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, Notice, stationScope, useAct, usePeople, useStation } from "@/components/app/ops";
import { Button } from "@/components/ui/button";
import { RegulatoryReview } from "@/components/app/regulatory-review";
import type { RegulatoryCap } from "@/lib/regulatory-review";

export const Route = createFileRoute("/_authenticated/_app/sales/prices")({
  validateSearch: (search: Record<string, unknown>): { view?: "regulatory" } =>
    search["view"] === "regulatory" ? { view: "regulatory" } : {},
  head: () => pageHead("Fuel Prices", "Selling prices per station and product with their effective dates, and recorded regulatory price caps."),
  component: Prices,
});

interface Price { id: string; station_id: string; product_id: string; price_per_litre: string; effective_from: string; effective_to: string | null; reason: string; source_reference: string | null; compliance_status: string; created_by: string | null }

function Prices() {
  const ws = useWorkspace();
  const regulatory = Route.useSearch().view === "regulatory";
  const station = useStation();
  const who = usePeople();
  const ids = stationScope(ws);
  const [dialog, setDialog] = useState<"price" | "cap" | null>(null);
  const products = useQuery({
    queryKey: ["ops", "price-products", ws.org.id],
    queryFn: () => list<{ id: string; code: string; name: string; is_active: boolean }>(db.from("fuel_products").select("id, code, name, is_active").eq("organization_id", ws.org.id).order("code")),
  });
  const prices = useQuery({
    queryKey: ["ops", "prices", ids], enabled: ids.length > 0 && !regulatory,
    queryFn: () => list<Price>(db.from("fuel_prices").select("id, station_id, product_id, price_per_litre::text, effective_from, effective_to, reason, source_reference, compliance_status, created_by").in("station_id", ids).order("effective_from", { ascending: false }).limit(300)),
  });
  const caps = useQuery({
    queryKey: ["ops", "caps", ws.org.id], enabled: !regulatory,
    queryFn: () => list<RegulatoryCap>(db.from("regulatory_price_schedules").select("id, product_id, region, cap_price::text, effective_from, effective_to, source_reference").eq("organization_id", ws.org.id).order("effective_from", { ascending: false }).limit(100)),
  });
  const setPrice = useAct((v: Record<string, string>) => rpc("set_fuel_price", { _station: station!.id, _product: v["product"], _price: v["price"], _effective_from: toIso(v["at"] ?? ""), _reason: v["reason"], _source_reference: v["source"] || null }), "Price recorded", () => setDialog(null));
  const saveCap = useAct((v: Record<string, string>) => rpc("save_regulatory_price", { _org: ws.org.id, _product: v["product"], _region: v["region"] || null, _cap: v["cap"], _from: v["from"], _to: v["to"] || null, _source_reference: v["source"] }), "Price cap recorded", () => setDialog(null));
  const product = (id: string) => products.data?.find((p) => p.id === id)?.code ?? "—";
  const stationCode = (id: string) => ws.stations.find((s) => s.id === id)?.code ?? "—";
  const productOptions = (products.data ?? []).filter((p) => p.is_active).map((p) => ({ value: p.id, label: `${p.code} — ${p.name}` }));
  const canPrice = !!station && ws.can("sales.configure", { entityId: station.legal_entity_id, stationId: station.id });

  return (
    <div>
      <PageHeader section={regulatory ? "Compliance" : "Sales"} title={regulatory ? "Regulatory Records and Expiry Review" : "Fuel Prices"}
        description={regulatory ? "Review the dates and source references on your organization’s recorded price caps." : "Each price applies from its effective time until the next one. Sales are valued at the price in effect when the litres were dispensed."}
        actions={<>
          <Button asChild variant="outline"><Link to="/sales/prices" search={regulatory ? {} : { view: "regulatory" }}>
            {regulatory ? "Fuel prices" : "Regulatory review"}
          </Link></Button>
          {ws.can("sales.configure") && <Button variant="outline" onClick={() => setDialog("cap")}><Plus /> Regulatory cap</Button>}
          {!regulatory && canPrice && <Button onClick={() => setDialog("price")}><Plus /> New price</Button>}
        </>} />
      <div className="space-y-4">
        <Notice tone="warning">GoFuel AI does not fetch EWURA prices and never activates a price by itself. A cap shown here was typed in by your organization from the published schedule and is marked as entered manually. A price is checked against a cap only when one is recorded for its product, region and date; otherwise its compliance is shown as not verified.</Notice>
        {regulatory ? <RegulatoryReview key={ws.org.id} productName={product} /> : <>
        {!station && <Notice>Choose one station in the top bar to set a price.</Notice>}
        <Panel title="Station prices" description="A price cannot overlap or be backdated before an existing one. A price change during an open shift needs a meter checkpoint on each nozzle of the product.">
          <Loadable query={prices}>
            {(rows) => (
              <DataTable rows={rows} rowKey={(r) => r.id} empty="No prices set. A shift cannot open until every product on its nozzles has a price." minWidth={920}
                columns={[
                  { header: "Station", cell: (r) => stationCode(r.station_id) },
                  { header: "Product", cell: (r) => <span className="font-medium">{product(r.product_id)}</span> },
                  { header: `Price per litre (${ws.org.currency})`, align: "right", cell: (r) => formatAmount(r.price_per_litre) },
                  { header: "From", cell: (r) => formatDateTime(r.effective_from, ws.org.timezone) },
                  { header: "Until", cell: (r) => (r.effective_to ? formatDateTime(r.effective_to, ws.org.timezone) : <StatusPill tone="gold">Current or upcoming</StatusPill>) },
                  { header: "Compliance", cell: (r) => (r.compliance_status === "within_recorded_cap" ? <StatusPill tone="neutral">Within the recorded cap</StatusPill> : <StatusPill tone="warning">Not verified</StatusPill>) },
                  { header: "Reason", cell: (r) => <>{r.reason}<div className="text-xs text-muted-foreground">{r.source_reference ? `${r.source_reference} · ` : ""}by {who(r.created_by)}</div></> },
                ]} />
            )}
          </Loadable>
        </Panel>
        <Panel title="Regulatory price caps entered by your organization" description="Entered manually, not independently verified.">
          <Loadable query={caps}>
            {(rows) => (
              <DataTable rows={rows} rowKey={(r) => r.id} empty="No regulatory caps recorded. Prices are shown as not verified." minWidth={640}
                columns={[
                  { header: "Product", cell: (r) => product(r.product_id) },
                  { header: "Region", cell: (r) => r.region ?? "All regions" },
                  { header: `Cap (${ws.org.currency})`, align: "right", cell: (r) => formatAmount(r.cap_price) },
                  { header: "From", cell: (r) => formatDate(r.effective_from) },
                  { header: "Until", cell: (r) => (r.effective_to ? formatDate(r.effective_to) : "Open") },
                  { header: "Published source", cell: (r) => r.source_reference },
                ]} />
            )}
          </Loadable>
        </Panel>
        </>}
      </div>
      <FormDialog open={dialog === "price"} onOpenChange={(o) => !o && setDialog(null)} title={`New price at ${station?.code ?? ""}`} description="The current price ends when this one starts." pending={setPrice.isPending} submitLabel="Record price"
        initial={{ at: nowLocal(), product: productOptions[0]?.value ?? "" }} onSubmit={(v) => setPrice.mutate(v)}
        fields={[
          { name: "product", label: "Product", type: "select", required: true, options: productOptions },
          { name: "price", label: "Price per litre", unit: ws.org.currency, type: "decimal", required: true },
          { name: "at", label: "Takes effect", type: "datetime", required: true },
          { name: "reason", label: "Reason", required: true },
          { name: "source", label: "Source reference", hint: "For example the published price schedule this follows." },
        ]} />
      <FormDialog open={dialog === "cap"} onOpenChange={(o) => !o && setDialog(null)} title="Record a regulatory price cap" description="Type the cap exactly as published and give its source. It is stored as entered manually." pending={saveCap.isPending} submitLabel="Record cap"
        initial={{ product: productOptions[0]?.value ?? "" }} onSubmit={(v) => saveCap.mutate(v)}
        fields={[
          { name: "product", label: "Product", type: "select", required: true, options: productOptions },
          { name: "region", label: "Region", hint: "Leave empty to apply to every region." },
          { name: "cap", label: "Cap price per litre", unit: ws.org.currency, type: "decimal", required: true },
          { name: "from", label: "Effective from", type: "date", required: true },
          { name: "to", label: "Effective through", type: "date", hint: "Include the last day the published cap applies. Leave blank if no end date is given." },
          { name: "source", label: "Published source", required: true },
        ]} />
    </div>
  );
}
