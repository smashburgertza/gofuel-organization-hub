import { Fuel } from "lucide-react";
import { cn } from "@/lib/utils";

export function BrandMark({ className }: { className?: string }) {
  return (
    <span className={cn("inline-flex size-8 shrink-0 items-center justify-center rounded-lg bg-primary text-primary-foreground", className)}>
      <Fuel className="size-[18px]" strokeWidth={2.4} />
    </span>
  );
}

export function Brand({ collapsed = false, tone = "dark" }: { collapsed?: boolean; tone?: "dark" | "light" }) {
  return (
    <span className="flex items-center gap-2.5">
      <BrandMark />
      {!collapsed && (
        <span className={cn("text-[17px] font-bold tracking-tight", tone === "dark" ? "text-white" : "text-foreground")}>
          GoFuel <span className="text-primary">AI</span>
        </span>
      )}
    </span>
  );
}
