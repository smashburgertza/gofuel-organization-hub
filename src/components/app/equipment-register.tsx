import { useState, type ReactNode } from "react";
import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { Loadable, stationScope } from "@/components/app/ops";
import { Panel, StatusPill } from "@/components/app/page";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { supabase } from "@/integrations/supabase/client";
import { tankCalibrationReview } from "@/lib/equipment-review";
import { formatQuantity } from "@/lib/format";
import { fuelOverviewQuery } from "@/lib/ops";
import { useWorkspace } from "@/lib/workspace";

type AssetKind = "Pump" | "Nozzle" | "Tank";
interface Asset {
  id: string;
  kind: AssetKind;
  code: string;
  station: string;
  status: string;
  detail: string;
  identifier: string | null;
  review?: string | null;
  action?: ReactNode;
}

const linkClass = "inline-flex min-h-10 items-center text-sm font-semibold text-gold-deep underline-offset-4 hover:underline";

export function EquipmentRegister() {
  const ws = useWorkspace();
  const ids = stationScope(ws);
  const canView = ["operations.view", "inventory.view", "pumps.view"].some(ws.canAnywhere);
  const [search, setSearch] = useState("");
  const [kind, setKind] = useState("all");
  const [reviewOnly, setReviewOnly] = useState(false);
  const query = useQuery({
    queryKey: ["ops", "equipment-register", ws.org.id, ws.entityId, ws.stationId, ids],
    enabled: canView && ids.length > 0,
    queryFn: async () => {
      const [fuel, pumps] = await Promise.all([
        fuelOverviewQuery(ws.org.id, ws.entityId, ws.stationId).queryFn(),
        supabase.from("pumps").select("id, station_id, code, name, make_model, serial_number, status")
          .eq("organization_id", ws.org.id).in("station_id", ids).order("code").order("id"),
      ]);
      if (pumps.error) throw pumps.error;
      return { fuel, pumps: pumps.data ?? [] };
    },
  });

  if (!canView) return <p className="text-sm text-muted-foreground">Equipment records are unavailable for your role.</p>;
  if (ids.length === 0) return <p className="text-sm text-muted-foreground">No stations in the selected scope.</p>;
  const stationName = (stationId: string) => ws.stations.find((station) => station.id === stationId)?.name ?? "Station";
  return (
    <Panel title="Equipment register" description="Existing pumps, nozzles and tanks in the selected company and station scope.">
      <Loadable query={query}>
        {({ fuel, pumps }) => {
          const assets: Asset[] = [
            ...pumps.map((pump): Asset => ({
              id: pump.id, kind: "Pump", code: pump.code, station: stationName(pump.station_id), status: pump.status,
              detail: [pump.name, pump.make_model].filter(Boolean).join(" · "), identifier: pump.serial_number,
            })),
            ...fuel.nozzles.map((nozzle): Asset => ({
              id: nozzle.id, kind: "Nozzle", code: `${nozzle.pump_code}/${nozzle.code}`, station: stationName(nozzle.station_id), status: nozzle.status,
              detail: nozzle.product_name, identifier: nozzle.meter_identifier,
              action: <Link to="/pumps/meter-history" search={{ view: "maintenance", nozzle: nozzle.id }} className={linkClass}>Review meter maintenance</Link>,
            })),
            ...fuel.tanks.map((tank): Asset => ({
              id: tank.id, kind: "Tank", code: tank.code, station: tank.station_name, status: tank.status,
              detail: [tank.name, tank.product_name, `${formatQuantity(tank.capacity_litres)} L capacity`,
                tank.chart ? `Approved chart v${tank.chart.version}` : null].filter(Boolean).join(" · "),
              identifier: null, review: tankCalibrationReview(tank),
              ...(tank.measurement_method === "manual_dip" ? {
                action: <Link to="/inventory/calibration" search={{ tank: tank.id }} className={linkClass}>Review calibration charts</Link>,
              } : {}),
            })),
          ];
          const term = search.trim().toLowerCase();
          const rows = assets.filter((asset) => (kind === "all" || asset.kind === kind) &&
            (!reviewOnly || !!asset.review) && [asset.code, asset.station, asset.detail, asset.identifier]
              .some((value) => value?.toLowerCase().includes(term)));
          return (
            <div className="space-y-3">
              <div className="flex flex-wrap items-end gap-3">
                <div className="w-full space-y-1 sm:max-w-sm">
                  <Label htmlFor="asset-search">Find equipment</Label>
                  <Input id="asset-search" type="search" placeholder="Code, station, model or identifier" value={search} onChange={(event) => setSearch(event.target.value)} />
                </div>
                <div className="space-y-1">
                  <Label htmlFor="asset-kind">Equipment type</Label>
                  <Select value={kind} onValueChange={setKind}>
                    <SelectTrigger id="asset-kind" className="min-w-40"><SelectValue /></SelectTrigger>
                    <SelectContent>
                      <SelectItem value="all">All equipment</SelectItem>
                      {(["Pump", "Nozzle", "Tank"] as const).map((value) => <SelectItem key={value} value={value}>{value}</SelectItem>)}
                    </SelectContent>
                  </Select>
                </div>
                <label className="flex min-h-10 items-center gap-2 text-sm">
                  <input type="checkbox" checked={reviewOnly} onChange={(event) => setReviewOnly(event.target.checked)} />
                  Tanks needing chart review
                </label>
              </div>
              <p role="status" className="text-xs text-muted-foreground">Showing {rows.length} of {assets.length} loaded records</p>
              {rows.length === 0 ? <p className="text-sm text-muted-foreground">{assets.length ? "No equipment matches these filters." : "No equipment recorded in this scope."}</p> : (
                <ul className="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
                  {rows.map((asset) => (
                    <li key={`${asset.kind}-${asset.id}`} className="min-w-0 space-y-1 rounded-lg border p-3 text-sm">
                      <div className="flex flex-wrap items-start justify-between gap-2">
                        <h3 className="font-semibold [overflow-wrap:anywhere]">{asset.kind} {asset.code}</h3>
                        <StatusPill tone={asset.status === "active" ? "success" : "neutral"}>{asset.status === "active" ? "Active" : "Inactive"}</StatusPill>
                      </div>
                      <p className="text-xs text-muted-foreground">{asset.station}</p>
                      {asset.detail && <p className="[overflow-wrap:anywhere]">{asset.detail}</p>}
                      {asset.identifier && <p className="text-xs text-muted-foreground [overflow-wrap:anywhere]">{asset.kind === "Pump" ? "Serial" : "Meter"} · {asset.identifier}</p>}
                      {asset.review && <StatusPill tone="warning">{asset.review}</StatusPill>}
                      {asset.action && <div>{asset.action}</div>}
                    </li>
                  ))}
                </ul>
              )}
            </div>
          );
        }}
      </Loadable>
    </Panel>
  );
}
