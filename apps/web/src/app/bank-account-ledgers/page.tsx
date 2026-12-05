import AppShell from "../components/AppShell";
import BankAccountLedgerView from "./components/BankAccountLedgerView";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">通帳</h1>
      <BankAccountLedgerView />
    </AppShell>
  );
}
