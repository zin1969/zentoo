import AppShell from "../components/AppShell";
import PendingOccurrences from "./components/PendingOccurrences";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">今月の決まった収支</h1>
      <PendingOccurrences />
    </AppShell>
  );
}
