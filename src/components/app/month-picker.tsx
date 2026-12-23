import { CalendarDays } from "lucide-react";

import { monthLabel, recentMonths } from "@/lib/dates";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";

export function MonthPicker({ value, onChange, months = recentMonths(12), label = "Reporting month" }: {
  value: string; onChange: (month: string) => void; months?: string[]; label?: string;
}) {
  const options = months.includes(value) ? months : [value, ...months];
  return (
    <Select value={value} onValueChange={onChange}>
      <SelectTrigger className="h-9 w-[180px] bg-card text-[13px] font-medium" aria-label={label}>
        <CalendarDays className="mr-1 size-4 shrink-0 text-muted-foreground" />
        <SelectValue />
      </SelectTrigger>
      <SelectContent>
        {options.map((m) => <SelectItem key={m} value={m}>{monthLabel(m)}</SelectItem>)}
      </SelectContent>
    </Select>
  );
}
