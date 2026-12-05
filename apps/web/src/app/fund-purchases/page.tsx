import AppShell from "../components/AppShell";
import FundPurchaseForm from "./components/FundPurchaseForm";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">積立（投資信託・iDeCo）</h1>
      <FundPurchaseForm />
    </AppShell>
  );
}
