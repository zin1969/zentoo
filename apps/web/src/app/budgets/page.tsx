import Link from "next/link";
import AppShell from "../components/AppShell";
import UncategorizedReminder from "../components/UncategorizedReminder";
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
      {/* かんたん入力（M56）の未分類の支出は、科目を直すまでほかの科目の予算に入らない */}
      <UncategorizedReminder note="科目を選ぶまで、ほかの科目の予算には入りません。" />
      <BudgetReportView />
    </AppShell>
  );
}
