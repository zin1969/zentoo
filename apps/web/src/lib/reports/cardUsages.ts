import { apiFetch } from "@/lib/api/apiFetch";

export type CardUsageCard = {
  account_id: number;
  account_name: string;
  // その週に使った額（買った日。お買い物と電子マネーへのチャージ。開始負債は入らない）
  amount: number;
};

// 引き落とし口座ごとの小計と、その口座から引き落とされるカード
export type CardUsageBank = {
  // 引き落とし設定の無いカードは null にまとめる
  account_id: number | null;
  account_name: string | null;
  amount: number;
  cards: CardUsageCard[];
};

// 引き落とし先がカードのカード（M53。キャリア決済など）を、払うカードごとにまとめたもの。
// 払うカードの使用額には、請求された日の週に入る
export type CardUsagePaidByCard = {
  payment_card_id: number;
  payment_card_name: string | null;
  amount: number;
  cards: CardUsageCard[];
};

export type CardUsage = {
  week_start: string;
  week_end: string;
  banks: CardUsageBank[];
  paid_by_cards: CardUsagePaidByCard[];
  total: number;
};

// date を含む週（月曜〜日曜）の、引き落とし口座ごと・カードごとの使用額
export async function getCardUsage(date: string) {
  return apiFetch<CardUsage>(`/card-usages?${new URLSearchParams({ date })}`);
}
