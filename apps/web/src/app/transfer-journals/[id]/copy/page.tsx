import AppShell from "../../../components/AppShell";
import EditTransferJournal from "../../components/EditTransferJournal";

export default async function Page({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;

  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">振替のコピー</h1>
      <EditTransferJournal journalId={id} copy />
    </AppShell>
  );
}
