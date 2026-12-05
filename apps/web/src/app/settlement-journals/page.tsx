import AppShell from "../components/AppShell";
import SettlementJournalForm from "./components/SettlementJournalForm";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">立替金の精算</h1>
      <SettlementJournalForm />
    </AppShell>
  );
}
