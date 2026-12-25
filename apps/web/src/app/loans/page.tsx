import AppShell from "../components/AppShell";
import LoansView from "./components/LoansView";

// ローンの返済（M54）。残り・これからの予定と、毎月の返済の登録
export default function Page() {
  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">ローンの返済</h1>
      <LoansView />
    </AppShell>
  );
}
