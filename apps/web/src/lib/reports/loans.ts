import { apiFetch } from "@/lib/api/apiFetch";

// level_payment: 元利均等、interest_only: 利息だけ
export type LoanRepaymentType = "level_payment" | "interest_only";

export type LoanTermInput = {
  // 適用開始の月（YYYY-MM）
  start_month: string;
  annual_rate: number;
  // この金利で払う最後の月（YYYY-MM。固定金利の期間の終わり）。null は決まっていない
  rate_fixed_until: string | null;
  repayment_type: LoanRepaymentType;
  // null は計算する
  monthly_amount: number | null;
  bonus_months: number[];
  bonus_amount: number;
};

export type LoanTerm = LoanTermInput & {
  // 予定に使っている毎月の額。利息だけの条件と、もう使わない条件は null
  used_monthly_amount: number | null;
};

export type LoanScheduleRow = {
  // どの回か（YYYY-MM）。返済日は休日で翌月になることがある
  payment_month: string;
  payment_date: string;
  principal: number;
  interest: number;
  payment: number;
  balance_after: number;
  bonus: boolean;
  // 固定金利の期間の後で、金利が未定の見込み
  estimated: boolean;
  overdue: boolean;
};

export type LoanPayment = {
  journal_id: number;
  payment_month: string;
  payment_date: string;
  principal: number;
  interest: number;
};

// ローン（M54）の設定・残り・これからの予定
export type Loan = {
  id: number;
  account_id: number;
  name: string;
  bank_account: { id: number; name: string };
  interest_expense_account: { id: number; name: string };
  payment_day: number;
  first_payment_month: string;
  payment_count: number;
  // 登録したときの残りの元金と、その日付
  principal: number;
  opening_date: string;
  terms: LoanTerm[];
  balance: number;
  paid_principal_total: number;
  paid_interest_total: number;
  payments: LoanPayment[];
  next: LoanScheduleRow | null;
  overdue_count: number;
  remaining_count: number;
  remaining_interest_total: number;
  remaining_payment_total: number;
  payoff_date: string | null;
  // 固定金利の期間の終わり: 最後の月、そのあとの残りの元金、それまでのまだ登録していない回の数。後に見込みの回が無ければ null
  fixed_rate_end: { month: string; balance: number; remaining_count: number } | null;
  // 払う額が利息以下で、元金が減らない回がある
  interest_exceeds_payment: boolean;
  // 最後の回の額が、ふだんより大きい
  large_final_payment: boolean;
  schedule: LoanScheduleRow[];
};

export type Loans = { today: string; loans: Loan[] };

export type LoanInput = {
  name: string;
  bank_account_id: number;
  interest_expense_account_id: number;
  payment_day: number;
  first_payment_month: string;
  // 完済までの回数。null は、毎月の額で払い終わるまでの回数を計算する
  payment_count: number | null;
  principal: number;
  opening_date: string;
  terms: LoanTermInput[];
};

export type LoanPaymentInput = {
  loan_id: number;
  payment_month: string;
  payment_date: string;
  principal: number;
  interest: number;
};

export async function getLoans() {
  return apiFetch<Loans>("/loans");
}

export async function createLoan(input: LoanInput) {
  return apiFetch<{ id: number }>("/loans", { method: "POST", body: input });
}

export async function updateLoan(id: number, input: LoanInput) {
  return apiFetch<{ id: number }>(`/loans/${id}`, { method: "PUT", body: input });
}

export async function deleteLoan(id: number) {
  await apiFetch<null>(`/loans/${id}`, { method: "DELETE" });
}

export async function createLoanPayment(input: LoanPaymentInput) {
  return apiFetch<{ journal_id: number }>("/loan-payments", { method: "POST", body: input });
}
