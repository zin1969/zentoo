import Link from "next/link";
import AppShell from "../components/AppShell";
import BudgetReportView from "./components/BudgetReportView";

export default function Page() {
  return (
    <AppShell width="wide">
      <div className="flex items-baseline justify-between">
        <h1 className="text-xl font-semibold text-foreground">予算</h1>
        <Link href="/budgets/settings" className="text-sm text-blue-600 underline dark:text-blue-400">
          予算の設定
        </Link>
      </div>
      <BudgetReportView />
    </AppShell>
  );
}
