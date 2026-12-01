import { apiFetch } from "@/lib/api/apiFetch";

export type FundPurchaseInput = {
  journal_date: string;
  // 出す元（証券口座の預り金か預金口座）
  from_account_id: number;
  // 投資信託・年金の口座（ファンド）ごとの購入金額。金額が 0 のファンドは送らない
  purchases: { account_id: number; amount: number }[];
};

export type FundPurchaseDefaults = {
  // 前回の積立の出す元。まだ積立が無ければ null
  from_account_id: number | null;
  funds: {
    account_id: number;
    account_name: string;
    // 前回の購入金額と日付。まだ無ければ null
    last_amount: number | null;
    last_date: string | null;
  }[];
};

// ファンドごとに「出す元 → ファンド」の振替をまとめて作る。登録したあとは 1 本ずつの振替として、仕訳一覧から直す
export async function createFundPurchases(input: FundPurchaseInput) {
  return apiFetch<{ journal_ids: number[] }>("/fund-purchases", { method: "POST", body: input });
}

export async function getFundPurchaseDefaults() {
  return apiFetch<FundPurchaseDefaults>("/fund-purchases/latest");
}
