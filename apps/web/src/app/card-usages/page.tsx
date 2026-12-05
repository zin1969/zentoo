import AppShell from "../components/AppShell";
import CardUsageView from "./components/CardUsageView";

export default function Page() {
  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">カードの週ごとの使用額</h1>
      <CardUsageView />
    </AppShell>
  );
}
