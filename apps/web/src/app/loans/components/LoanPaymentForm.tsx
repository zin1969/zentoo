"use client";

import { useState } from "react";
import type { LoanPaymentInput, LoanScheduleRow } from "@/lib/reports/loans";
import { buttonClass, inputClass, noteClass, primaryButtonClass } from "../../accounts/components/styles";
import { formatMonth, formatYen } from "./format";
import DateInput from "@/app/components/DateInput";

const isAmount = (value: string) => /^\d+$/.test(value.trim());

type LoanPaymentFormProps = {
  loanId: number;
  balance: number;
  row: LoanScheduleRow;
  busy: boolean;
  onSubmit: (input: LoanPaymentInput) => void;
  onCancel: () => void;
};

// 1 つの回の返済の登録。予定の額を入れておき、明細の通りに直してもらう
export default function LoanPaymentForm({ loanId, balance, row, busy, onSubmit, onCancel }: LoanPaymentFormProps) {
  const [paymentDate, setPaymentDate] = useState(row.payment_date);
  const [principal, setPrincipal] = useState(String(row.principal));
  const [interest, setInterest] = useState(String(row.interest));

  const amountsValid = isAmount(principal) && isAmount(interest);
  const total = amountsValid ? Number(principal) + Number(interest) : 0;
  const exceeds = amountsValid && Number(principal) > balance;

  return (
    <form
      className="flex flex-col gap-2 rounded-md border border-black/10 p-3 dark:border-white/10"
      onSubmit={(e) => {
        e.preventDefault();
        onSubmit({
          loan_id: loanId,
          payment_month: row.payment_month,
          payment_date: paymentDate,
          principal: Number(principal),
          interest: Number(interest)
        });
      }}
    >
      <span className="text-sm font-medium text-foreground">{formatMonth(row.payment_month)}の返済</span>
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
        <div className="flex flex-col gap-1 text-xs sm:col-span-3">
          返済日
          <DateInput
            label="返済日"
            value={paymentDate}
            onChange={setPaymentDate}
            required
          />
        </div>
        <label className="flex flex-col gap-1 text-xs">
          元金（円）
          <input
            type="text"
            inputMode="numeric"
            value={principal}
            onChange={(e) => setPrincipal(e.target.value)}
            required
            className={`${inputClass} text-right`}
          />
        </label>
        <label className="flex flex-col gap-1 text-xs">
          利息（円）
          <input
            type="text"
            inputMode="numeric"
            value={interest}
            onChange={(e) => setInterest(e.target.value)}
            required
            className={`${inputClass} text-right`}
          />
        </label>
      </div>
      <p className={noteClass}>払う額 {formatYen(total)}。元金と利息を、銀行の明細か返済予定表の通りに直してください。</p>
      {exceeds && <p className="text-sm text-red-600 dark:text-red-400">元金が、残りの元金を超えています。</p>}
      <div className="flex justify-end gap-2">
        <button type="button" onClick={onCancel} disabled={busy} className={buttonClass}>
          やめる
        </button>
        <button type="submit" disabled={busy || !paymentDate || total === 0 || exceeds} className={primaryButtonClass}>
          {busy ? "登録中..." : "登録する"}
        </button>
      </div>
    </form>
  );
}
