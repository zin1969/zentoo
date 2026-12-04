import { apiFetch } from "@/lib/api/apiFetch";

// 対象: 1 = 費用科目（子科目も含む）、2 = タグ
export const TARGET_EXPENSE_ACCOUNT = 1;
export const TARGET_TAG = 2;

// 周期: 1 = 週（月曜〜日曜）、2 = 月、3 = 年（1 月〜12 月）
export const PERIOD_WEEK = 1;
export const PERIOD_MONTH = 2;
export const PERIOD_YEAR = 3;

export const PERIODS = [
  { value: PERIOD_WEEK, label: "週", current: "今週" },
  { value: PERIOD_MONTH, label: "月", current: "今月" },
  { value: PERIOD_YEAR, label: "年", current: "今年" }
] as const;

export type Budget = {
  id: number;
  name: string;
  target_type: number;
  expense_account_id: number | null;
  tag_id: number | null;
  // 対象の科目かタグの名前
  target_name: string | null;
  period_type: number;
  // 今日に効いている額
  amount: number;
  // 1〜12 月で月ごとに決めた額（月の予算だけ）。毎月同じ額なら null
  monthly_amounts: number[] | null;
  // 開始日（期間の初日）。これより前の期間は累計・推移に数えない
  start_date: string;
  // 科目の予算から外すタグ
  excluded_tags: { id: number; name: string }[];
};

export type BudgetInput = {
  name: string;
  target_type: number;
  expense_account_id: number | null;
  tag_id: number | null;
  period_type: number;
  amount: number;
  monthly_amounts: number[] | null;
  excluded_tag_ids: number[];
  // 期間の初日にそろえて保存される
  start_date: string;
  // 変更での額の変え方。current = 今の期間から（過去は前の額のまま）、start = 最初の期間から（間違いを直すとき）
  amount_apply_from?: AmountApplyFrom;
};

export type AmountApplyFrom = "current" | "start";

// その年の初めから、表示している期間までの、終わった期間の差異の累計
export type BudgetCumulative = {
  from: string | null;
  to: string | null;
  period_count: number;
  budget_amount: number;
  used_amount: number;
  // 予算 − 使った額（プラスは余り、マイナスは使いすぎ）
  difference: number;
};

export type BudgetReportItem = Budget & {
  period_start: string;
  period_end: string;
  // その期間の予算額（月ごとに決めた額なら、その月の額）
  budget_amount: number;
  used_amount: number;
  remaining_amount: number;
  // 年の予算は null
  cumulative: BudgetCumulative | null;
};

export type BudgetPeriod = {
  period_start: string;
  period_end: string;
  budget_amount: number;
  used_amount: number;
  difference: number;
  // false は途中の期間で、累計に入れない
  finished: boolean;
  // その年の最初の期間から、この期間までの差異の累計。途中の期間と年の予算は null
  cumulative_difference: number | null;
};

export type BudgetPeriods = {
  budget: Budget;
  // 年の予算は null（開始の年から今年までの年を並べる）
  year: number | null;
  periods: BudgetPeriod[];
};

export type BudgetReport = {
  date: string;
  budgets: BudgetReportItem[];
};

export async function getBudgets() {
  return apiFetch<Budget[]>("/budgets");
}

export async function createBudget(input: BudgetInput) {
  return apiFetch<{ id: number }>("/budgets", { method: "POST", body: input });
}

export async function updateBudget(id: number, input: BudgetInput) {
  return apiFetch<{ id: number }>(`/budgets/${id}`, { method: "PUT", body: input });
}

export async function deleteBudget(id: number) {
  await apiFetch<null>(`/budgets/${id}`, { method: "DELETE" });
}

// date を含む期間（予算ごとに週・月・年）の予算額と使った額。date を省略すると今日（日本時間）
export async function getBudgetReport(date?: string) {
  const query = date ? `?${new URLSearchParams({ date })}` : "";

  return apiFetch<BudgetReport>(`/budget-reports${query}`);
}

// 1 つの予算の期間ごとの推移。year を省略すると今年
export async function getBudgetPeriods(id: number | string, year?: number) {
  const query = year ? `?${new URLSearchParams({ year: String(year) })}` : "";

  return apiFetch<BudgetPeriods>(`/budgets/${id}/periods${query}`);
}

const EXPENSE_ELEMENT_TYPE = 5;

// 予算の対象と期間で絞った仕訳一覧。除くタグは仕訳一覧では外せないので、その分も出る
export function budgetJournalsHref(budget: Budget, from: string, to: string) {
  const params = new URLSearchParams({ from, to });
  if (budget.target_type === TARGET_EXPENSE_ACCOUNT) {
    params.set("account", `${EXPENSE_ELEMENT_TYPE}:${budget.expense_account_id}`);
  } else {
    params.set("tag", String(budget.tag_id));
  }

  return `/journals?${params}`;
}

// 差異の表示: プラスは余り、マイナスは使いすぎ
export function differenceLabel(difference: number) {
  const yen = `¥${Math.abs(difference).toLocaleString("ja-JP")}`;
  if (difference > 0) return `${yen} 余り`;
  if (difference < 0) return `${yen} 使いすぎ`;

  return "±¥0";
}
