import AppShell from "../components/AppShell";
import BalanceShortfallWarning from "../components/BalanceShortfallWarning";
import AccountBalances from "./components/AccountBalances";

export default function Page() {
  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">残高</h1>
      {/* 引き落としで預金口座の残高が足りなくなるときだけ出る（M38） */}
      <BalanceShortfallWarning />
      <AccountBalances />
    </AppShell>
  );
}
