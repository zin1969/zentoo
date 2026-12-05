import AppShell from "../components/AppShell";
import TransferJournalForm from "./components/TransferJournalForm";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">振替（引き出し・チャージ）</h1>
      <TransferJournalForm />
    </AppShell>
  );
}
