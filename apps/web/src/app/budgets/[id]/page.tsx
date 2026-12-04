import Link from "next/link";
import HomeLink from "../../components/HomeLink";
import LogoutButton from "../../components/LogoutButton";
import BudgetPeriodsView from "../components/BudgetPeriodsView";

export default async function Page({
  params,
  searchParams
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ year?: string }>;
}) {
  const { id } = await params;
  const { year } = await searchParams;
  const initialYear = year && /^\d{4}$/.test(year) ? Number(year) : undefined;

  return (
    <main className="mx-auto flex min-h-screen w-full max-w-md flex-col gap-6 px-4 py-10">
      <div className="flex items-center justify-between">
        <HomeLink />
        <LogoutButton />
      </div>
      <div className="flex items-baseline justify-between">
        <h1 className="text-xl font-semibold text-foreground">予算の推移</h1>
        <Link href="/budgets" className="text-sm text-blue-600 underline dark:text-blue-400">
          予算に戻る
        </Link>
      </div>
      <BudgetPeriodsView budgetId={id} initialYear={initialYear} />
    </main>
  );
}
