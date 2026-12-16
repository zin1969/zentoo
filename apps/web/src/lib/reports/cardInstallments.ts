import { apiFetch } from "@/lib/api/apiFetch";

// 引き落としが残っている分割払い（M49）。お買い物（とカード）ごと
export type CardInstallment = {
  original_journal_id: number;
  // 買った日
  journal_date: string;
  store_name: string | null;
  // 明細の品目名（カンマ区切り）
  item_names: string | null;
  card: { account_id: number; account_name: string };
  installment_count: number;
  // 元金と手数料の合計
  principal: number;
  fee: number;
  // 今日までに引き落とされた回数と、残り
  paid_count: number;
  remaining_count: number;
  remaining_principal: number;
  remaining_fee: number;
  next_payment_date: string;
  // 最後の回の引き落とし日
  last_payment_date: string;
};

export type CardInstallments = {
  today: string;
  remaining_principal_total: number;
  remaining_fee_total: number;
  items: CardInstallment[];
};

export async function getCardInstallments() {
  return apiFetch<CardInstallments>("/card-installments");
}
