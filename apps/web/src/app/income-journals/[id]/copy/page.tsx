import AppShell from "../../../components/AppShell";
import EditIncomeJournal from "../../components/EditIncomeJournal";

export default async function Page({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;

  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">収入のコピー</h1>
      <EditIncomeJournal journalId={id} copy />
    </AppShell>
  );
}
