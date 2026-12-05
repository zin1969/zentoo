import AppShell from "../components/AppShell";
import IncomeJournalForm from "./components/IncomeJournalForm";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">収入登録</h1>
      <IncomeJournalForm />
    </AppShell>
  );
}
