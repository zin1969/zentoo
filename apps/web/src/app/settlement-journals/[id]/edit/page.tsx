import AppShell from "../../../components/AppShell";
import EditSettlementJournal from "../../components/EditSettlementJournal";

export default async function Page({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;

  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">精算の修正</h1>
      <EditSettlementJournal journalId={id} />
    </AppShell>
  );
}
