"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { localToday } from "@/lib/dates/localToday";
import { periodLabel, shiftPeriod } from "@/lib/budgets/periods";
import { PERIOD_WEEK } from "@/lib/budgets/budgets";
import { getCardUsage, type CardUsage } from "@/lib/reports/cardUsages";

const LIABILITY_ELEMENT_TYPE = 2;

type Loaded = {
  date: string;
  data?: CardUsage;
  error?: string;
};

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

// 週（月曜〜日曜）ごとの、引き落とし口座ごと・カードごとの使用額
export default function CardUsageView() {
  const router = useRouter();
  const [today] = useState(localToday);
  const lastWeekDate = shiftPeriod(today, PERIOD_WEEK, -1);
  // 前の週に使った額を集計するので、はじめは先週を出す
  const [date, setDate] = useState(lastWeekDate);
  const [loaded, setLoaded] = useState<Loaded | null>(null);

  const loading = loaded?.date !== date;

  useEffect(() => {
    let cancelled = false;

    getCardUsage(date)
      .then((data) => {
        if (!cancelled) setLoaded({ date, data });
      })
      .catch((error) => {
        if (cancelled) return;

        if (error instanceof ApiError && error.status === 401) {
          router.replace("/login");
          return;
        }

        setLoaded({ date, error: "カードの使用額の取得に失敗しました。時間をおいて再度お試しください。" });
      });

    return () => {
      cancelled = true;
    };
  }, [date, router]);

  const data = loaded?.date === date ? loaded.data : undefined;
  const isCurrentWeek = data ? data.week_start <= today && today <= data.week_end : false;
  const isLastWeek = data ? data.week_start <= lastWeekDate && lastWeekDate <= data.week_end : false;

  const journalsHref = (cardId: number) =>
    data
      ? `/journals?${new URLSearchParams({
          from: data.week_start,
          to: data.week_end,
          account: `${LIABILITY_ELEMENT_TYPE}:${cardId}`
        })}`
      : "/journals";

  const pagerClass = "rounded-md border border-black/15 px-3 py-1.5 text-sm dark:border-white/15";
  const hintClass = "text-xs text-black/50 dark:text-white/50";

  return (
    <div className="flex flex-col gap-4">
      <div className="flex items-center justify-between gap-2 lg:max-w-md">
        <button type="button" className={pagerClass} onClick={() => setDate((d) => shiftPeriod(d, PERIOD_WEEK, -1))}>
          前の週
        </button>
        <div className="flex min-w-0 flex-col items-center">
          <span className="truncate text-sm font-medium">
            {data ? periodLabel(PERIOD_WEEK, data.week_start, data.week_end) : "読み込み中"}
          </span>
          {data && <span className={hintClass}>{isCurrentWeek ? "今週（途中）" : isLastWeek ? "先週" : ""}</span>}
          {data && !isLastWeek && (
            <button
              type="button"
              onClick={() => setDate(lastWeekDate)}
              className="text-xs text-blue-600 underline dark:text-blue-400"
            >
              先週に戻る
            </button>
          )}
        </div>
        <button type="button" className={pagerClass} onClick={() => setDate((d) => shiftPeriod(d, PERIOD_WEEK, 1))}>
          次の週
        </button>
      </div>

      {loaded?.date === date && loaded.error && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          {loaded.error}
        </p>
      )}

      {loading && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>}

      {data && (
        <>
          <div className="flex flex-col gap-1 rounded-xl border border-black/10 bg-white px-4 py-4 shadow-sm dark:border-white/10 dark:bg-black/20">
            <span className="text-xs text-black/50 dark:text-white/50">全カードの合計</span>
            <span className="text-2xl font-semibold tabular-nums">{formatYen(data.total)}</span>
          </div>

          {data.banks.length === 0 && data.paid_by_cards.length === 0 && (
            <p className="rounded-xl border border-dashed border-black/15 px-4 py-8 text-center text-sm text-black/50 dark:border-white/15 dark:text-white/50">
              カードがありません。
            </p>
          )}

          <div className="flex flex-col gap-4 lg:grid lg:grid-cols-2 lg:items-start">
            {data.banks.map((bank) => (
              <section
                key={bank.account_id ?? "none"}
                className="flex flex-col rounded-xl border border-black/10 bg-white shadow-sm dark:border-white/10 dark:bg-black/20"
              >
                <div className="flex items-baseline justify-between gap-2 border-b border-black/10 px-4 py-3 dark:border-white/10">
                  <span className="min-w-0 truncate text-sm font-medium">{bank.account_name ?? "引き落とし口座なし"}</span>
                  <span className="tabular-nums font-medium">{formatYen(bank.amount)}</span>
                </div>
                <ul className="flex flex-col divide-y divide-black/10 dark:divide-white/10">
                  {bank.cards.map((card) => (
                    <li key={card.account_id}>
                      <Link
                        href={journalsHref(card.account_id)}
                        className="flex items-baseline justify-between gap-2 px-4 py-2.5 hover:bg-black/5 dark:hover:bg-white/5"
                      >
                        <span className="min-w-0 truncate text-sm">└ {card.account_name}</span>
                        <span className="text-sm tabular-nums">{formatYen(card.amount)}</span>
                      </Link>
                    </li>
                  ))}
                </ul>
                {bank.account_id === null && (
                  <p className={`${hintClass} px-4 pb-3`}>
                    引き落とし設定の無いカードです。「口座・カード・科目・タグの管理」で設定できます。
                  </p>
                )}
              </section>
            ))}
            {/* 引き落とし先がカードのカード（M53。キャリア決済など）は、払うカードごとに出す */}
            {data.paid_by_cards.map((group) => (
              <section
                key={`card-${group.payment_card_id}`}
                className="flex flex-col rounded-xl border border-black/10 bg-white shadow-sm dark:border-white/10 dark:bg-black/20"
              >
                <div className="flex items-baseline justify-between gap-2 border-b border-black/10 px-4 py-3 dark:border-white/10">
                  <span className="min-w-0 truncate text-sm font-medium">
                    {group.payment_card_name ?? "カード"}で払う
                  </span>
                  <span className="tabular-nums font-medium">{formatYen(group.amount)}</span>
                </div>
                <ul className="flex flex-col divide-y divide-black/10 dark:divide-white/10">
                  {group.cards.map((card) => (
                    <li key={card.account_id}>
                      <Link
                        href={journalsHref(card.account_id)}
                        className="flex items-baseline justify-between gap-2 px-4 py-2.5 hover:bg-black/5 dark:hover:bg-white/5"
                      >
                        <span className="min-w-0 truncate text-sm">└ {card.account_name}</span>
                        <span className="text-sm tabular-nums">{formatYen(card.amount)}</span>
                      </Link>
                    </li>
                  ))}
                </ul>
                <p className={`${hintClass} px-4 pb-3`}>
                  請求される日に{group.payment_card_name ?? "払うカード"}の払いになり、その週の使用額に入ります。
                </p>
              </section>
            ))}
          </div>

          <p className={hintClass}>
            買った日がこの週の、カードで払った額です（電子マネーへのチャージを含み、開始負債は含みません）。カードをタップ（クリック）すると、その週・そのカードの仕訳一覧を開きます。
          </p>
        </>
      )}
    </div>
  );
}
