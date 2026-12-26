"use client";

import { useState } from "react";
import { localToday } from "@/lib/dates/localToday";
import type { AssetAccount } from "@/lib/masters/assetAccounts";
import type { ExpenseAccount } from "@/lib/masters/expenseAccounts";
import type { Loan, LoanInput, LoanRepaymentType, LoanTermInput } from "@/lib/reports/loans";
import {
  buttonClass,
  dangerButtonClass,
  inputClass,
  noteClass,
  primaryButtonClass
} from "../../accounts/components/styles";

const MAX_NAME_LENGTH = 50;
const MAX_PAYMENT_COUNT = 600;
const DAYS = Array.from({ length: 31 }, (_, i) => i + 1);
const MONTHS = Array.from({ length: 12 }, (_, i) => i + 1);

const labelClass = "flex min-w-0 flex-col gap-1 text-sm";
const labelTextClass = "text-xs text-black/60 dark:text-white/60";

type TermDraft = {
  key: number;
  startMonth: string;
  annualRate: string;
  rateFixedUntil: string;
  repaymentType: LoanRepaymentType;
  monthlyAmount: string;
  bonusMonths: number[];
  bonusAmount: string;
};

const digits = (value: string) => value.replaceAll(",", "").trim();
const isPositive = (value: string) => /^\d+$/.test(digits(value)) && Number(digits(value)) > 0;
const isMonth = (value: string) => /^\d{4}-(0[1-9]|1[0-2])$/.test(value);
// 月（YYYY-MM）を通し番号にする（引き算で回数を出す）
const monthIndex = (month: string) => Number(month.slice(0, 4)) * 12 + Number(month.slice(5, 7)) - 1;

function addMonths(month: string, count: number) {
  const index = monthIndex(month) + count;

  return `${Math.floor(index / 12)}-${String((index % 12) + 1).padStart(2, "0")}`;
}

const isRate = (value: string) => /^\d+(\.\d{1,3})?$/.test(value.trim()) && Number(value) <= 100;

function hasBonus(term: TermDraft) {
  return term.repaymentType === "level_payment" && isPositive(term.bonusAmount);
}

function isTermComplete(term: TermDraft) {
  if (!isMonth(term.startMonth) || !isRate(term.annualRate)) return false;
  if (term.rateFixedUntil !== "" && (!isMonth(term.rateFixedUntil) || term.rateFixedUntil < term.startMonth)) return false;
  if (term.repaymentType === "interest_only") return true;
  if (digits(term.monthlyAmount) !== "" && !isPositive(term.monthlyAmount)) return false;
  if (!/^\d*$/.test(digits(term.bonusAmount))) return false;

  // ボーナス払いは、月と加算額の両方を入れるか、両方とも入れない
  return hasBonus(term) === term.bonusMonths.length > 0;
}

function toTermInput(term: TermDraft): LoanTermInput {
  const level = term.repaymentType === "level_payment";

  return {
    start_month: term.startMonth,
    annual_rate: Number(term.annualRate),
    rate_fixed_until: term.rateFixedUntil || null,
    repayment_type: term.repaymentType,
    monthly_amount: level && isPositive(term.monthlyAmount) ? Number(digits(term.monthlyAmount)) : null,
    bonus_months: hasBonus(term) ? term.bonusMonths : [],
    bonus_amount: hasBonus(term) ? Number(digits(term.bonusAmount)) : 0
  };
}

function emptyTerm(key: number): TermDraft {
  return {
    key,
    startMonth: "",
    annualRate: "",
    rateFixedUntil: "",
    repaymentType: "level_payment",
    monthlyAmount: "",
    bonusMonths: [],
    bonusAmount: ""
  };
}

function initialTerms(loan: Loan | undefined): TermDraft[] {
  if (!loan) return [emptyTerm(0)];

  return loan.terms.map((term, i) => ({
    key: i,
    startMonth: term.start_month,
    annualRate: String(term.annual_rate),
    rateFixedUntil: term.rate_fixed_until ?? "",
    repaymentType: term.repayment_type,
    monthlyAmount: String(term.monthly_amount ?? ""),
    bonusMonths: term.bonus_months,
    bonusAmount: term.bonus_amount > 0 ? String(term.bonus_amount) : ""
  }));
}

type TermFieldsProps = {
  term: TermDraft;
  number: number;
  // 1 つ目の条件の適用開始は、次の返済の月と同じ（変更のときは直せる）
  showStart: boolean;
  onChange: (changes: Partial<TermDraft>) => void;
  onRemove?: () => void;
};

function TermFields({ term, number, showStart, onChange, onRemove }: TermFieldsProps) {
  const toggleMonth = (month: number) =>
    onChange({
      bonusMonths: term.bonusMonths.includes(month)
        ? term.bonusMonths.filter((m) => m !== month)
        : [...term.bonusMonths, month].sort((a, b) => a - b)
    });

  return (
    <fieldset className="flex flex-col gap-2 rounded-md border border-black/10 p-3 dark:border-white/10">
      <legend className="px-1 text-xs text-black/60 dark:text-white/60">返済条件 {number}</legend>
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
        {showStart && (
          <label className={labelClass}>
            <span className={labelTextClass}>この月の返済から</span>
            <input
              type="month"
              placeholder="2027-04"
              value={term.startMonth}
              onChange={(e) => onChange({ startMonth: e.target.value })}
              required
              className={inputClass}
            />
          </label>
        )}
        <label className={labelClass}>
          <span className={labelTextClass}>年率（%）</span>
          <input
            type="text"
            inputMode="decimal"
            placeholder="0.475"
            value={term.annualRate}
            onChange={(e) => onChange({ annualRate: e.target.value })}
            required
            className={inputClass}
          />
        </label>
        <label className={labelClass}>
          <span className={labelTextClass}>この金利で払う最後の月（固定期間があるとき。無ければ空）</span>
          <input
            type="month"
            placeholder="2028-01"
            value={term.rateFixedUntil}
            min={term.startMonth || undefined}
            onChange={(e) => onChange({ rateFixedUntil: e.target.value })}
            className={inputClass}
          />
        </label>
        <label className={labelClass}>
          <span className={labelTextClass}>返し方</span>
          <select
            value={term.repaymentType}
            onChange={(e) => onChange({ repaymentType: e.target.value as LoanRepaymentType })}
            className={inputClass}
          >
            <option value="level_payment">元利均等（毎月の額が同じ）</option>
            <option value="interest_only">利息だけ（在学中など）</option>
          </select>
        </label>
        {term.repaymentType === "level_payment" && (
          <>
            <label className={labelClass}>
              <span className={labelTextClass}>毎月の額（円。空なら計算します）</span>
              <input
                type="text"
                inputMode="numeric"
                placeholder="返済予定表の額"
                value={term.monthlyAmount}
                onChange={(e) => onChange({ monthlyAmount: e.target.value })}
                className={inputClass}
              />
            </label>
            <label className={labelClass}>
              <span className={labelTextClass}>ボーナス月に足す額（円。無ければ空）</span>
              <input
                type="text"
                inputMode="numeric"
                placeholder="100000"
                value={term.bonusAmount}
                onChange={(e) => onChange({ bonusAmount: e.target.value })}
                className={inputClass}
              />
            </label>
          </>
        )}
      </div>
      {term.repaymentType === "level_payment" && (hasBonus(term) || term.bonusMonths.length > 0) && (
        <div className="flex flex-wrap gap-x-3 gap-y-1 text-sm">
          <span className={labelTextClass}>ボーナス月</span>
          {MONTHS.map((month) => (
            <label key={month} className="flex items-center gap-1">
              <input type="checkbox" checked={term.bonusMonths.includes(month)} onChange={() => toggleMonth(month)} />
              {month} 月
            </label>
          ))}
        </div>
      )}
      {onRemove && (
        <div className="flex justify-end">
          <button type="button" onClick={onRemove} className={dangerButtonClass}>
            この条件を消す
          </button>
        </div>
      )}
    </fieldset>
  );
}

type LoanFormProps = {
  initial?: Loan;
  bankAccounts: AssetAccount[];
  expenseAccounts: ExpenseAccount[];
  busy: boolean;
  onSubmit: (input: LoanInput) => void;
  onCancel: () => void;
};

// ローンの追加・変更。変更では、返済条件を足して金利の変更や利息だけの期間の終わりを表す
export default function LoanForm({ initial, bankAccounts, expenseAccounts, busy, onSubmit, onCancel }: LoanFormProps) {
  const [name, setName] = useState(initial?.name ?? "");
  const [bankAccountId, setBankAccountId] = useState(String(initial?.bank_account.id ?? ""));
  const [expenseAccountId, setExpenseAccountId] = useState(String(initial?.interest_expense_account.id ?? ""));
  const [paymentDay, setPaymentDay] = useState(String(initial?.payment_day ?? ""));
  const [firstMonth, setFirstMonth] = useState(initial?.first_payment_month ?? "");
  const [lastMonth, setLastMonth] = useState(
    initial ? addMonths(initial.first_payment_month, initial.payment_count - 1) : ""
  );
  const [principal, setPrincipal] = useState(String(initial?.principal ?? ""));
  const [openingDate, setOpeningDate] = useState(initial?.opening_date ?? localToday());
  const [terms, setTerms] = useState<TermDraft[]>(() => initialTerms(initial));

  // 追加のとき、1 つ目の条件は次の返済の月から使う
  const actualTerms = terms.map((term, i) => (i === 0 && !initial ? { ...term, startMonth: firstMonth } : term));
  const starts = actualTerms.map((term) => term.startMonth);
  const startsUnique = new Set(starts).size === starts.length;
  const coversFirst = starts.some((start) => start !== "" && start <= firstMonth);
  // 支払終了の月が空なら、毎月の額から完済の月を計算する。毎月の額が空の条件があると計算できない
  const paymentCount =
    isMonth(firstMonth) && isMonth(lastMonth) ? monthIndex(lastMonth) - monthIndex(firstMonth) + 1 : null;
  const needsLastMonth =
    lastMonth === "" &&
    actualTerms.some((term) => term.repaymentType === "level_payment" && digits(term.monthlyAmount) === "");
  const countValid =
    lastMonth === "" ? !needsLastMonth : paymentCount !== null && paymentCount >= 1 && paymentCount <= MAX_PAYMENT_COUNT;
  const isComplete =
    name.trim() &&
    bankAccountId &&
    expenseAccountId &&
    paymentDay &&
    isMonth(firstMonth) &&
    countValid &&
    isPositive(principal) &&
    openingDate &&
    actualTerms.every(isTermComplete) &&
    startsUnique &&
    coversFirst;

  const parents = expenseAccounts.filter((account) => account.parent_id === null);

  const changeTerm = (key: number, changes: Partial<TermDraft>) =>
    setTerms((current) => current.map((term) => (term.key === key ? { ...term, ...changes } : term)));

  return (
    <form
      className="flex flex-col gap-3"
      onSubmit={(e) => {
        e.preventDefault();
        if (!isComplete) return;

        onSubmit({
          name: name.trim(),
          bank_account_id: Number(bankAccountId),
          interest_expense_account_id: Number(expenseAccountId),
          payment_day: Number(paymentDay),
          first_payment_month: firstMonth,
          payment_count: paymentCount,
          principal: Number(digits(principal)),
          opening_date: openingDate,
          terms: actualTerms.map(toTermInput)
        });
      }}
    >
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
        <label className={labelClass}>
          <span className={labelTextClass}>名前</span>
          <input
            type="text"
            placeholder="住宅ローン・教育ローン など"
            value={name}
            maxLength={MAX_NAME_LENGTH}
            onChange={(e) => setName(e.target.value)}
            required
            className={inputClass}
          />
        </label>
        <label className={labelClass}>
          <span className={labelTextClass}>引き落とし口座</span>
          <select value={bankAccountId} onChange={(e) => setBankAccountId(e.target.value)} required className={inputClass}>
            <option value="">選んでください</option>
            {bankAccounts.map((account) => (
              <option key={account.id} value={account.id}>
                {account.name}
              </option>
            ))}
          </select>
        </label>
        <label className={labelClass}>
          <span className={labelTextClass}>残りの元金（円）</span>
          <input
            type="text"
            inputMode="numeric"
            placeholder="25000000"
            value={principal}
            onChange={(e) => setPrincipal(e.target.value)}
            required
            className={inputClass}
          />
        </label>
        <label className={labelClass}>
          <span className={labelTextClass}>いつの時点の残りか</span>
          <input
            type="date"
            value={openingDate}
            onChange={(e) => setOpeningDate(e.target.value)}
            required
            className={inputClass}
          />
        </label>
        <label className={labelClass}>
          <span className={labelTextClass}>{initial ? "支払開始の月（登録したとき）" : "支払開始の月（次の返済）"}</span>
          <input
            type="month"
            placeholder="2027-01"
            value={firstMonth}
            onChange={(e) => setFirstMonth(e.target.value)}
            required
            className={inputClass}
          />
        </label>
        <label className={labelClass}>
          <span className={labelTextClass}>
            支払終了の月（完済。空なら計算します）
            {paymentCount !== null && countValid && `・${paymentCount} 回`}
          </span>
          <input
            type="month"
            placeholder="2037-12"
            value={lastMonth}
            min={firstMonth || undefined}
            onChange={(e) => setLastMonth(e.target.value)}
            className={inputClass}
          />
        </label>
        <label className={labelClass}>
          <span className={labelTextClass}>返済日（休日は翌営業日）</span>
          <select value={paymentDay} onChange={(e) => setPaymentDay(e.target.value)} required className={inputClass}>
            <option value="">選んでください</option>
            {DAYS.map((day) => (
              <option key={day} value={day}>
                {day === 31 ? "31 日（月末）" : `${day} 日`}
              </option>
            ))}
          </select>
        </label>
        <label className={labelClass}>
          <span className={labelTextClass}>利息の科目</span>
          <select
            value={expenseAccountId}
            onChange={(e) => setExpenseAccountId(e.target.value)}
            required
            className={inputClass}
          >
            <option value="">選んでください</option>
            {parents.map((parent) => (
              <optgroup key={parent.id} label={parent.name}>
                <option value={parent.id}>{parent.name}</option>
                {expenseAccounts
                  .filter((account) => account.parent_id === parent.id)
                  .map((account) => (
                    <option key={account.id} value={account.id}>
                      {account.name}
                    </option>
                  ))}
              </optgroup>
            ))}
          </select>
        </label>
      </div>

      {initial && (
        <p className={noteClass}>残りの元金と支払開始の月は、このローンを zentoo に登録した時点のものです。返済が進んでも直しません。</p>
      )}

      <p className={noteClass}>
        支払終了の月は、全部返し終わる月です。空にすると、毎月の額で払い続けたときの完済の月を計算します。固定金利の期間があるときは、その終わりの月を、返済条件の「この金利で払う最後の月」に入れます。
      </p>

      {actualTerms.map((term, i) => (
        <TermFields
          key={term.key}
          term={term}
          number={i + 1}
          showStart={i > 0 || initial !== undefined}
          onChange={(changes) => changeTerm(term.key, changes)}
          onRemove={
            terms.length > 1 && (i > 0 || initial !== undefined)
              ? () => setTerms((current) => current.filter((t) => t.key !== term.key))
              : undefined
          }
        />
      ))}

      <div>
        <button
          type="button"
          onClick={() => setTerms((current) => [...current, emptyTerm(Math.max(...current.map((t) => t.key)) + 1)])}
          className={buttonClass}
        >
          返済条件を足す
        </button>
      </div>
      <p className={noteClass}>
        金利が変わるとき・利息だけの期間が終わるときは、「返済条件を足す」で、変わる月からの条件を入れます。前の条件は残しておいてください。
      </p>

      {needsLastMonth && (
        <p className="text-sm text-amber-700 dark:text-amber-300">支払終了の月か、すべての返済条件の毎月の額を入れてください。</p>
      )}
      {lastMonth !== "" && !countValid && isMonth(firstMonth) && (
        <p className="text-sm text-red-600 dark:text-red-400">
          支払終了の月は、支払開始の月から {MAX_PAYMENT_COUNT} 回（50 年）以内にしてください。
        </p>
      )}
      {!startsUnique && <p className="text-sm text-red-600 dark:text-red-400">返済条件の開始の月が重なっています。</p>}
      {initial && isMonth(firstMonth) && starts.every(isMonth) && !coversFirst && (
        <p className="text-sm text-red-600 dark:text-red-400">支払開始の月から使う返済条件がありません。</p>
      )}

      <div className="flex justify-end gap-2">
        <button type="button" onClick={onCancel} disabled={busy} className={buttonClass}>
          やめる
        </button>
        <button type="submit" disabled={busy || !isComplete} className={primaryButtonClass}>
          {busy ? "保存中..." : initial ? "保存" : "追加"}
        </button>
      </div>
    </form>
  );
}
