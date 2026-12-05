import Link from "next/link";
import AppShell from "../../components/AppShell";
import BudgetSettings from "../components/BudgetSettings";

export default function Page() {
  return (
    <AppShell>
      <div className="flex items-baseline justify-between">
        <h1 className="text-xl font-semibold text-foreground">予算の設定</h1>
        <Link href="/budgets" className="text-sm text-blue-600 underline dark:text-blue-400">
          予算を見る
        </Link>
      </div>
      <BudgetSettings />
    </AppShell>
  );
}
