import Link from "next/link";
import AppShell from "../../components/AppShell";
import RecurringEntrySettings from "../components/RecurringEntrySettings";

export default function Page() {
  return (
    <AppShell
      headerLeft={
        <Link
          href="/recurring-entries"
          className="text-sm text-black/60 underline hover:text-black dark:text-white/60 dark:hover:text-white"
        >
          ← 今月の決まった収支
        </Link>
      }
    >
      <h1 className="text-xl font-semibold text-foreground">決まった収支の設定</h1>
      <RecurringEntrySettings />
    </AppShell>
  );
}
