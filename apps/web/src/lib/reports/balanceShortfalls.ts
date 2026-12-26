import { apiFetch } from "@/lib/api/apiFetch";

export type ShortfallWithdrawal = {
  // card_payment: 同じ日・同じカードの引き落としのまとめ、journal: 1 つの仕訳、recurring: 決まった収支の予定（M40）
  // revolving: リボ払いのまだ登録していない回の予定（M51）、loan: ローンのまだ登録していない返済の予定（M55）
  row_type: "journal" | "card_payment" | "recurring" | "revolving" | "loan";
  // カードの名前か、明細の項目名・店舗名
  description: string | null;
  amount: number;
  card_account_id: number | null;
};

export type BalanceShortfall = {
  account: { id: number; name: string };
  // 1 日の終わりの残高が最初にマイナスになる日
  date: string;
  // その日の終わりの残高（マイナス）と、足りない額
  balance: number;
  shortfall: number;
  withdrawals: ShortfallWithdrawal[];
};

export type BalanceShortfalls = {
  today: string;
  shortfalls: BalanceShortfall[];
};

// 預金口座の残高が、引き落とし（などの予定）で足りなくなる日（M38）。足りていれば shortfalls は空
export async function getBalanceShortfalls() {
  return apiFetch<BalanceShortfalls>("/balance-shortfalls");
}
