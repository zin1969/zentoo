import AppShell from "../components/AppShell";
import TagReportView from "./components/TagReportView";

export default function Page() {
  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">タグの集計</h1>
      <TagReportView />
    </AppShell>
  );
}
