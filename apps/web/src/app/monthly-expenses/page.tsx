import AppShell from "../components/AppShell";
import MonthlyExpenses from "./components/MonthlyExpenses";

export default function Page() {
  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">月次の収支</h1>
      <MonthlyExpenses />
    </AppShell>
  );
}
