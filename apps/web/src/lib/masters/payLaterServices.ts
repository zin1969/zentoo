import { apiFetch } from "@/lib/api/apiFetch";

// monthly: 月ごとにまとめて請求（締め日・期日）、per_purchase: 買うごとに請求（期日までの日数の目安）
export type PayLaterBillingType = "monthly" | "per_purchase";

export const PAY_LATER_BILLING_LABELS: Record<PayLaterBillingType, string> = {
  monthly: "月ごとにまとめて請求",
  per_purchase: "買うごとに請求"
};

// 請求書で払う後払いのサービス（M52）
export type PayLaterService = {
  id: number;
  name: string;
  billing_type: PayLaterBillingType | null;
  cutoff_day: number | null;
  due_day: number | null;
  due_days: number | null;
  // 仕訳で使われている。削除できない
  in_use: boolean;
};

export type PayLaterServiceInput =
  | { name: string; billing_type: "monthly"; cutoff_day: number; due_day: number }
  | { name: string; billing_type: "per_purchase"; due_days: number };

export async function getPayLaterServices() {
  return apiFetch<PayLaterService[]>("/accounts/pay-later-services");
}

export async function createPayLaterService(input: PayLaterServiceInput) {
  return apiFetch<{ id: number }>("/accounts/pay-later-services", { method: "POST", body: input });
}

export async function updatePayLaterService(id: number, input: PayLaterServiceInput) {
  return apiFetch<{ id: number }>(`/accounts/pay-later-services/${id}`, { method: "PUT", body: input });
}

export async function deletePayLaterService(id: number) {
  await apiFetch<null>(`/accounts/pay-later-services/${id}`, { method: "DELETE" });
}
