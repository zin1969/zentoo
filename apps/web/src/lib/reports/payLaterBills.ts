import { apiFetch } from "@/lib/api/apiFetch";
import type { PayLaterBillingType } from "@/lib/masters/payLaterServices";

// overdue: 期日を過ぎた、soon: 期日まで 7 日以内、later: それより先
export type PayLaterBillStatus = "overdue" | "soon" | "later";

export type PayLaterItem = {
  journal_id: number;
  journal_date: string;
  store_name: string | null;
  amount: number;
};

export type PayLaterServiceRef = { id: number; name: string };

export type PayLaterBill = {
  service: PayLaterServiceRef;
  billing_type: PayLaterBillingType | null;
  due_date: string;
  amount: number;
  status: PayLaterBillStatus;
  // 払う登録に渡す
  credit_ids: number[];
  items: PayLaterItem[];
};

export type PaidPayLaterBill = {
  journal_id: number;
  payment_date: string;
  service: PayLaterServiceRef | null;
  due_date: string | null;
  amount: number;
  fee: number;
  late_fee: number;
  asset_account_name: string | null;
  items: PayLaterItem[];
};

// 請求書で払う後払い（M52）の請求
export type PayLaterBills = {
  today: string;
  unpaid_total: number;
  // 期日まで 7 日以内と、期日を過ぎた請求の合計
  soon_total: number;
  bills: PayLaterBill[];
  paid: PaidPayLaterBill[];
};

export type PayLaterPaymentInput = {
  credit_ids: number[];
  payment_date: string;
  asset_account_id: number;
  fee: number;
  late_fee: number;
};

export async function getPayLaterBills() {
  return apiFetch<PayLaterBills>("/pay-later-bills");
}

export async function createPayLaterPayment(input: PayLaterPaymentInput) {
  return apiFetch<{ journal_id: number }>("/pay-later-payments", { method: "POST", body: input });
}
