import { useQuery } from "@tanstack/react-query";

import { DECIMAL, rpc, type OverviewTank } from "@/lib/ops";
import { formatQuantity } from "@/lib/format";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

/** One physical tank reading: a dip height converted by the database through the approved chart, or a direct volume where the tank is set up for it. */
export function TankInput({ tank, value, onChange }: { tank: OverviewTank; value: string; onChange: (v: string) => void }) {
  const dip = tank.measurement_method === "manual_dip";
  const valid = DECIMAL.test(value.trim());
  const volume = useQuery({
    queryKey: ["ops", "dip", tank.id, value.trim()], enabled: dip && valid, retry: false, staleTime: 60_000,
    queryFn: () => rpc<string>("tank_dip_volume", { _tank: tank.id, _height_mm: value.trim() }),
  });
  return (
    <div className="space-y-1">
      <Label htmlFor={`t-${tank.id}`}>Tank {tank.code} — {tank.product_name} ({dip ? "dip height in mm" : "volume in litres"})</Label>
      <Input id={`t-${tank.id}`} className="h-14 text-xl font-bold tabular-nums" inputMode="decimal" value={value} onChange={(e) => onChange(e.target.value)} autoComplete="off" />
      <p className="text-xs text-muted-foreground">
        Book stock {formatQuantity(tank.book_litres)} L.{" "}
        {dip && valid && volume.isSuccess && <>Chart version {tank.chart?.version}: <b className="text-foreground">{formatQuantity(volume.data)} L</b>.</>}
        {dip && valid && volume.isError && <span className="font-medium text-destructive">{volume.error.message}</span>}
        {dip && !tank.chart && <span className="font-medium text-destructive">This tank has no approved calibration chart.</span>}
      </p>
    </div>
  );
}
