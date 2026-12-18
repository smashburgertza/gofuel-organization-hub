import { createFileRoute } from "@tanstack/react-router";

import { pageHead } from "@/lib/head";
import { PartyLedger } from "@/components/app/parties";

export const Route = createFileRoute("/_authenticated/_app/finance/payables")({
  head: () => pageHead("Accounts Payable", "What is owed to suppliers by age, with invoices, credit notes and approved payments."),
  component: Payables,
});

function Payables() {
  return <PartyLedger kind="supplier" />;
}
