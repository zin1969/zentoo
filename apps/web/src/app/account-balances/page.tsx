import AppShell from "../components/AppShell";
import AccountBalances from "./components/AccountBalances";

export default function Page() {
  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">残高</h1>
      <AccountBalances />
    </AppShell>
  );
}
