import { apiFetch } from "@/lib/api/apiFetch";

export type CreditCard = {
  id: number;
  name: string;
  // 引き落とし設定の無いカードは null（設定を登録するまで、カード払いの登録ができない）
  cutoff_day: number | null;
  payment_day: number | null;
  bank_account_id: number | null;
  bank_account_name: string | null;
  // 引き落とし先のカード（M53。キャリア決済など）。引き落とし先が預金口座なら null
  payment_card_id: number | null;
  payment_card_name: string | null;
  // リボ払いの設定（M50）。設定の無いカードは null（リボ払いを使えない）
  revolving_method: RevolvingMethod | null;
  revolving_monthly_amount: number | null;
  revolving_annual_rate: number | null;
  // 仕訳で使われている。削除できない
  in_use: boolean;
};

// principal_fixed: 元金定額（毎月決まった元金 + 利息）、total_fixed: 元利定額（利息込みで毎月決まった額）
export type RevolvingMethod = "principal_fixed" | "total_fixed";

export const REVOLVING_METHOD_LABELS: Record<RevolvingMethod, string> = {
  principal_fixed: "元金定額",
  total_fixed: "元利定額"
};

export type CreditCardInput = {
  name: string;
  cutoff_day: number;
  payment_day: number;
  // 引き落とし先は、預金口座（bank_account_id）かカード（payment_card_id。M53）のどちらか
  bank_account_id?: number;
  payment_card_id?: number;
  // null はリボの設定なし
  revolving_method: RevolvingMethod | null;
  revolving_monthly_amount?: number;
  revolving_annual_rate?: number;
};

export async function getCreditCards() {
  return apiFetch<CreditCard[]>("/accounts/credit-cards");
}

export async function createCreditCard(input: CreditCardInput) {
  return apiFetch<{ id: number }>("/accounts/credit-cards", { method: "POST", body: input });
}

export async function updateCreditCard(id: number, input: CreditCardInput) {
  return apiFetch<{ id: number }>(`/accounts/credit-cards/${id}`, { method: "PUT", body: input });
}

export async function deleteCreditCard(id: number) {
  await apiFetch<null>(`/accounts/credit-cards/${id}`, { method: "DELETE" });
}
