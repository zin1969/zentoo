"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { getAssetAccounts, type AssetAccount } from "@/lib/masters/assetAccounts";
import { createFundPurchases, getFundPurchaseDefaults, type FundPurchaseDefaults } from "@/lib/journals/fundPurchases";
import { localToday } from "@/lib/dates/localToday";

type Status = "idle" | "submitting" | "success" | "error";

const DEPOSIT = 2;
const SECURITIES = 4;

// 出す元にできる口座の種別。積立 NISA は証券口座（預り金）、iDeCo は預金口座から
const FROM_TYPES = [
  { value: SECURITIES, label: "証券口座（預り金）" },
  { value: DEPOSIT, label: "預金" }
];

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

function formatShortDate(value: string) {
  const [, month, day] = value.split("-").map(Number);
  return `${month}/${day}`;
}

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "from_account_not_found":
        return "出す元の口座が見つかりません。画面を再読み込みしてください。";
      case "fund_account_not_found":
        return "ファンドの口座が見つかりません。画面を再読み込みしてください。";
    }

    if (error.data?.errors?.length) {
      return error.data.errors.join(" / ");
    }
  }

  return "登録に失敗しました。時間をおいて再度お試しください。";
}

// 投資信託・iDeCo の積立。ファンドごとの購入金額を並べて入れ、ファンドごとの振替をまとめて登録する
export default function FundPurchaseForm() {
  const router = useRouter();
  const [date, setDate] = useState(localToday);
  const [fromAccountId, setFromAccountId] = useState("");
  // ファンドの口座 ID ごとの金額（入力中の文字列）
  const [amounts, setAmounts] = useState<Record<number, string>>({});

  const [assetAccounts, setAssetAccounts] = useState<AssetAccount[]>([]);
  const [defaults, setDefaults] = useState<FundPurchaseDefaults | null>(null);
  const [status, setStatus] = useState<Status>("idle");
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;

    Promise.all([getAssetAccounts(), getFundPurchaseDefaults()])
      .then(([accounts, latest]) => {
        if (cancelled) return;

        setAssetAccounts(accounts);
        setDefaults(latest);
        // 前回の出す元と、ファンドごとの前回の金額を初期値にする（毎月は確かめて直すだけにする）
        if (latest.from_account_id) setFromAccountId(String(latest.from_account_id));
        setAmounts(
          Object.fromEntries(
            latest.funds.map((fund) => [fund.account_id, fund.last_amount ? String(fund.last_amount) : ""])
          )
        );
      })
      .catch((e) => {
        if (cancelled) return;

        if (e instanceof ApiError && e.status === 401) {
          router.replace("/login");
          return;
        }

        setError("口座の取得に失敗しました。時間をおいて再度お試しください。");
      });

    return () => {
      cancelled = true;
    };
  }, [router]);

  const funds = defaults?.funds ?? [];
  const purchases = funds
    .map((fund) => ({ account_id: fund.account_id, amount: Number(amounts[fund.account_id]) || 0 }))
    .filter((purchase) => purchase.amount > 0);
  const total = purchases.reduce((sum, purchase) => sum + purchase.amount, 0);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setStatus("submitting");
    setError(null);
    setNotice(null);

    try {
      const result = await createFundPurchases({
        journal_date: date,
        from_account_id: Number(fromAccountId),
        purchases
      });

      setStatus("success");
      setNotice(`${result.journal_ids.length} 件の積立を登録しました（合計 ${formatYen(total)}）。`);
    } catch (err) {
      if (err instanceof ApiError && err.status === 401) {
        router.replace("/login");
        return;
      }

      setStatus("error");
      setError(errorMessage(err));
    }
  };

  const isSubmitting = status === "submitting";
  const inputClass =
    "rounded-md border border-black/15 px-3 py-2 text-sm focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 dark:border-white/15 dark:bg-black/20";
  const labelClass = "text-sm font-medium text-foreground";
  const hintClass = "text-xs text-black/50 dark:text-white/50";

  return (
    <form
      onSubmit={handleSubmit}
      className="flex w-full flex-col gap-5 rounded-xl border border-black/10 bg-white p-6 shadow-sm dark:border-white/10 dark:bg-black/20"
    >
      {notice && (
        <p className="rounded-md bg-green-50 px-3 py-2 text-sm text-green-700 dark:bg-green-900/30 dark:text-green-300">
          {notice}
        </p>
      )}

      {error && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          {error}
        </p>
      )}

      <div className="flex flex-col gap-1.5">
        <label htmlFor="fund-date" className={labelClass}>
          日付（買付日）
        </label>
        <input
          id="fund-date"
          type="date"
          value={date}
          onChange={(e) => setDate(e.target.value)}
          required
          className={inputClass}
        />
      </div>

      <div className="flex flex-col gap-1.5">
        <label htmlFor="fund-from" className={labelClass}>
          出す元
        </label>
        <select
          id="fund-from"
          value={fromAccountId}
          onChange={(e) => setFromAccountId(e.target.value)}
          required
          className={inputClass}
        >
          <option value="">出す元を選択</option>
          {FROM_TYPES.map((type) => (
            <optgroup key={type.value} label={type.label}>
              {assetAccounts
                .filter((account) => account.payment_method_type === type.value)
                .map((account) => (
                  <option key={account.id} value={account.id}>
                    {account.name}
                  </option>
                ))}
            </optgroup>
          ))}
        </select>
        <span className={hintClass}>積立 NISA は証券口座（預り金）、iDeCo は引き落とされる預金口座を選びます。</span>
      </div>

      <div className="flex flex-col gap-2">
        <span className={labelClass}>ファンドごとの購入金額</span>
        {defaults && funds.length === 0 && (
          <p className={hintClass}>
            ファンドの口座がありません。「口座・カード・科目・タグの管理」で、種別「投資」・区分「投資信託・年金」の口座をファンドごとに作ってください。
          </p>
        )}
        {funds.map((fund) => (
          <div
            key={fund.account_id}
            className="flex flex-col gap-1 rounded-lg border border-black/10 p-3 dark:border-white/10"
          >
            <div className="flex items-center gap-2">
              <label htmlFor={`fund-${fund.account_id}`} className="min-w-0 flex-1 truncate text-sm">
                {fund.account_name}
              </label>
              <div className="relative w-32 shrink-0">
                <span className="pointer-events-none absolute inset-y-0 left-2.5 flex items-center text-sm text-black/40 dark:text-white/40">
                  ¥
                </span>
                <input
                  id={`fund-${fund.account_id}`}
                  type="number"
                  min="0"
                  step="1"
                  inputMode="numeric"
                  value={amounts[fund.account_id] ?? ""}
                  onChange={(e) => setAmounts((current) => ({ ...current, [fund.account_id]: e.target.value }))}
                  className={`${inputClass} w-full pl-6 text-right`}
                />
              </div>
            </div>
            {fund.last_amount !== null && fund.last_date && (
              <span className={hintClass}>
                前回 {formatShortDate(fund.last_date)} {formatYen(fund.last_amount)}
              </span>
            )}
          </div>
        ))}
        <span className={hintClass}>今回買わないファンドは、空か 0 にします（登録しません）。</span>
      </div>

      <div className="flex items-baseline justify-between">
        <span className="text-sm text-black/55 dark:text-white/55">合計（出す元から出る額）</span>
        <span className="text-base font-semibold tabular-nums">{formatYen(total)}</span>
      </div>

      <button
        type="submit"
        disabled={isSubmitting || purchases.length === 0 || !fromAccountId}
        className="mt-2 inline-flex items-center justify-center rounded-md bg-blue-600 px-4 py-2 text-sm font-medium text-white transition-colors hover:bg-blue-700 disabled:cursor-not-allowed disabled:opacity-60"
      >
        {isSubmitting ? "登録中..." : `${purchases.length} 件の積立を登録`}
      </button>

      <p className={hintClass}>
        ファンドごとに「出す元 → ファンド」の振替を作ります。間違えたときは
        <Link href="/journals" className="underline">
          仕訳一覧
        </Link>
        で 1 件ずつ修正・削除します。銀行から証券口座への入金は、今までどおり「振替」（決まった振替）で登録します。
      </p>
    </form>
  );
}
