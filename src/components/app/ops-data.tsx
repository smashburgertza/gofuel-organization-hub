import { useQuery } from "@tanstack/react-query";

import { fuelOverviewQuery, type OverviewNozzle, type OverviewTank } from "@/lib/ops";
import { useWorkspace } from "@/lib/workspace";

/** Tanks and nozzles of the stations in the current filter, with lookups by id. */
export function useFuel() {
  const ws = useWorkspace();
  const query = useQuery(fuelOverviewQuery(ws.org.id, ws.entityId, ws.stationId));
  const tanks: OverviewTank[] = query.data?.tanks ?? [];
  const nozzles: OverviewNozzle[] = query.data?.nozzles ?? [];
  return {
    query, tanks, nozzles,
    tankName: (id: string | null | undefined) => { const t = tanks.find((x) => x.id === id); return t ? `${t.station_code} ${t.code}` : "—"; },
    nozzleName: (id: string | null | undefined) => { const n = nozzles.find((x) => x.id === id); return n ? `${n.station_code} ${n.pump_code}/${n.code}` : "—"; },
    tankOptions: (stationId?: string | null) => tanks.filter((t) => !stationId || t.station_id === stationId).map((t) => ({ value: t.id, label: `${t.station_code} ${t.code} — ${t.product_name}` })),
    nozzleOptions: (stationId?: string | null) => nozzles.filter((n) => !stationId || n.station_id === stationId).map((n) => ({ value: n.id, label: `${n.station_code} ${n.pump_code}/${n.code} — ${n.product_name}` })),
  };
}
