import { apiFetch } from "@/lib/api/apiFetch";

export type LiabilityAccount = {
  id: number;
  name: string;
  element_type: number;
  payment_method_type: number;
  // 請求書で払う後払い（M52。payment_method_type が 4）の請求の仕方。後払い以外は null
  pay_later: { billing_type: "monthly" | "per_purchase" | null; due_days: number | null } | null;
  // 引き落とし先がカードのカード（M53。キャリア決済など）。分割・リボにできない
  paid_by_card: boolean;
};

// 支払い方法の種類: 4 は請求書で払う後払い（M52）
export const PAYMENT_METHOD_PAY_LATER = 4;

export async function getLiabilityAccounts() {
  return apiFetch<LiabilityAccount[]>("/accounts/liability-accounts");
}
