import AppShell from "../components/AppShell";
import PayLaterBillsView from "./components/PayLaterBillsView";

// 請求書で払う後払い（M52）の、払う期日と額。払ったらここで登録する
export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">後払いの請求</h1>
      <PayLaterBillsView />
    </AppShell>
  );
}
