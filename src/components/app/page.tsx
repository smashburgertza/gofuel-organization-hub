import type { ReactNode } from "react";
import { Link } from "@tanstack/react-router";
import { ArrowDownRight, ArrowUpRight, ChevronRight, type LucideIcon } from "lucide-react";

import { cn } from "@/lib/utils";
import { Skeleton } from "@/components/ui/skeleton";

export function PageHeader({
  section, title, description, actions,
}: { section: string; title: string; description: string; actions?: ReactNode }) {
  return (
    <div className="mb-5 flex flex-col gap-3 md:flex-row md:items-end md:justify-between">
      <div className="min-w-0">
        <nav aria-label="Breadcrumb" className="mb-1 flex items-center gap-1 text-xs text-muted-foreground">
          <span>{section}</span>
          <ChevronRight className="size-3" />
          <span className="font-medium text-foreground">{title}</span>
        </nav>
        <h1 className="border-l-4 border-primary pl-3 text-2xl font-bold tracking-tight">{title}</h1>
        <p className="mt-1 pl-4 text-sm text-muted-foreground">{description}</p>
      </div>
      {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
    </div>
  );
}

export function Panel({ title, description, action, children, className }: {
  title?: string; description?: string; action?: ReactNode; children: ReactNode; className?: string;
}) {
  return (
    <section className={cn("rounded-xl border bg-card shadow-card", className)}>
      {(title || action) && (
        <header className="flex items-start justify-between gap-3 px-4 pt-4">
          <div className="min-w-0">
            {title && <h2 className="text-[15px] font-semibold leading-tight">{title}</h2>}
            {description && <p className="mt-0.5 text-xs text-muted-foreground">{description}</p>}
          </div>
          {action}
        </header>
      )}
      <div className="p-4">{children}</div>
    </section>
  );
}

/** Percentage change already calculated and rounded by the database. */
export function Trend({ value, invert = false }: { value: string | null; invert?: boolean }) {
  if (value === null) return <span className="text-xs text-muted-foreground">No earlier figure to compare</span>;
  const down = value.startsWith("-");
  const good = invert ? down : !down;
  const Icon = down ? ArrowDownRight : ArrowUpRight;
  return (
    <span className={cn("inline-flex items-center gap-0.5 text-xs font-semibold tabular-nums", good ? "text-success" : "text-destructive")}>
      <Icon className="size-3.5" />
      {down ? value.slice(1) : value}%
    </span>
  );
}

export function KpiCard({ label, value, icon: Icon, footer, to }: {
  label: string; value: string; icon: LucideIcon; footer?: ReactNode;
  to?: { type?: string; subtype?: string; section?: string; from?: string; to?: string };
}) {
  const body = (
    <>
      <div className="flex items-start justify-between gap-2">
        <span className="min-w-0 break-words text-xs font-medium text-muted-foreground">{label}</span>
        <span className="inline-flex size-7 shrink-0 items-center justify-center rounded-md bg-accent text-gold-deep">
          <Icon className="size-4" />
        </span>
      </div>
      <div className="mt-2 break-words text-lg font-bold tabular-nums tracking-tight sm:text-xl">{value}</div>
      <div className="mt-1 min-h-4">{footer}</div>
    </>
  );
  const cls = "block min-w-0 rounded-xl border bg-card p-3 shadow-card sm:p-4";
  if (!to) return <div className={cls}>{body}</div>;
  return (
    <Link
      to="/finance/general-ledger"
      search={to}
      className={cn(cls, "transition-colors hover:border-gold focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring")}
      aria-label={`${label}: ${value}. Open supporting ledger lines`}
    >
      {body}
    </Link>
  );
}

export function PendingCard({ label, icon: Icon, note }: { label: string; icon: LucideIcon; note: string }) {
  return (
    <div className="rounded-xl border border-dashed bg-card/60 p-4">
      <div className="flex items-center justify-between">
        <span className="text-xs font-medium text-muted-foreground">{label}</span>
        <Icon className="size-4 text-muted-foreground" />
      </div>
      <div className="mt-2 text-sm font-semibold text-muted-foreground">Not available yet</div>
      <div className="mt-1 text-xs text-muted-foreground">{note}</div>
    </div>
  );
}

export function KpiSkeleton({ count }: { count: number }) {
  return (
    <>
      {Array.from({ length: count }, (_, i) => <Skeleton key={i} className="h-[104px] rounded-xl" />)}
    </>
  );
}

export function EmptyState({ title, description, action }: { title: string; description: string; action?: ReactNode }) {
  return (
    <div className="flex flex-col items-center justify-center rounded-xl border border-dashed bg-card px-6 py-12 text-center">
      <h3 className="text-base font-semibold">{title}</h3>
      <p className="mt-1 max-w-md text-sm text-muted-foreground">{description}</p>
      {action && <div className="mt-4">{action}</div>}
    </div>
  );
}

export function ErrorState({ message, onRetry }: { message: string; onRetry: () => void }) {
  return (
    <div role="alert" className="rounded-xl border border-destructive/30 bg-card p-6 text-center">
      <h3 className="text-base font-semibold">This information could not be loaded</h3>
      <p className="mt-1 text-sm text-muted-foreground">{message}</p>
      <button onClick={onRetry} className="mt-4 rounded-md border bg-background px-3 py-1.5 text-sm font-medium hover:bg-secondary">
        Try again
      </button>
    </div>
  );
}

export function StatusPill({ tone, children }: { tone: "success" | "warning" | "neutral" | "danger" | "gold"; children: ReactNode }) {
  const tones = {
    success: "bg-success/10 text-success",
    warning: "bg-warning/10 text-warning",
    danger: "bg-destructive/10 text-destructive",
    neutral: "bg-secondary text-muted-foreground",
    gold: "bg-accent text-gold-deep",
  } as const;
  return <span className={cn("inline-flex items-center rounded-full px-2 py-0.5 text-xs font-semibold", tones[tone])}>{children}</span>;
}

export function errorMessage(error: unknown): string {
  if (error instanceof Error) return error.message;
  if (error && typeof error === "object" && "message" in error && typeof error.message === "string") return error.message;
  return "Something went wrong. Please try again.";
}
