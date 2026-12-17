import { CalendarDays } from "lucide-react";

import { monthLabel, recentMonths } from "@/lib/dates";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

export function MonthPicker({ value, onChange }: { value: string; onChange: (month: string) => void }) {
  const months = recentMonths(12);
  const options = months.includes(value) ? months : [value, ...months];
  return (
    <Select value={value} onValueChange={onChange}>
      <SelectTrigger className="h-9 w-[180px] bg-card text-[13px] font-medium" aria-label="Reporting month">
        <CalendarDays className="mr-1 size-4 shrink-0 text-muted-foreground" />
        <SelectValue />
      </SelectTrigger>
      <SelectContent>
        {options.map((m) => <SelectItem key={m} value={m}>{monthLabel(m)}</SelectItem>)}
      </SelectContent>
    </Select>
  );
}
