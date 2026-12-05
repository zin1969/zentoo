"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { localToday } from "@/lib/dates/localToday";
import {
  PERIODS,
  PERIOD_YEAR,
  TARGET_EXPENSE_ACCOUNT,
  budgetJournalsHref,
  differenceLabel,
  getBudgetPeriods,
  type BudgetPeriods
} from "@/lib/budgets/budgets";
import { parseDate, periodLabel } from "@/lib/budgets/periods";

type Loaded = {
  year: number;
  data?: BudgetPeriods;
  error?: string;
};

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

function differenceColor(difference: number) {
  if (difference < 0) return "text-red-600 dark:text-red-400";
  if (difference > 0) return "text-green-700 dark:text-green-400";

  return "";
}

// 1 つの予算の、期間ごとの予算・使った額・差異と、その年の差異の累計。新しい期間を上に並べる
export default function BudgetPeriodsView({ budgetId, initialYear }: { budgetId: string; initialYear?: number }) {
  const router = useRouter();
  const [today] = useState(localToday);
  const thisYear = parseDate(today).getFullYear();
  const [year, setYear] = useState(initialYear ?? thisYear);
  const [loaded, setLoaded] = useState<Loaded | null>(null);

  useEffect(() => {
    let cancelled = false;

    getBudgetPeriods(budgetId, year)
      .then((data) => {
        if (!cancelled) setLoaded({ year, data });
      })
      .catch((error) => {
        if (cancelled) return;

        if (error instanceof ApiError && error.status === 401) {
          router.replace("/login");
          return;
        }

        const message =
          error instanceof ApiError && error.status === 404
            ? "予算が見つかりません。すでに削除されている可能性があります。"
            : "予算の推移の取得に失敗しました。時間をおいて再度お試しください。";
        setLoaded({ year, error: message });
      });

    return () => {
      cancelled = true;
    };
  }, [budgetId, year, router]);

  const loading = loaded?.year !== year;
  const data = loaded?.year === year ? loaded.data : undefined;
  const budget = data?.budget;
  const yearly = budget?.period_type === PERIOD_YEAR;
  const periods = data ? [...data.periods].reverse() : [];
  // 最後に終わった期間までの累計
  const lastFinished = data?.periods.filter((p) => p.finished).at(-1);
  const period = PERIODS.find((p) => p.value === budget?.period_type);
  const startYear = budget ? parseDate(budget.start_date).getFullYear() : year;

  const pagerClass = "rounded-md border border-black/15 px-3 py-1.5 text-sm disabled:opacity-40 dark:border-white/15";

  return (
    <div className="flex flex-col gap-4">
      {loaded?.year === year && loaded.error && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          {loaded.error}
        </p>
      )}

      {budget && (
        <div className="flex flex-col gap-1 rounded-xl border border-black/10 bg-white px-4 py-3 shadow-sm lg:max-w-xl dark:border-white/10 dark:bg-black/20">
          <div className="flex items-baseline justify-between gap-2">
            <span className="min-w-0 truncate text-base font-medium">{budget.name}</span>
            <span className="shrink-0 text-sm text-black/55 dark:text-white/55">{period?.label}の予算</span>
          </div>
          <span className="text-xs text-black/45 dark:text-white/45">
            {budget.target_type === TARGET_EXPENSE_ACCOUNT ? "科目" : "タグ"}: {budget.target_name}
            {budget.excluded_tags.length > 0 && `（除く: ${budget.excluded_tags.map((tag) => tag.name).join("・")}）`}
            ・開始 {budget.start_date.replaceAll("-", "/")}
          </span>
          {!yearly && (
            <div className="mt-1 flex items-baseline justify-between gap-2">
              <span className="text-sm text-black/60 dark:text-white/60">{year}年の累計（終わった期間）</span>
              <span
                className={`text-base font-semibold tabular-nums ${differenceColor(lastFinished?.cumulative_difference ?? 0)}`}
              >
                {lastFinished?.cumulative_difference != null ? differenceLabel(lastFinished.cumulative_difference) : "—"}
              </span>
            </div>
          )}
        </div>
      )}

      {!yearly && (
        <div className="flex items-center justify-between gap-2 lg:max-w-xl">
          <button type="button" className={pagerClass} onClick={() => setYear(year - 1)} disabled={year <= startYear}>
            前の年
          </button>
          <span className="text-sm font-medium">{year}年</span>
          <button type="button" className={pagerClass} onClick={() => setYear(year + 1)} disabled={year >= thisYear}>
            次の年
          </button>
        </div>
      )}

      {loading && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>}

      {data && periods.length === 0 && (
        <p className="rounded-xl border border-dashed border-black/15 px-4 py-8 text-center text-sm text-black/50 dark:border-white/15 dark:text-white/50">
          {year}年の期間はありません（予算の開始日より前です）。
        </p>
      )}

      {budget && periods.length > 0 && (
        <ul className="flex flex-col divide-y divide-black/10 rounded-xl border border-black/10 bg-white shadow-sm lg:hidden dark:divide-white/10 dark:border-white/10 dark:bg-black/20">
          {periods.map((p) => (
            <li key={p.period_start}>
              <Link
                href={budgetJournalsHref(budget, p.period_start, p.period_end)}
                className="flex flex-col gap-1 px-4 py-2.5 transition-colors hover:bg-black/[0.03] dark:hover:bg-white/5"
              >
                <div className="flex items-baseline justify-between gap-2">
                  <span className="min-w-0 truncate text-sm">
                    {periodLabel(budget.period_type, p.period_start, p.period_end)}
                    {!p.finished && (
                      <span className="ml-1.5 rounded-full bg-black/5 px-1.5 py-0.5 text-xs text-black/55 dark:bg-white/10 dark:text-white/55">
                        途中
                      </span>
                    )}
                  </span>
                  <span className={`shrink-0 text-sm font-medium tabular-nums ${differenceColor(p.difference)}`}>
                    {differenceLabel(p.difference)}
                  </span>
                </div>
                <div className="flex items-baseline justify-between gap-2 text-xs text-black/55 dark:text-white/55">
                  <span className="tabular-nums">
                    {formatYen(p.used_amount)} / {formatYen(p.budget_amount)}
                  </span>
                  {p.cumulative_difference !== null && (
                    <span className="tabular-nums">累計 {differenceLabel(p.cumulative_difference)}</span>
                  )}
                </div>
              </Link>
            </li>
          ))}
        </ul>
      )}

      {/* PC: 期間ごとの予算・使った額・差異・累計の表（M31） */}
      {budget && periods.length > 0 && (
        <div className="hidden overflow-x-auto rounded-xl border border-black/10 bg-white shadow-sm lg:block dark:border-white/10 dark:bg-black/20">
          <table className="w-full text-sm">
            <thead className="border-b border-black/10 text-left text-xs text-black/50 dark:border-white/10 dark:text-white/50">
              <tr>
                <th className="px-3 py-2 font-normal">期間</th>
                <th className="w-32 px-3 py-2 text-right font-normal">予算</th>
                <th className="w-32 px-3 py-2 text-right font-normal">使った額</th>
                <th className="w-36 px-3 py-2 text-right font-normal">差異</th>
                <th className="w-36 px-3 py-2 text-right font-normal">累計</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-black/10 dark:divide-white/10">
              {periods.map((p) => (
                <tr key={p.period_start}>
                  <td className="px-3 py-2">
                    <Link
                      href={budgetJournalsHref(budget, p.period_start, p.period_end)}
                      className="text-blue-600 underline dark:text-blue-400"
                    >
                      {periodLabel(budget.period_type, p.period_start, p.period_end)}
                    </Link>
                    {!p.finished && (
                      <span className="ml-1.5 rounded-full bg-black/5 px-1.5 py-0.5 text-xs text-black/55 dark:bg-white/10 dark:text-white/55">
                        途中
                      </span>
                    )}
                  </td>
                  <td className="px-3 py-2 text-right tabular-nums">{formatYen(p.budget_amount)}</td>
                  <td className="px-3 py-2 text-right tabular-nums">{formatYen(p.used_amount)}</td>
                  <td className={`px-3 py-2 text-right font-medium tabular-nums ${differenceColor(p.difference)}`}>
                    {differenceLabel(p.difference)}
                  </td>
                  <td
                    className={`px-3 py-2 text-right tabular-nums ${p.cumulative_difference !== null ? differenceColor(p.cumulative_difference) : ""}`}
                  >
                    {p.cumulative_difference !== null ? differenceLabel(p.cumulative_difference) : "—"}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {budget && (
        <p className="text-xs text-black/50 dark:text-white/50">
          差異は「予算 − 使った額」です（余りは緑、使いすぎは赤）。
          {yearly
            ? "年の予算は、開始の年から今年までの年ごとに出します。"
            : "累計はその年の最初の期間から足していき、年が変わると 0 から数えます。年をまたぐ週は、月曜の年に入ります。途中の期間は累計に入りません。"}
          行（PC では期間）をタップ・クリックすると、その期間の仕訳一覧を開きます。
        </p>
      )}
    </div>
  );
}
