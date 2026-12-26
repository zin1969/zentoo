import AppShell from "../components/AppShell";
import DailyExpensesCalendar from "./components/DailyExpensesCalendar";

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

const MONTH_PATTERN = /^\d{4}-(0[1-9]|1[0-2])$/;

// 支出カレンダー（M46。前の名前は「日ごとの支出」）。?month=YYYY-MM で月を指定して開ける（無いか不正なら今月）
export default async function Page({ searchParams }: { searchParams: SearchParams }) {
  const { month } = await searchParams;
  const initialMonth = typeof month === "string" && MONTH_PATTERN.test(month) ? month : null;

  return (
    <AppShell>
      <h1 className="text-xl font-semibold text-foreground">支出カレンダー</h1>
      <DailyExpensesCalendar initialMonth={initialMonth} />
    </AppShell>
  );
}
