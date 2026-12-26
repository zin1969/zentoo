"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import type { AssetAccount } from "@/lib/masters/assetAccounts";
import { getExpenseAccounts, type ExpenseAccount } from "@/lib/masters/expenseAccounts";
import { createTransferJournal } from "@/lib/journals/transferJournals";
import { createJournalEntry } from "@/app/journal-entries/actions/createJournalEntry";
import { localToday } from "@/lib/dates/localToday";
import DateInput from "@/app/components/DateInput";

// 入れる: ほかの口座（初期値は現金）→ この口座。出す: この口座 → ほかの口座。払う: この口座から費用を払う（口座振替）
export type LedgerEntryMode = "in" | "out" | "pay";

const CASH = 1;
const DEPOSIT = 2;
const E_MONEY = 3;
const SECURITIES = 4;
// 通帳から振替の相手に選べる口座の種別（立替金は精算、ポイント・投資はそれぞれの画面で入れる）
const COUNTERPART_TYPES = [CASH, DEPOSIT, E_MONEY, SECURITIES];
const EXPENSE_ELEMENT_TYPE = 5;
const ASSET_ELEMENT_TYPE = 1;

const TITLES: Record<LedgerEntryMode, string> = {
  in: "この口座に入れる（預け入れ・振替）",
  out: "この口座から出す（引き出し・振替・チャージ）",
  pay: "この口座から払う（公共料金などの口座振替）"
};

type Props = {
  account: { id: number; name: string };
  // 本人の資産の口座（振替の相手の候補）
  assetAccounts: AssetAccount[];
  mode: LedgerEntryMode;
  // 初期値の金額（残高不足の警告から開いたときは、足りない額）
  initialAmount?: number;
  // 残高不足の警告から開いたときの、足りなくなる日（「12/27 までに」）
  deadline?: string;
  onDone: (date: string) => void;
  onCancel: () => void;
};

function formatDate(date: string) {
  return date.slice(5).replace("-", "/");
}

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "from_account_not_found":
      case "to_account_not_found":
      case "account_not_found":
        return "口座か科目が見つかりません。画面を再読み込みしてください。";
      case "same_account":
        return "同じ口座は選べません。";
      case "unbalanced_journal":
        return "金額が正しくありません。";
    }

    if (error.data?.errors?.length) return error.data.errors.join(" / ");
  }

  return "登録に失敗しました。時間をおいて再度お試しください。";
}

// 通帳の上に開く、小さな入力欄（M39）。振替（入れる・出す）か、1 明細のお買い物（払う）で登録する
export default function LedgerEntryPanel({ account, assetAccounts, mode, initialAmount, deadline, onDone, onCancel }: Props) {
  const router = useRouter();
  const counterparts = assetAccounts.filter(
    (a) => a.id !== account.id && COUNTERPART_TYPES.includes(a.payment_method_type)
  );
  const defaultCounterpart = counterparts.find((a) => a.payment_method_type === CASH) ?? counterparts[0];

  const [date, setDate] = useState(localToday);
  const [amount, setAmount] = useState(initialAmount ? String(initialAmount) : "");
  const [counterpartId, setCounterpartId] = useState(defaultCounterpart ? String(defaultCounterpart.id) : "");
  const [description, setDescription] = useState("");
  const [expenseAccounts, setExpenseAccounts] = useState<ExpenseAccount[] | null>(null);
  const [expenseAccountId, setExpenseAccountId] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (mode !== "pay") return;

    let cancelled = false;
    getExpenseAccounts()
      .then((data) => {
        if (!cancelled) setExpenseAccounts(data);
      })
      .catch(() => {
        if (!cancelled) setError("科目の取得に失敗しました。時間をおいて再度お試しください。");
      });

    return () => {
      cancelled = true;
    };
  }, [mode]);

  const amountValue = /^\d+$/.test(amount.trim()) ? Number(amount) : 0;
  const ready =
    date !== "" &&
    amountValue > 0 &&
    (mode === "pay" ? expenseAccountId !== "" && description.trim() !== "" : counterpartId !== "");

  // 親の科目の下に子科目を並べる。親の科目そのもの（「〇〇のまま」）も選べる。親が一覧に無い科目は、親として並べる
  const hasAccount = (id: number | null) => id !== null && (expenseAccounts ?? []).some((a) => a.id === id);
  const parents = (expenseAccounts ?? []).filter((a) => !hasAccount(a.parent_id));
  const childrenOf = (parentId: number) => (expenseAccounts ?? []).filter((a) => a.parent_id === parentId);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!ready) return;

    setSubmitting(true);
    setError(null);

    try {
      if (mode === "pay") {
        await createJournalEntry({
          date,
          store_name: description.trim(),
          debits: [
            {
              element_type: EXPENSE_ELEMENT_TYPE,
              account_id: Number(expenseAccountId),
              amount: amountValue,
              item_name: description.trim()
            }
          ],
          credits: [
            { element_type: ASSET_ELEMENT_TYPE, payment_method_type: DEPOSIT, account_id: account.id, amount: amountValue }
          ]
        });
      } else {
        const other = Number(counterpartId);
        await createTransferJournal({
          journal_date: date,
          from_type: "asset",
          from_account_id: mode === "in" ? other : account.id,
          to_account_id: mode === "in" ? account.id : other,
          amount: amountValue,
          description: description.trim()
        });
      }

      onDone(date);
    } catch (err) {
      if (err instanceof ApiError && err.status === 401) {
        router.replace("/login");
        return;
      }

      setError(errorMessage(err));
      setSubmitting(false);
    }
  };

  const inputClass =
    "min-w-0 flex-1 rounded-md border border-black/15 px-3 py-2 text-sm focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 dark:border-white/15 dark:bg-black/20";
  const labelClass = "w-20 shrink-0 text-xs text-black/55 dark:text-white/55";

  return (
    <form
      onSubmit={handleSubmit}
      className="flex flex-col gap-3 rounded-xl border border-blue-300 bg-blue-50/50 px-4 py-4 lg:max-w-md dark:border-blue-800 dark:bg-blue-950/20"
    >
      <div className="flex flex-col gap-0.5">
        <h2 className="text-sm font-semibold text-foreground">{TITLES[mode]}</h2>
        <span className="text-xs text-black/55 dark:text-white/55">{account.name}</span>
        {deadline && (
          <span className="text-xs font-medium text-red-700 dark:text-red-300">
            {formatDate(deadline)} までに入れると、残高が足ります。
          </span>
        )}
      </div>

      <div className="flex items-center gap-2">
        <span className={labelClass}>日付</span>
        <DateInput
          label="日付"
          value={date}
          onChange={setDate}
          required
        />
      </div>

      <label className="flex items-center gap-2">
        <span className={labelClass}>金額</span>
        <input
          type="text"
          inputMode="numeric"
          value={amount}
          onChange={(e) => setAmount(e.target.value)}
          placeholder="0"
          autoFocus
          className={`${inputClass} text-right tabular-nums`}
        />
      </label>

      {mode === "pay" ? (
        <>
          <label className="flex items-center gap-2">
            <span className={labelClass}>支払い先</span>
            <input
              type="text"
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              placeholder="電気代、家賃など"
              className={inputClass}
            />
          </label>
          <label className="flex items-center gap-2">
            <span className={labelClass}>科目</span>
            <select value={expenseAccountId} onChange={(e) => setExpenseAccountId(e.target.value)} className={inputClass}>
              <option value="">{expenseAccounts === null ? "読み込み中..." : "選んでください"}</option>
              {parents.map((parent) => (
                <optgroup key={parent.id} label={parent.name}>
                  <option value={parent.id}>{parent.name}</option>
                  {childrenOf(parent.id).map((child) => (
                    <option key={child.id} value={child.id}>
                      {child.name}
                    </option>
                  ))}
                </optgroup>
              ))}
            </select>
          </label>
          <p className="text-xs text-black/50 dark:text-white/50">
            明細が多いもの、税抜（外税）・値引き・タグのあるものは、
            <Link href="/journal-entries" className="underline underline-offset-2">
              お買い物登録
            </Link>
            で入れてください。
          </p>
        </>
      ) : (
        <>
          <label className="flex items-center gap-2">
            <span className={labelClass}>{mode === "in" ? "どこから" : "どこへ"}</span>
            <select value={counterpartId} onChange={(e) => setCounterpartId(e.target.value)} className={inputClass}>
              {counterparts.length === 0 && <option value="">口座がありません</option>}
              {counterparts.map((a) => (
                <option key={a.id} value={a.id}>
                  {a.name}
                </option>
              ))}
            </select>
          </label>
          <label className="flex items-center gap-2">
            <span className={labelClass}>摘要</span>
            <input
              type="text"
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              placeholder="空なら「預入」「引き出し」など"
              className={inputClass}
            />
          </label>
        </>
      )}

      {error && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">{error}</p>
      )}

      <div className="flex justify-end gap-2">
        <button
          type="button"
          onClick={onCancel}
          className="rounded-md border border-black/15 px-4 py-2 text-sm text-foreground dark:border-white/15"
        >
          やめる
        </button>
        <button
          type="submit"
          disabled={!ready || submitting}
          className="rounded-md bg-blue-600 px-4 py-2 text-sm font-medium text-white disabled:opacity-40"
        >
          {submitting ? "登録中..." : "登録する"}
        </button>
      </div>
    </form>
  );
}
