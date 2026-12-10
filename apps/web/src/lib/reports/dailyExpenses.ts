import { apiFetch } from "@/lib/api/apiFetch";

export type DailyExpense = {
  date: string;
  // ふだんの支出（決まった収支から登録していない仕訳）
  spent: number;
  // 決まった支払い（決まった収支から登録した仕訳。家賃・サブスクなど）
  recurring: number;
};

export type DailyExpenses = {
  month: string;
  today: string;
  total_spent: number;
  total_recurring: number;
  // ふだんの支出の 1 日の平均。先の月は null
  average_spent: number | null;
  // 月のすべての日（支出の無い日は 0）
  days: DailyExpense[];
};

// 月の日ごとの支出（M46）。month は YYYY-MM。省略すると、Rails が今月（日本時間）で計算する
export async function getDailyExpenses(month?: string) {
  const query = month ? `?${new URLSearchParams({ month })}` : "";

  return apiFetch<DailyExpenses>(`/daily-expenses${query}`);
}
