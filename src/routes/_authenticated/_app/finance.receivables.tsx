import { createFileRoute } from "@tanstack/react-router";

import { pageHead } from "@/lib/head";
import { PartyLedger } from "@/components/app/parties";

export const Route = createFileRoute("/_authenticated/_app/finance/receivables")({
  head: () => pageHead("Accounts Receivable", "What customers owe by age, with invoices, credit notes and payments."),
  component: Receivables,
});

function Receivables() {
  return <PartyLedger kind="customer" />;
}
