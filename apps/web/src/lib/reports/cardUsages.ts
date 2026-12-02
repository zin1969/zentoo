import { apiFetch } from "@/lib/api/apiFetch";

export type CardUsageCard = {
  account_id: number;
  account_name: string;
  // その週に使った額（買った日。開始負債は入らない）
  amount: number;
  // 引き落とし口座（引き落とし設定が無ければ null）
  bank_account_id: number | null;
};

// 引き落とし口座ごとの、カードの使用額と、その口座に入れた取り分け
export type CardUsageBank = {
  // 引き落とし設定の無いカードは null にまとめる
  account_id: number | null;
  account_name: string | null;
  usage: number;
  set_aside: number;
  remaining: number;
  previous_remaining: number;
  cards: CardUsageCard[];
};

export type CardUsage = {
  week_start: string;
  week_end: string;
  banks: CardUsageBank[];
  cards: CardUsageCard[];
  usage_total: number;
  // その週の分として登録した取り分け（預入）
  set_asides: {
    journal_id: number;
    journal_date: string;
    amount: number;
    from_account_name: string | null;
    to_account_id: number | null;
    to_account_name: string | null;
  }[];
  set_aside_total: number;
  // まだ取り分けていない額（使用額の合計 − 取り分けた額）
  remaining: number;
  // 前の週までの使用額 − 前の週までの取り分け
  previous_remaining: number;
  // 取り分けの画面の初期値（出す元は前回と同じ。入れる先は、まだ取り分けていない額がいちばん多い引き落とし口座）
  defaults: { from_account_id: number | null; to_account_id: number | null };
};

export type CardSetAsideInput = {
  // どの週の分か（週の中の日付）
  week_date: string;
  // 預入の日付
  journal_date: string;
  from_account_id: number;
  to_account_id: number;
  amount: number;
};

// date を含む週（月曜〜日曜）の、カードの使用額と取り分け
export async function getCardUsage(date: string) {
  return apiFetch<CardUsage>(`/card-usages?${new URLSearchParams({ date })}`);
}

// 取り分けの預入（出す元 → 預金口座の振替）を登録して、その週の分として記録する
export async function createCardSetAside(input: CardSetAsideInput) {
  return apiFetch<{ journal_id: number }>("/card-set-asides", { method: "POST", body: input });
}
