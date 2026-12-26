"use client";

import { Fragment, useState } from "react";
import type { Loan, LoanPaymentInput, LoanScheduleRow, LoanTerm } from "@/lib/reports/loans";
import { buttonClass, dangerButtonClass, noteClass, primaryButtonClass, sectionClass } from "../../accounts/components/styles";
import LoanPaymentForm from "./LoanPaymentForm";
import { formatDate, formatMonth, formatYen } from "./format";

// 予定の表と登録した返済は、はじめはこの回数だけ出す
const PREVIEW = 6;
// 固定金利の期間の残りがこの回数以下になったら、新しい条件を入れるように知らせる
const FIXED_RATE_NOTICE_COUNT = 3;

function termText(term: LoanTerm) {
  const start = `${formatMonth(term.start_month)}から 年 ${term.annual_rate}%${term.rate_fixed_until ? `（${formatMonth(term.rate_fixed_until)}まで固定）` : ""}`;
  if (term.repayment_type === "interest_only") return `${start}・利息だけ`;

  const amount = term.monthly_amount ?? term.used_monthly_amount;
  const monthly = amount === null ? "" : `・毎月 ${formatYen(amount)}${term.monthly_amount === null ? "（計算）" : ""}`;
  const bonus = term.bonus_amount > 0 ? `・${term.bonus_months.join("・")} 月は +${formatYen(term.bonus_amount)}` : "";

  return `${start}・元利均等${monthly}${bonus}`;
}

function rowClass(row: LoanScheduleRow) {
  if (row.overdue) return "text-amber-700 dark:text-amber-300";

  return row.estimated ? "text-black/50 dark:text-white/50" : undefined;
}

function Figure({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex flex-col">
      <span className={noteClass}>{label}</span>
      <span className="tabular-nums">{value}</span>
    </div>
  );
}

type LoanPanelProps = {
  loan: Loan;
  busy: boolean;
  // 登録欄を開いておく（通帳から開いたとき）
  openPayment: boolean;
  onPay: (input: LoanPaymentInput, onSaved: () => void) => void;
  onEdit: () => void;
  onDelete: () => void;
};

// ローン 1 つの、残り・次の返済・見通し・返済予定表・登録した返済
export default function LoanPanel({ loan, busy, openPayment, onPay, onEdit, onDelete }: LoanPanelProps) {
  const [paying, setPaying] = useState(openPayment);
  const [showAll, setShowAll] = useState(false);
  const [showAllPayments, setShowAllPayments] = useState(false);

  const rows = showAll ? loan.schedule : loan.schedule.slice(0, PREVIEW);
  const fixedEnd = loan.fixed_rate_end;
  const estimate = fixedEnd ? "（見込み）" : "";
  const payments = showAllPayments ? loan.payments : loan.payments.slice(0, PREVIEW);

  return (
    <li id={`loan-${loan.id}`} className={`${sectionClass} scroll-mt-4`}>
      <div className="flex flex-col gap-0.5">
        <h2 className="text-base font-semibold text-foreground">{loan.name}</h2>
        <span className={noteClass}>
          {loan.bank_account.name}から毎月 {loan.payment_day} 日・利息は「{loan.interest_expense_account.name}」
        </span>
        {loan.terms.map((term) => (
          <span key={term.start_month} className={noteClass}>
            {termText(term)}
          </span>
        ))}
      </div>

      <div className="flex flex-col gap-0.5">
        <span className={noteClass}>残りの元金</span>
        <span className="text-2xl font-semibold tabular-nums">{formatYen(loan.balance)}</span>
      </div>

      {loan.overdue_count > 0 && (
        <p className="rounded-md bg-amber-50 px-3 py-2 text-sm text-amber-800 dark:bg-amber-900/30 dark:text-amber-300">
          返済日を過ぎて、まだ登録していない回が {loan.overdue_count} 回あります。明細を見て登録してください。
        </p>
      )}
      {fixedEnd && (
        <p
          className={
            fixedEnd.remaining_count <= FIXED_RATE_NOTICE_COUNT
              ? "rounded-md bg-amber-50 px-3 py-2 text-sm text-amber-800 dark:bg-amber-900/30 dark:text-amber-300"
              : "rounded-md bg-blue-50 px-3 py-2 text-sm text-blue-800 dark:bg-blue-900/30 dark:text-blue-300"
          }
        >
          今の金利は {formatMonth(fixedEnd.month)}の返済まで
          {fixedEnd.remaining_count > 0 ? `（あと ${fixedEnd.remaining_count} 回）` : "で終わりました"}
          。そのときの残りは {formatYen(fixedEnd.balance)} です。その後は、今の条件のままの見込みです。
          {fixedEnd.remaining_count <= FIXED_RATE_NOTICE_COUNT &&
            "新しい金利が決まったら、「変更」の「返済条件を足す」で入れてください。"}
        </p>
      )}
      {loan.interest_exceeds_payment && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          払う額が利息以下で、元金が減らない回があります。毎月の額と年率を確かめてください。
        </p>
      )}
      {loan.large_final_payment && (
        <p className="rounded-md bg-amber-50 px-3 py-2 text-sm text-amber-800 dark:bg-amber-900/30 dark:text-amber-300">
          最後の回の額が、ふだんより大きくなります（{formatYen(loan.schedule[loan.schedule.length - 1]?.payment ?? 0)}
          ）。支払終了の月には、固定金利の期間の終わりではなく完済の月を入れます。毎月の額・返済条件も確かめてください。
        </p>
      )}
      {loan.balance > 0 && loan.schedule.length === 0 && (
        <p className="rounded-md bg-amber-50 px-3 py-2 text-sm text-amber-800 dark:bg-amber-900/30 dark:text-amber-300">
          元金が残っていますが、返済の回が残っていません。「変更」で支払終了の月を後ろにしてください。
        </p>
      )}
      {loan.balance === 0 && <p className="text-sm text-green-700 dark:text-green-300">返し終わりました。</p>}

      <div className="grid grid-cols-2 gap-x-3 gap-y-1 text-sm sm:grid-cols-4">
        {loan.next && (
          <>
            <Figure label="次の返済" value={`${formatDate(loan.next.payment_date)} ${formatYen(loan.next.payment)}`} />
            <Figure
              label={`返し終わる月${estimate}`}
              value={loan.payoff_date ? `${formatMonth(loan.payoff_date)}（あと ${loan.remaining_count} 回）` : "-"}
            />
            <Figure label={`これから払う利息${estimate}`} value={formatYen(loan.remaining_interest_total)} />
          </>
        )}
        <Figure label="これまでの利息（登録した分）" value={formatYen(loan.paid_interest_total)} />
      </div>

      {rows.length > 0 && (
        <div className="overflow-x-auto">
          <table className="w-full text-sm tabular-nums">
            <thead>
              <tr className="text-xs text-black/50 dark:text-white/50">
                <th className="py-1 text-left font-normal">返済日</th>
                <th className="py-1 text-right font-normal">元金</th>
                <th className="py-1 text-right font-normal">利息</th>
                <th className="py-1 text-right font-normal">払う額</th>
                <th className="py-1 text-right font-normal">残り</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-black/5 dark:divide-white/5">
              {rows.map((row, i) => (
                <Fragment key={row.payment_month}>
                  {row.estimated && !rows[i - 1]?.estimated && (
                    <tr>
                      <td colSpan={5} className="py-1.5 text-xs text-blue-800 dark:text-blue-300">
                        ここから見込み（金利は未定。今の条件のまま計算）
                      </td>
                    </tr>
                  )}
                  <tr className={rowClass(row)}>
                    <td className="py-1">
                      {formatDate(row.payment_date)}
                      {row.bonus && "（ボーナス）"}
                      {row.overdue && "（未登録）"}
                    </td>
                    <td className="py-1 text-right">{formatYen(row.principal)}</td>
                    <td className="py-1 text-right">{formatYen(row.interest)}</td>
                    <td className="py-1 text-right">{formatYen(row.payment)}</td>
                    <td className="py-1 text-right">{formatYen(row.balance_after)}</td>
                  </tr>
                </Fragment>
              ))}
            </tbody>
          </table>
          {loan.schedule.length > PREVIEW && (
            <button
              type="button"
              onClick={() => setShowAll((v) => !v)}
              className="mt-1 text-xs text-blue-600 hover:underline dark:text-blue-400"
            >
              {showAll ? "はじめの分だけ見る" : `全部の予定を見る（${loan.schedule.length} 回）`}
            </button>
          )}
        </div>
      )}

      {payments.length > 0 && (
        <div className="flex flex-col gap-1">
          <h3 className="text-sm font-medium text-foreground">登録した返済</h3>
          <ul className="flex flex-col divide-y divide-black/5 text-sm tabular-nums dark:divide-white/5">
            {payments.map((payment) => (
              <li key={payment.journal_id} className="flex flex-wrap justify-between gap-x-3 py-1">
                <span>
                  {formatDate(payment.payment_date)}（{formatMonth(payment.payment_month)}分）
                </span>
                <span>
                  元金 {formatYen(payment.principal)}・利息 {formatYen(payment.interest)}
                </span>
              </li>
            ))}
          </ul>
          {loan.payments.length > PREVIEW && (
            <button
              type="button"
              onClick={() => setShowAllPayments((v) => !v)}
              className="self-start text-xs text-blue-600 hover:underline dark:text-blue-400"
            >
              {showAllPayments ? "最近の分だけ見る" : `全部見る（${loan.payments.length} 回）`}
            </button>
          )}
          <p className={noteClass}>間違えたら、仕訳一覧で「ローンの返済」の仕訳を削除して、登録し直してください。</p>
        </div>
      )}

      {paying && loan.next ? (
        <LoanPaymentForm
          key={loan.next.payment_month}
          loanId={loan.id}
          balance={loan.balance}
          row={loan.next}
          busy={busy}
          onSubmit={(input) => onPay(input, () => setPaying(false))}
          onCancel={() => setPaying(false)}
        />
      ) : (
        <div className="flex flex-wrap justify-end gap-2">
          <button
            type="button"
            onClick={onDelete}
            disabled={busy || loan.payments.length > 0}
            className={dangerButtonClass}
          >
            削除
          </button>
          <button type="button" onClick={onEdit} disabled={busy} className={buttonClass}>
            変更
          </button>
          {loan.next && (
            <button type="button" onClick={() => setPaying(true)} disabled={busy} className={primaryButtonClass}>
              返済を登録
            </button>
          )}
        </div>
      )}
    </li>
  );
}
