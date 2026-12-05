import AppShell from "../../../components/AppShell";
import EditJournalEntry from "../../components/EditJournalEntry";

export default async function Page({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;

  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">お買い物のコピー</h1>
      <EditJournalEntry journalId={id} copy />
    </AppShell>
  );
}
