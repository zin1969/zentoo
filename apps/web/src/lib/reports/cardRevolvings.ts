import { apiFetch } from "@/lib/api/apiFetch";
import type { RevolvingMethod } from "@/lib/masters/creditCards";

// リボ払い（M50）の予定の 1 回分
export type RevolvingScheduleRow = {
  payment_date: string;
  principal: number;
  // 利息（手数料）
  interest: number;
  // 元金 + 利息
  payment: number;
  // この回のあとの残高
  balance_after: number;
  // 今日までの日付で、まだ登録していない回
  overdue: boolean;
};

// リボの設定のあるカードごとの、残高と払い終わるまでの予定（見込み）
export type CardRevolving = {
  card: { account_id: number; account_name: string };
  revolving_method: RevolvingMethod;
  monthly_amount: number;
  annual_rate: number;
  balance: number;
  paid_principal_total: number;
  paid_interest_total: number;
  last_payment_date: string | null;
  next: RevolvingScheduleRow | null;
  overdue_count: number;
  remaining_interest_total: number;
  remaining_payment_total: number;
  payment_count: number;
  // 払い終わる日。残高が無いか、減らないときは null
  payoff_date: string | null;
  // 利息が毎月の額以上で、残高が減らない
  never_decreases: boolean;
  schedule: RevolvingScheduleRow[];
};

export type CardRevolvings = {
  today: string;
  cards: CardRevolving[];
};

export async function getCardRevolvings() {
  return apiFetch<CardRevolvings>("/card-revolvings");
}

// 毎月の引き落としを、明細の通りの元金と利息で登録する
export async function createRevolvingPayment(input: {
  liability_account_id: number;
  payment_date: string;
  principal: number;
  interest: number;
}) {
  return apiFetch<{ journal_id: number }>("/revolving-payments", { method: "POST", body: input });
}

// 今のリボの残高（カードごとに 1 つ）
export async function createOpeningRevolvingBalance(input: {
  journal_date: string;
  liability_account_id: number;
  amount: number;
}) {
  return apiFetch<{ journal_id: number }>("/revolving-opening-journals", { method: "POST", body: input });
}
