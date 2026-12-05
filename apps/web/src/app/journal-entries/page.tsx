import AppShell from "../components/AppShell";
import JournalEntryForm from "./components/JournalEntryForm";

export default function Page() {
  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">お買い物登録</h1>
      <JournalEntryForm />
    </AppShell>
  );
}
