import { useState } from "react";
import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";

import { supabase } from "@/integrations/supabase/client";
import { Loadable, ShiftStatus, stationScope } from "@/components/app/ops";
import { EmptyState, Panel } from "@/components/app/page";
import { Button } from "@/components/ui/button";
import { formatDate } from "@/lib/format";
import { useWorkspace } from "@/lib/workspace";

const PAGE_SIZE = 50;

export function ShiftCrewReview({ from, to, memberId }: { from: string; to: string; memberId?: string }) {
  const ws = useWorkspace();
  const ids = stationScope(ws);
  const [page, setPage] = useState(1);
  const query = useQuery({
    queryKey: ["ops", "shift-crew", ws.org.id, ids, from, to, memberId, page],
    enabled: ids.length > 0,
    queryFn: async () => {
      let request = supabase.from("shift_assignments")
        .select("id, shift_id, station_id, member_id, person_name, duty, shifts!inner(name, business_date, status)", { count: "exact" })
        .eq("organization_id", ws.org.id).in("station_id", ids)
        .gte("shifts.business_date", from).lte("shifts.business_date", to);
      if (memberId) request = request.eq("member_id", memberId);
      const { data, count, error } = await request
        .order("shifts(business_date)", { ascending: false }).order("id")
        .range((page - 1) * PAGE_SIZE, page * PAGE_SIZE - 1);
      if (error) throw error;
      return { rows: data ?? [], count };
    },
  });

  if (ids.length === 0) return <EmptyState title="No stations in this scope" description="Choose a company or station with shift records you can view." />;
  return (
    <Panel title="Recorded shift crew" description="Names and duties come from shift assignments. An assignment does not establish hours worked or confirm attendance.">
      {memberId && (
        <div className="mb-4 flex flex-wrap items-center gap-3 text-sm">
          <p>Showing assignments linked to the selected team account.</p>
          <Link to="/operations/shifts" search={{ view: "crew", from, to }} className="font-semibold text-gold-deep hover:underline">Show all recorded crew</Link>
        </div>
      )}
      <Loadable query={query}>
        {({ rows, count }) => (
          <div className="space-y-4">
            {rows.length === 0 ? <p className="text-sm text-muted-foreground">No shift assignments found for this date range and scope.</p> : (
              <ul className="grid gap-3 lg:grid-cols-2">
                {rows.map((row) => (
                  <li key={row.id} className="space-y-1 rounded-lg border p-3 text-sm">
                    <p className="font-semibold [overflow-wrap:anywhere]">{row.person_name}</p>
                    <p className="text-xs text-muted-foreground"><span className="capitalize">{row.duty}</span>{!row.member_id && " · Name recorded without a linked account"}</p>
                    <p>{ws.stations.find((station) => station.id === row.station_id)?.name ?? "Station"} · {formatDate(row.shifts.business_date)}</p>
                    <div className="flex flex-wrap items-center gap-2">
                      <Link to="/operations/shifts/$shiftId" params={{ shiftId: row.shift_id }}
                        className="inline-flex min-h-10 items-center font-semibold text-gold-deep underline-offset-4 hover:underline">{row.shifts.name}</Link>
                      <ShiftStatus status={row.shifts.status} />
                    </div>
                  </li>
                ))}
              </ul>
            )}
            {(page > 1 || (count !== null && count > PAGE_SIZE)) && (
              <nav className="flex flex-wrap items-center gap-2" aria-label="Shift crew pages">
                <Button type="button" variant="outline" disabled={page === 1} onClick={() => setPage((current) => current - 1)}>Previous</Button>
                <span className="text-sm">Page {page}</span>
                <Button type="button" variant="outline" disabled={count === null || page * PAGE_SIZE >= count} onClick={() => setPage((current) => current + 1)}>Next</Button>
              </nav>
            )}
          </div>
        )}
      </Loadable>
    </Panel>
  );
}
