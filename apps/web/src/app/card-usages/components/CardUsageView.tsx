"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { localToday } from "@/lib/dates/localToday";
import { NON_RECEIVABLE_ASSET_TYPES, getAssetAccounts, type AssetAccount } from "@/lib/masters/assetAccounts";
import { periodLabel, shiftPeriod } from "@/lib/budgets/periods";
import { PERIOD_WEEK } from "@/lib/budgets/budgets";
import { createCardSetAside, getCardUsage, type CardUsage } from "@/lib/reports/cardUsages";

const LIABILITY_ELEMENT_TYPE = 2;
const DEPOSIT = 2;

type Loaded = {
  key: string;
  data?: CardUsage;
  error?: string;
};

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "from_account_not_found":
        return "出す元の口座が見つかりません。画面を再読み込みしてください。";
      case "to_account_not_found":
        return "入れる先の預金口座が見つかりません。画面を再読み込みしてください。";
      case "same_account":
        return "出す元と入れる先に、同じ口座は選べません。";
      case "receivable_requires_settlement":
        return "立替金の口座からは出せません。";
    }

    if (error.data?.errors?.length) {
      return error.data.errors.join(" / ");
    }
  }

  return "登録に失敗しました。時間をおいて再度お試しください。";
}

// 週（月曜〜日曜）ごとのカードの使用額と、その週の分の取り分け（現金を預金口座に入れた預入）
export default function CardUsageView() {
  const router = useRouter();
  const [today] = useState(localToday);
  // 週が終わってから取り分けるので、はじめは先週を出す
  const [date, setDate] = useState(() => shiftPeriod(today, PERIOD_WEEK, -1));
  const [reloadCount, setReloadCount] = useState(0);
  const [loaded, setLoaded] = useState<Loaded | null>(null);
  const [assetAccounts, setAssetAccounts] = useState<AssetAccount[]>([]);

  // 取り分けの入力。空の欄は、画面の初期値（まだ取り分けていない額・前回の口座）を使う
  const [journalDate, setJournalDate] = useState(today);
  const [fromAccountId, setFromAccountId] = useState("");
  const [toAccountId, setToAccountId] = useState("");
  // null のあいだは、まだ取り分けていない額を出す（空にしたときは空のまま）
  const [amount, setAmount] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const [formError, setFormError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const key = `${date}:${reloadCount}`;
  const loading = loaded?.key !== key;

  useEffect(() => {
    let cancelled = false;

    getAssetAccounts()
      .then((accounts) => {
        if (!cancelled) setAssetAccounts(accounts);
      })
      .catch(() => {});

    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    let cancelled = false;

    getCardUsage(date)
      .then((data) => {
        if (!cancelled) setLoaded({ key, data });
      })
      .catch((error) => {
        if (cancelled) return;

        if (error instanceof ApiError && error.status === 401) {
          router.replace("/login");
          return;
        }

        setLoaded({ key, error: "カードの使用額の取得に失敗しました。時間をおいて再度お試しください。" });
      });

    return () => {
      cancelled = true;
    };
  }, [key, date, router]);

  const data = loaded?.key === key ? loaded.data : undefined;
  const lastWeekDate = shiftPeriod(today, PERIOD_WEEK, -1);
  const isCurrentWeek = data ? data.week_start <= today && today <= data.week_end : false;
  const isLastWeek = data ? data.week_start <= lastWeekDate && lastWeekDate <= data.week_end : false;

  // 入力していない欄は、初期値で埋める
  const fromValue = fromAccountId || String(data?.defaults.from_account_id ?? "");
  const toValue = toAccountId || String(data?.defaults.to_account_id ?? "");
  // 金額の初期値は、入れる先の口座のまだ取り分けていない額（口座に残りが無ければ、全体の残り）
  const selectedBank = data?.banks.find((bank) => bank.account_id !== null && String(bank.account_id) === toValue);
  const defaultAmount = selectedBank && selectedBank.remaining > 0 ? selectedBank.remaining : (data?.remaining ?? 0);
  const amountValue = amount ?? (defaultAmount > 0 ? String(defaultAmount) : "");

  // 口座の「この口座に取り分ける」: 入れる先と金額を、その口座の残りにして、登録の欄へ移る
  const setAsideFor = (bankId: number, remaining: number) => {
    setToAccountId(String(bankId));
    setAmount(String(remaining));
    setNotice(null);
    setFormError(null);
    document.getElementById("set-aside-form")?.scrollIntoView({ behavior: "smooth", block: "start" });
  };

  const move = (step: number) => {
    setDate((current) => shiftPeriod(current, PERIOD_WEEK, step));
    setAmount(null);
    setNotice(null);
    setFormError(null);
  };

  const backToLastWeek = () => {
    setDate(lastWeekDate);
    setAmount(null);
    setNotice(null);
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!data) return;

    setSubmitting(true);
    setFormError(null);
    setNotice(null);

    try {
      await createCardSetAside({
        week_date: data.week_start,
        journal_date: journalDate,
        from_account_id: Number(fromValue),
        to_account_id: Number(toValue),
        amount: Number(amountValue)
      });

      setNotice(`${formatYen(Number(amountValue))} を取り分けとして登録しました。`);
      setAmount(null);
      setReloadCount((n) => n + 1);
    } catch (err) {
      if (err instanceof ApiError && err.status === 401) {
        router.replace("/login");
        return;
      }

      setFormError(errorMessage(err));
    } finally {
      setSubmitting(false);
    }
  };

  const journalsHref = (accountId: number) =>
    data
      ? `/journals?${new URLSearchParams({
          from: data.week_start,
          to: data.week_end,
          account: `${LIABILITY_ELEMENT_TYPE}:${accountId}`
        })}`
      : "/journals";

  const pagerClass = "rounded-md border border-black/15 px-3 py-1.5 text-sm dark:border-white/15";
  const inputClass =
    "rounded-md border border-black/15 px-3 py-2 text-sm focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 dark:border-white/15 dark:bg-black/20";
  const labelClass = "text-sm font-medium text-foreground";
  const hintClass = "text-xs text-black/50 dark:text-white/50";
  const cardClass =
    "flex flex-col gap-2 rounded-xl border border-black/10 bg-white px-4 py-3 shadow-sm dark:border-white/10 dark:bg-black/20";

  return (
    <div className="flex flex-col gap-4">
      <div className="flex items-center justify-between gap-2">
        <button type="button" className={pagerClass} onClick={() => move(-1)}>
          前の週
        </button>
        <div className="flex min-w-0 flex-col items-center">
          <span className="truncate text-sm font-medium">
            {data ? periodLabel(PERIOD_WEEK, data.week_start, data.week_end) : "読み込み中"}
          </span>
          {data && (
            <span className={hintClass}>{isCurrentWeek ? "今週（途中）" : isLastWeek ? "先週" : ""}</span>
          )}
          {data && !isLastWeek && (
            <button type="button" onClick={backToLastWeek} className="text-xs text-blue-600 underline dark:text-blue-400">
              先週に戻る
            </button>
          )}
        </div>
        <button type="button" className={pagerClass} onClick={() => move(1)}>
          次の週
        </button>
      </div>

      {loaded?.key === key && loaded.error && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          {loaded.error}
        </p>
      )}

      {loading && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>}

      {data && (
        <>
          <div className="flex flex-col gap-1 rounded-xl border border-black/10 bg-white px-4 py-4 shadow-sm dark:border-white/10 dark:bg-black/20">
            <span className="text-xs text-black/50 dark:text-white/50">まだ取り分けていない額</span>
            <span
              className={`text-2xl font-semibold tabular-nums ${data.remaining > 0 ? "text-amber-700 dark:text-amber-300" : ""}`}
            >
              {formatYen(data.remaining)}
            </span>
            <span className={hintClass}>
              使用額 {formatYen(data.usage_total)} − 取り分けた額 {formatYen(data.set_aside_total)}
            </span>
            {data.previous_remaining !== 0 && (
              <span className={hintClass}>
                前の週までの{data.previous_remaining > 0 ? "取り分け忘れ" : "取り分けすぎ"}{" "}
                {formatYen(Math.abs(data.previous_remaining))}
              </span>
            )}
          </div>

          <section className="flex flex-col gap-2">
            <h2 className="text-sm font-medium text-black/60 dark:text-white/60">引き落とし口座ごとの使用額</h2>
            {data.banks.length === 0 && (
              <p className="rounded-xl border border-dashed border-black/15 px-4 py-3 text-sm text-black/50 dark:border-white/15 dark:text-white/50">
                カードがありません。
              </p>
            )}
            {data.banks.map((bank) => (
              <div key={bank.account_id ?? "none"} className={cardClass}>
                <div className="flex items-baseline justify-between gap-2">
                  <span className="min-w-0 truncate text-sm font-medium">{bank.account_name ?? "引き落とし口座なし"}</span>
                  <span className="tabular-nums font-medium">{formatYen(bank.usage)}</span>
                </div>

                <ul className="flex flex-col divide-y divide-black/10 border-y border-black/10 dark:divide-white/10 dark:border-white/10">
                  {bank.cards.map((card) => (
                    <li key={card.account_id}>
                      <Link
                        href={journalsHref(card.account_id)}
                        className="flex items-baseline justify-between gap-2 py-2 pl-3 hover:bg-black/5 dark:hover:bg-white/5"
                      >
                        <span className="min-w-0 truncate text-sm">└ {card.account_name}</span>
                        <span className="text-sm tabular-nums">{formatYen(card.amount)}</span>
                      </Link>
                    </li>
                  ))}
                </ul>

                <div className="flex items-baseline justify-between gap-2 text-sm">
                  <span className="text-black/60 dark:text-white/60">取り分けた額 {formatYen(bank.set_aside)}</span>
                  <span
                    className={`tabular-nums ${bank.remaining > 0 ? "font-medium text-amber-700 dark:text-amber-300" : ""}`}
                  >
                    残り {formatYen(bank.remaining)}
                  </span>
                </div>
                {bank.previous_remaining !== 0 && (
                  <span className={hintClass}>
                    前の週までの{bank.previous_remaining > 0 ? "取り分け忘れ" : "取り分けすぎ"}{" "}
                    {formatYen(Math.abs(bank.previous_remaining))}
                  </span>
                )}
                {bank.account_id !== null && bank.remaining > 0 && (
                  <button
                    type="button"
                    onClick={() => setAsideFor(bank.account_id as number, bank.remaining)}
                    className="self-end rounded-md border border-blue-600 px-3 py-1 text-sm text-blue-700 dark:border-blue-400 dark:text-blue-300"
                  >
                    この口座に取り分ける
                  </button>
                )}
                {bank.account_id === null && (
                  <span className={hintClass}>
                    引き落とし設定の無いカードです。「口座・カード・科目・タグの管理」で引き落とし口座を設定してください。
                  </span>
                )}
              </div>
            ))}
            <span className={hintClass}>
              買った日がこの週の、カードで払った額です（電子マネーへのチャージを含む）。カードをタップすると、その週の仕訳一覧を開きます。取り分けは、入れた預金口座ごとに数えます。
            </span>
          </section>

          <section className="flex flex-col gap-2">
            <h2 className="text-sm font-medium text-black/60 dark:text-white/60">この週の分の取り分け</h2>
            {data.set_asides.length === 0 ? (
              <p className="rounded-xl border border-dashed border-black/15 px-4 py-3 text-sm text-black/50 dark:border-white/15 dark:text-white/50">
                まだありません。
              </p>
            ) : (
              <ul className="flex flex-col divide-y divide-black/10 rounded-xl border border-black/10 bg-white shadow-sm dark:divide-white/10 dark:border-white/10 dark:bg-black/20">
                {data.set_asides.map((setAside) => (
                  <li key={setAside.journal_id} className="flex items-baseline justify-between gap-2 px-4 py-3">
                    <span className="min-w-0 truncate text-sm">
                      {setAside.journal_date} {setAside.from_account_name} → {setAside.to_account_name}
                    </span>
                    <span className="tabular-nums">{formatYen(setAside.amount)}</span>
                  </li>
                ))}
              </ul>
            )}
          </section>

          <form id="set-aside-form" onSubmit={handleSubmit} className={`${cardClass} scroll-mt-4`}>
            <h2 className="text-base font-semibold">取り分けを登録</h2>

            {notice && (
              <p className="rounded-md bg-green-50 px-3 py-2 text-sm text-green-700 dark:bg-green-900/30 dark:text-green-300">
                {notice}
              </p>
            )}
            {formError && (
              <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
                {formError}
              </p>
            )}

            <div className="flex flex-col gap-1.5">
              <label htmlFor="set-aside-date" className={labelClass}>
                預け入れた日
              </label>
              <input
                id="set-aside-date"
                type="date"
                value={journalDate}
                onChange={(e) => setJournalDate(e.target.value)}
                required
                className={inputClass}
              />
            </div>

            <div className="grid grid-cols-2 gap-3">
              <div className="flex flex-col gap-1.5">
                <label htmlFor="set-aside-from" className={labelClass}>
                  出す元
                </label>
                <select
                  id="set-aside-from"
                  value={fromValue}
                  onChange={(e) => setFromAccountId(e.target.value)}
                  required
                  className={`${inputClass} min-w-0`}
                >
                  <option value="">選択</option>
                  {NON_RECEIVABLE_ASSET_TYPES.map((type) => (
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
              </div>
              <div className="flex flex-col gap-1.5">
                <label htmlFor="set-aside-to" className={labelClass}>
                  入れる先
                </label>
                <select
                  id="set-aside-to"
                  value={toValue}
                  onChange={(e) => {
                    // 金額は、選んだ口座の残りに合わせ直す
                    setToAccountId(e.target.value);
                    setAmount(null);
                  }}
                  required
                  className={`${inputClass} min-w-0`}
                >
                  <option value="">選択</option>
                  {assetAccounts
                    .filter((account) => account.payment_method_type === DEPOSIT)
                    .map((account) => (
                      <option key={account.id} value={account.id}>
                        {account.name}
                      </option>
                    ))}
                </select>
              </div>
            </div>

            <div className="flex flex-col gap-1.5">
              <label htmlFor="set-aside-amount" className={labelClass}>
                金額
              </label>
              <div className="relative">
                <span className="pointer-events-none absolute inset-y-0 left-3 flex items-center text-sm text-black/40 dark:text-white/40">
                  ¥
                </span>
                <input
                  id="set-aside-amount"
                  type="number"
                  min="1"
                  step="1"
                  inputMode="numeric"
                  value={amountValue}
                  onChange={(e) => setAmount(e.target.value)}
                  required
                  className={`${inputClass} w-full pl-7 text-right`}
                />
              </div>
              <span className={hintClass}>はじめは、入れる先の口座のまだ取り分けていない額が入ります。</span>
            </div>

            <button
              type="submit"
              disabled={submitting || !amountValue}
              className="inline-flex items-center justify-center rounded-md bg-blue-600 px-4 py-2 text-sm font-medium text-white transition-colors hover:bg-blue-700 disabled:cursor-not-allowed disabled:opacity-60"
            >
              {submitting ? "登録中..." : `${periodLabel(PERIOD_WEEK, data.week_start, data.week_end)} の分として登録`}
            </button>
            <span className={hintClass}>
              預入（出す元 → 預金口座）の振替を作り、この週の分の取り分けとして記録します。間違えたときは仕訳一覧で削除します。振替の画面から登録した預入は、取り分けに数えません。
            </span>
          </form>
        </>
      )}
    </div>
  );
}
