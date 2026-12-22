import { createFileRoute, Link } from "@tanstack/react-router";
import { BarChart3, Fuel, Landmark, ShieldCheck } from "lucide-react";

import { Brand } from "@/components/app/brand";
import { Button } from "@/components/ui/button";

const TITLE = "GoFuel AI — Africa's intelligent fuel retail operating system";
const DESCRIPTION = "Every litre. Every shilling. Every station. Station operations, wet-stock, double-entry accounting and financial control for petrol station businesses.";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: TITLE },
      { name: "description", content: DESCRIPTION },
      { property: "og:title", content: TITLE },
      { property: "og:description", content: DESCRIPTION },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary" },
    ],
  }),
  component: Landing,
});

const PILLARS = [
  { icon: Fuel, title: "Station operations", text: "Stations, registered companies and teams organised in one place, ready for shifts, meters and tanks." },
  { icon: Landmark, title: "A real ledger", text: "Balanced double-entry journals per registered company, with every figure traceable to its source." },
  { icon: BarChart3, title: "Owner visibility", text: "Revenue, profit, cash, stock value and debts across all stations, calculated from the ledger." },
  { icon: ShieldCheck, title: "Control by design", text: "Role-based access by organization, registered company and station, with an append-only audit trail." },
];

function Landing() {
  return (
    <div className="min-h-screen bg-ink text-white">
      <header className="mx-auto flex max-w-6xl items-center justify-between px-5 py-5">
        <Brand />
        <nav className="flex items-center gap-2">
          <Button asChild variant="ghost" className="text-white hover:bg-white/10 hover:text-white"><Link to="/auth">Sign in</Link></Button>
          <Button asChild><Link to="/auth" search={{ mode: "signup" }}>Create account</Link></Button>
        </nav>
      </header>

      <main className="mx-auto max-w-6xl px-5 pb-20 pt-12 md:pt-20">
        <p className="text-sm font-semibold uppercase tracking-widest text-primary">Africa's intelligent fuel retail operating system</p>
        <h1 className="mt-4 max-w-3xl text-4xl font-bold leading-[1.08] tracking-tight md:text-6xl">
          Every litre. Every shilling. <span className="text-primary">Every station.</span>
        </h1>
        <p className="mt-5 max-w-2xl text-base text-white/70 md:text-lg">
          GoFuel AI gives petrol station owners complete visibility and financial control — from one station to a network of registered companies and branches.
        </p>
        <div className="mt-8 flex flex-wrap gap-3">
          <Button asChild size="lg"><Link to="/auth" search={{ mode: "signup" }}>Start with your organization</Link></Button>
          <Button asChild size="lg" variant="outline" className="border-white/25 bg-transparent text-white hover:bg-white/10 hover:text-white">
            <Link to="/dashboard">Open the app</Link>
          </Button>
        </div>

        <ul className="mt-16 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {PILLARS.map((p) => (
            <li key={p.title} className="rounded-xl border border-white/10 bg-ink-soft p-5">
              <span className="inline-flex size-9 items-center justify-center rounded-lg bg-primary text-primary-foreground"><p.icon className="size-5" /></span>
              <h2 className="mt-4 text-base font-semibold">{p.title}</h2>
              <p className="mt-1.5 text-sm text-white/65">{p.text}</p>
            </li>
          ))}
        </ul>
      </main>
    </div>
  );
}
