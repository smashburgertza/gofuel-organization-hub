import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { Pencil, Plus } from "lucide-react";

import { useWorkspace } from "@/lib/workspace";
import { db, list, rpc } from "@/lib/ops";
import { pageHead } from "@/lib/head";
import { PageHeader, Panel, StatusPill } from "@/components/app/page";
import { DataTable, FormDialog, Loadable, useAct } from "@/components/app/ops";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/settings/products")({
  head: () => pageHead("Products", "Fuel products sold by the organization."),
  component: Products,
});

interface Product { id: string; code: string; name: string; unit: string; is_active: boolean }

function Products() {
  const ws = useWorkspace();
  const [editing, setEditing] = useState<Product | "new" | null>(null);
  const query = useQuery({
    queryKey: ["ops", "products-all", ws.org.id],
    queryFn: () => list<Product>(db.from("fuel_products").select("id, code, name, unit, is_active").eq("organization_id", ws.org.id).order("code")),
  });
  const save = useAct((v: Record<string, string>) => rpc("save_fuel_product", { _org: ws.org.id, _id: editing && editing !== "new" ? editing.id : null, _code: v["code"], _name: v["name"], _is_active: v["active"] === "yes" }), "Product saved", () => setEditing(null));
  const canConfigure = ws.can("inventory.configure");
  return (
    <div>
      <PageHeader section="Settings" title="Products" description="Fuel products are shared by every station of the organization. Tanks, nozzles and prices refer to them."
        actions={canConfigure ? <Button onClick={() => setEditing("new")}><Plus /> Add product</Button> : undefined} />
      <Panel>
        <Loadable query={query}>
          {(rows) => (
            <DataTable rows={rows} rowKey={(r) => r.id} empty="No products." minWidth={480}
              columns={[
                { header: "Code", cell: (r) => <span className="font-semibold">{r.code}</span> },
                { header: "Name", cell: (r) => r.name },
                { header: "Unit", cell: (r) => r.unit },
                { header: "Status", cell: (r) => <StatusPill tone={r.is_active ? "success" : "neutral"}>{r.is_active ? "Active" : "Inactive"}</StatusPill> },
                { header: "", align: "right", cell: (r) => (canConfigure ? <Button size="sm" variant="ghost" aria-label={`Edit ${r.code}`} onClick={() => setEditing(r)}><Pencil /></Button> : null) },
              ]} />
          )}
        </Loadable>
      </Panel>
      <FormDialog open={editing !== null} onOpenChange={(o) => !o && setEditing(null)} title={editing === "new" ? "Add product" : "Edit product"} description="An inactive product cannot be given to new tanks, nozzles or prices; its history is kept."
        pending={save.isPending} initial={editing && editing !== "new" ? { code: editing.code, name: editing.name, active: editing.is_active ? "yes" : "no" } : { active: "yes" }} onSubmit={(v) => save.mutate(v)}
        fields={[
          { name: "code", label: "Code", required: true, placeholder: "PMS" },
          { name: "name", label: "Name", required: true, placeholder: "Petrol" },
          { name: "active", label: "Status", type: "select", required: true, options: [{ value: "yes", label: "Active" }, { value: "no", label: "Inactive" }] },
        ]} />
    </div>
  );
}
