import { createFileRoute, Link } from "@tanstack/react-router";
import { CalendarClock } from "lucide-react";

import { findNavItem, PHASE_NAMES } from "@/lib/nav";
import { pageHead } from "@/lib/head";
import { PageHeader } from "@/components/app/page";
import { Button } from "@/components/ui/button";

export const Route = createFileRoute("/_authenticated/_app/planned/$section/$screen")({
  head: () => pageHead("Planned screen", "This GoFuel AI screen is on the roadmap and has not been built yet."),
  component: PlannedPage,
});

function PlannedPage() {
  const { section, screen } = Route.useParams();
  const found = findNavItem(section, screen);

  if (!found) {
    return (
      <div className="mx-auto max-w-xl rounded-xl border bg-card p-8 text-center">
        <h1 className="text-lg font-semibold">Screen not found</h1>
        <p className="mt-1 text-sm text-muted-foreground">This address does not match any GoFuel AI screen.</p>
        <Button asChild className="mt-4"><Link to="/dashboard">Back to dashboard</Link></Button>
      </div>
    );
  }

  const { item } = found;
  return (
    <div>
      <PageHeader section={found.section.title} title={item.title} description="This screen is part of the roadmap and is not built yet." />
      <div className="mx-auto mt-6 max-w-2xl rounded-xl border border-dashed bg-card p-8 text-center">
        <span className="mx-auto inline-flex size-12 items-center justify-center rounded-full bg-accent text-gold-deep">
          <CalendarClock className="size-6" />
        </span>
        <h2 className="mt-4 text-lg font-semibold">Not built yet</h2>
        <p className="mt-2 text-sm text-muted-foreground">
          <b className="text-foreground">{item.title}</b> is planned for{" "}
          <b className="text-foreground">Phase {item.phase} — {PHASE_NAMES[item.phase]}</b>. Nothing on this page is simulated: it will
          appear here once its data, permissions, validations and tests are complete.
        </p>
        <Button asChild variant="outline" className="mt-5"><Link to="/dashboard">Back to dashboard</Link></Button>
      </div>
    </div>
  );
}
