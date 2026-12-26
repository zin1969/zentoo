"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import AvailableMoneyCard from "@/app/components/AvailableMoneyCard";
import DateInput from "@/app/components/DateInput";
import { createJournalEntry } from "@/app/journal-entries/actions/createJournalEntry";
import { ApiError } from "@/lib/api/apiFetch";
import { localToday } from "@/lib/dates/localToday";
import { journalListUrlOfDay } from "@/lib/journals/journalListUrl";
import { getJournal } from "@/lib/journals/journals";
import { getAssetAccounts, POINT_ASSET_TYPE } from "@/lib/masters/assetAccounts";
import { getExpenseAccounts, type ExpenseAccount } from "@/lib/masters/expenseAccounts";
import { getLiabilityAccounts, isPayableLiability, PAYMENT_METHOD_PAY_LATER } from "@/lib/masters/liabilityAccounts";
import { getUncategorizedExpenses } from "@/lib/reports/uncategorizedExpenses";

const EXPENSE_ELEMENT_TYPE = 5;
const CASH = 1;
const E_MONEY = 3;
// 払い方に出す口座の種別（お買い物登録と同じ）
const PAYMENT_ASSET_TYPES: number[] = [CASH, E_MONEY, POINT_ASSET_TYPE];
// 前回の払い方を、この端末に覚えておく
const STORAGE_KEY = "zentoo:quick-entry-payment";

type Payment = {
  // 資産と負債は別テーブルで ID が重なるため、「element_type-ID」で区別する
  key: string;
  id: number;
  name: string;
  element_type: number;
  payment_method_type: number;
  // 口座から直接引き落とされるカードだけ、登録のあとに引き落とし日を出す
  bankDebit: boolean;
};

type Masters = {
  payments: Payment[];
  expenseAccounts: ExpenseAccount[];
  // 「未分類」の科目。見つからなければ null（科目を選んでもらう）
  uncategorizedId: number | null;
};

type Saved = {
  journalId: number;
  date: string;
  amount: number;
  paymentName: string;
  // カード払いの引き落とし日（取れたときだけ）
  paymentDate: string | null;
};

function rememberedPayment() {
  try {
    return window.localStorage.getItem(STORAGE_KEY);
  } catch {
    return null;
  }
}

function rememberPayment(key: string) {
  try {
    window.localStorage.setItem(STORAGE_KEY, key);
  } catch {
    // プライベートブラウズなどで使えないときは、覚えない
  }
}

async function loadMasters(): Promise<Masters> {
  const [assets, liabilities, expenseAccounts, uncategorized] = await Promise.all([
    getAssetAccounts(),
    getLiabilityAccounts(),
    getExpenseAccounts(),
    getUncategorizedExpenses()
  ]);

  return {
    payments: [
      ...assets
        .filter((a) => PAYMENT_ASSET_TYPES.includes(a.payment_method_type))
        .map((a) => ({ ...a, bankDebit: false })),
      // 請求書の後払いは期日が要るので、お買い物登録で入れる
      ...liabilities
        .filter((a) => isPayableLiability(a) && a.payment_method_type !== PAYMENT_METHOD_PAY_LATER)
        .map((a) => ({ ...a, bankDebit: !a.paid_by_card }))
    ].map(({ id, name, element_type, payment_method_type, bankDebit }) => ({
      key: `${element_type}-${id}`,
      id,
      name,
      element_type,
      payment_method_type,
      bankDebit
    })),
    expenseAccounts,
    uncategorizedId: uncategorized.account_id
  };
}

// 「1,280」や全角の数字も受け付ける。1 円以上の整数でなければ 0
function parseAmount(text: string) {
  const normalized = text.normalize("NFKC").replace(/[,\s¥]/g, "");
  return /^\d+$/.test(normalized) ? Number(normalized) : 0;
}

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

// "2027-01-27" → "1/27"
function formatDate(date: string) {
  const [, month, day] = date.split("-");
  return `${Number(month)}/${Number(day)}`;
}

function isUnauthorized(error: unknown) {
  return error instanceof ApiError && error.status === 401;
}

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "account_not_found":
        return "払い方か科目が見つかりません。画面を再読み込みしてください。";
      case "credit_card_setting_not_found":
        return "カードの引き落とし設定が見つかりません。「設定」の「カード」を確かめてください。";
    }

    if (error.data?.errors?.length) return error.data.errors.join(" / ");
  }

  return "登録に失敗しました。時間をおいて再度お試しください。";
}

// カード払いの引き落とし日。引き落としの予定は登録のときに自動でできる
async function findPaymentDate(journalId: number) {
  const journal = await getJournal(journalId);
  if (journal.direct_debit_journal_id === null) return null;

  return (await getJournal(journal.direct_debit_journal_id)).journal_date;
}

// かんたん入力（M56）。金額と払い方だけで支出を登録する。科目を選ばなければ「未分類」に入れて、あとで仕訳一覧から直す
export default function QuickEntryForm() {
  const router = useRouter();
  const [masters, setMasters] = useState<Masters | null>(null);
  const [amount, setAmount] = useState("");
  const [paymentKey, setPaymentKey] = useState("");
  const [date, setDate] = useState(localToday);
  const [storeName, setStoreName] = useState("");
  const [expenseAccountId, setExpenseAccountId] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState<Saved | null>(null);
  const amountInput = useRef<HTMLInputElement>(null);

  useEffect(() => {
    let cancelled = false;

    loadMasters()
      .then((result) => {
        if (cancelled) return;

        setMasters(result);
        // 前回の払い方。もう無ければ（ほかの人の端末だったときも）選び直してもらう
        const remembered = rememberedPayment();
        if (remembered && result.payments.some((p) => p.key === remembered)) {
          setPaymentKey((current) => current || remembered);
        }
      })
      .catch((err) => {
        if (cancelled) return;

        if (isUnauthorized(err)) {
          router.replace("/login");
          return;
        }

        setError("払い方の取得に失敗しました。時間をおいて再度お試しください。");
      });

    return () => {
      cancelled = true;
    };
  }, [router]);

  const amountValue = parseAmount(amount);
  const payment = masters?.payments.find((p) => p.key === paymentKey);
  const accountId = expenseAccountId ? Number(expenseAccountId) : (masters?.uncategorizedId ?? null);
  const needsCategory = masters !== null && masters.uncategorizedId === null;
  const ready = amountValue > 0 && payment !== undefined && date !== "" && accountId !== null;

  // 親の科目の下に子科目を並べる。親の科目そのものも選べる。「未分類」は空の選択肢で選ぶので出さない
  const expenseAccounts = (masters?.expenseAccounts ?? []).filter((a) => a.id !== masters?.uncategorizedId);
  const parents = expenseAccounts.filter((a) => !expenseAccounts.some((p) => p.id === a.parent_id));

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!ready || !payment || accountId === null || submitting) return;

    setSubmitting(true);
    setError(null);
    setSaved(null);

    try {
      const { journal_id: journalId } = await createJournalEntry({
        date,
        store_name: storeName.trim() || null,
        debits: [{ element_type: EXPENSE_ELEMENT_TYPE, account_id: accountId, amount: amountValue }],
        credits: [
          {
            element_type: payment.element_type,
            payment_method_type: payment.payment_method_type,
            account_id: payment.id,
            amount: amountValue
          }
        ]
      });

      rememberPayment(payment.key);
      setSaved({ journalId, date, amount: amountValue, paymentName: payment.name, paymentDate: null });
      // 払い方と日付は、続けて入れるときのために残す
      setAmount("");
      setStoreName("");
      setExpenseAccountId("");

      if (payment.bankDebit) {
        findPaymentDate(journalId)
          .then((paymentDate) => {
            setSaved((current) => (current?.journalId === journalId ? { ...current, paymentDate } : current));
          })
          .catch(() => {
            // 登録はできているので、引き落とし日が取れなくても画面には出さない
          });
      }
    } catch (err) {
      if (isUnauthorized(err)) {
        router.replace("/login");
        return;
      }

      setError(errorMessage(err));
    } finally {
      setSubmitting(false);
    }
  };

  const inputClass =
    "w-full rounded-md border border-black/15 px-3 py-2 text-base focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 dark:border-white/15 dark:bg-black/20";
  const labelClass = "text-sm font-medium text-foreground";

  return (
    <>
      {saved && (
        <>
          <section
            role="status"
            className="flex flex-col gap-2 rounded-xl border border-green-300 bg-green-50 px-4 py-3 text-sm text-green-800 dark:border-green-800 dark:bg-green-950/40 dark:text-green-200"
          >
            <p>
              登録しました: <span className="font-semibold tabular-nums">{formatYen(saved.amount)}</span>（
              {saved.paymentName}
              {saved.paymentDate && `、引き落とし ${formatDate(saved.paymentDate)}`}）
            </p>
            <div className="flex flex-wrap gap-4">
              <button
                type="button"
                onClick={() => amountInput.current?.focus()}
                className="font-medium underline underline-offset-2"
              >
                続けて入れる
              </button>
              <Link href={`/journal-entries/${saved.journalId}/edit`} className="font-medium underline underline-offset-2">
                くわしく直す
              </Link>
              <Link href={journalListUrlOfDay(saved.date)} className="font-medium underline underline-offset-2">
                この日の仕訳を見る
              </Link>
            </div>
          </section>
          {/* 登録するたびに作り直して、使えるお金を取り直す */}
          <AvailableMoneyCard key={saved.journalId} />
        </>
      )}

      <form
        onSubmit={handleSubmit}
        className="flex flex-col gap-5 rounded-xl border border-black/10 bg-white p-6 shadow-sm dark:border-white/10 dark:bg-black/20"
      >
        {error && (
          <p
            role="alert"
            className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300"
          >
            {error}
          </p>
        )}

        <div className="flex flex-col gap-1.5">
          <label htmlFor="quick-amount" className={labelClass}>
            金額
          </label>
          <div className="relative">
            <span className="pointer-events-none absolute inset-y-0 left-3 flex items-center text-xl text-black/40 dark:text-white/40">
              ¥
            </span>
            <input
              id="quick-amount"
              ref={amountInput}
              type="text"
              inputMode="numeric"
              autoComplete="off"
              autoFocus
              value={amount}
              onChange={(e) => setAmount(e.target.value)}
              placeholder="0"
              className={`${inputClass} pl-9 text-right text-2xl font-semibold tabular-nums`}
            />
          </div>
          {amount.trim() !== "" && amountValue === 0 && (
            <p className="text-xs text-red-700 dark:text-red-300">1 円以上の数字を入れてください。</p>
          )}
        </div>

        <fieldset className="flex flex-col gap-1.5">
          <legend className={`${labelClass} mb-1.5`}>払い方</legend>
          {masters === null ? (
            !error && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>
          ) : masters.payments.length === 0 ? (
            <p className="text-sm text-black/60 dark:text-white/60">
              払い方がありません。先に
              <Link href="/accounts/assets" className="text-blue-600 underline underline-offset-2 dark:text-blue-400">
                口座
              </Link>
              を作ってください。
            </p>
          ) : (
            <div className="flex flex-wrap gap-2">
              {masters.payments.map((p) => (
                <label
                  key={p.key}
                  className={`cursor-pointer rounded-full border px-4 py-2 text-sm has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-blue-500 ${
                    p.key === paymentKey
                      ? "border-blue-600 bg-blue-600 font-medium text-white"
                      : "border-black/15 text-foreground dark:border-white/20"
                  }`}
                >
                  <input
                    type="radio"
                    name="payment"
                    value={p.key}
                    checked={p.key === paymentKey}
                    onChange={() => setPaymentKey(p.key)}
                    className="sr-only"
                  />
                  {p.name}
                </label>
              ))}
            </div>
          )}
        </fieldset>

        <div className="flex flex-col gap-1.5">
          <label htmlFor="quick-date" className={labelClass}>
            日付
          </label>
          <DateInput id="quick-date" label="日付" value={date} onChange={setDate} required />
        </div>

        {needsCategory && (
          <p className="text-xs text-black/60 dark:text-white/60">
            科目「未分類」が見つからないので、下で科目を選んでください。
          </p>
        )}
        <details open={needsCategory || undefined} className="text-sm">
          <summary className="cursor-pointer text-blue-600 dark:text-blue-400">
            {needsCategory ? "お店・科目を入れる" : "お店・科目も入れる（任意）"}
          </summary>
          <div className="mt-3 flex flex-col gap-4">
            <label className="flex flex-col gap-1.5">
              <span className={labelClass}>お店</span>
              <input
                type="text"
                value={storeName}
                onChange={(e) => setStoreName(e.target.value)}
                className={inputClass}
              />
            </label>
            <label className="flex flex-col gap-1.5">
              <span className={labelClass}>科目</span>
              <select
                value={expenseAccountId}
                onChange={(e) => setExpenseAccountId(e.target.value)}
                className={inputClass}
              >
                <option value="">{needsCategory ? "選んでください" : "あとで選ぶ（未分類）"}</option>
                {parents.map((parent) => (
                  <optgroup key={parent.id} label={parent.name}>
                    <option value={parent.id}>{parent.name}</option>
                    {expenseAccounts
                      .filter((a) => a.parent_id === parent.id)
                      .map((child) => (
                        <option key={child.id} value={child.id}>
                          {child.name}
                        </option>
                      ))}
                  </optgroup>
                ))}
              </select>
            </label>
          </div>
        </details>

        <button
          type="submit"
          disabled={!ready || submitting}
          className="rounded-md bg-blue-600 px-4 py-3 text-base font-medium text-white disabled:cursor-not-allowed disabled:opacity-40"
        >
          {submitting ? "登録中..." : "登録する"}
        </button>

        <p className="text-xs text-black/50 dark:text-white/50">
          分割払い・後払い・立て替え・値引き・明細のあるものは、
          <Link href="/journal-entries" className="underline underline-offset-2">
            お買い物登録
          </Link>
          で入れてください。
        </p>
      </form>
    </>
  );
}
