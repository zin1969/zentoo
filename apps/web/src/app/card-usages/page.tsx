import AppShell from "../components/AppShell";
import CardInstallmentsSection from "./components/CardInstallmentsSection";
import CardRevolvingsSection from "./components/CardRevolvingsSection";
import CardUsageView from "./components/CardUsageView";

export default function Page() {
  return (
    <AppShell width="wide">
      <h1 className="text-xl font-semibold text-foreground">カードの週ごとの使用額</h1>
      <CardUsageView />
      <div className="h-px bg-black/10 dark:bg-white/10" />
      <CardInstallmentsSection />
      <div className="h-px bg-black/10 dark:bg-white/10" />
      <CardRevolvingsSection />
    </AppShell>
  );
}
