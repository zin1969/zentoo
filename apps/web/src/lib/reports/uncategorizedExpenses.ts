import { apiFetch } from "@/lib/api/apiFetch";

// かんたん入力（M56）で科目を選ばず、共通の科目「未分類」に入っている支出
export type UncategorizedExpenses = {
  // 「未分類」の科目の ID。科目が見つからなければ null（かんたん入力で科目を選んでもらう）
  account_id: number | null;
  // 仕訳の数と、明細の合計（全部の期間）
  count: number;
  total: number;
  // 本人が、ホームの案内を出さないようにしたか
  reminder_hidden: boolean;
};

export async function getUncategorizedExpenses() {
  return apiFetch<UncategorizedExpenses>("/uncategorized-expenses");
}

// ホームの「未分類の支出」の案内を、本人の画面から消す（true）・戻す（false）
export async function setUncategorizedReminderHidden(hidden: boolean) {
  return apiFetch<{ reminder_hidden: boolean }>("/uncategorized-reminder", { method: "PUT", body: { hidden } });
}
