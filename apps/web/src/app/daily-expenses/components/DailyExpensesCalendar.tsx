"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { getDailyExpenses, type DailyExpense, type DailyExpenses } from "@/lib/reports/dailyExpenses";

type Loaded = {
  month: string;
  data?: DailyExpenses;
  error?: string;
};

const WEEKDAYS = ["日", "月", "火", "水", "木", "金", "土"];

// 端末のローカル日付の月（YYYY-MM）
function currentMonth() {
  const now = new Date();

  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}`;
}

// YYYY-MM を months か月ずらす
function shiftMonth(month: string, months: number) {
  const [year, mon] = month.split("-").map(Number);
  const shifted = new Date(year, mon - 1 + months, 1);

  return `${shifted.getFullYear()}-${String(shifted.getMonth() + 1).padStart(2, "0")}`;
}

function formatMonth(month: string) {
  const [year, mon] = month.split("-").map(Number);

  return `${year}年${mon}月`;
}

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

function errorMessage(error: unknown) {
  if (error instanceof ApiError && error.status === 422) {
    return error.data?.errors?.join(" / ") ?? "月の指定が正しくありません。";
  }

  return "支出の取得に失敗しました。時間をおいて再度お試しください。";
}

// ふだんの支出の多さで色の濃さを決める（その月でいちばん多い日がいちばん濃い）
function shadeClass(spent: number, max: number) {
  if (spent <= 0 || max <= 0) return "";

  const ratio = spent / max;
  if (ratio > 0.75) return "bg-sky-300 dark:bg-sky-700/70";
  if (ratio > 0.5) return "bg-sky-200 dark:bg-sky-800/60";
  if (ratio > 0.25) return "bg-sky-100 dark:bg-sky-900/50";
  return "bg-sky-50 dark:bg-sky-950/40";
}

function weekdayClass(index: number) {
  if (index === 0) return "text-red-600 dark:text-red-400";
  if (index === 6) return "text-blue-600 dark:text-blue-400";
  return "text-black/60 dark:text-white/60";
}

type DayCellProps = { day: DailyExpense; today: string; max: number };

// 1 日のます。押すと、その日の仕訳一覧を開く
function DayCell({ day, today, max }: DayCellProps) {
  const dayOfMonth = Number(day.date.slice(8));
  const weekday = new Date(`${day.date}T00:00:00`).getDay();
  const isToday = day.date === today;
  const future = day.date > today;

  return (
    <Link
      href={`/journals?${new URLSearchParams({ from: day.date, to: day.date })}`}
      aria-label={`${dayOfMonth}日 ふだん ${formatYen(day.spent)}${day.recurring > 0 ? `、決まった支払い ${formatYen(day.recurring)}` : ""}`}
      className={`flex min-h-16 flex-col gap-0.5 rounded-md border p-1 text-right ${
        isToday ? "border-foreground" : "border-black/5 dark:border-white/10"
      } ${shadeClass(day.spent, max)}`}
    >
      <span className={`text-left text-xs ${isToday ? "font-semibold" : ""} ${weekdayClass(weekday)}`}>{dayOfMonth}</span>
      {!future && day.spent > 0 && (
        <span className="text-[11px] font-medium leading-tight tabular-nums text-foreground">
          {day.spent.toLocaleString("ja-JP")}
        </span>
      )}
      {day.recurring > 0 && (
        <span className="text-[10px] leading-tight tabular-nums text-violet-700 dark:text-violet-300">
          {day.recurring.toLocaleString("ja-JP")}
        </span>
      )}
    </Link>
  );
}

// 日ごとの支出のカレンダー（M46）。各日にふだんの支出（多い日ほど濃い）と、決まった支払い（紫で小さく）を出す
export default function DailyExpensesCalendar({ initialMonth }: { initialMonth: string | null }) {
  const router = useRouter();
  const [month, setMonth] = useState(() => initialMonth ?? currentMonth());
  const [loaded, setLoaded] = useState<Loaded | null>(null);

  const loading = loaded?.month !== month;

  useEffect(() => {
    let cancelled = false;

    getDailyExpenses(month)
      .then((data) => {
        if (!cancelled) setLoaded({ month, data });
      })
      .catch((error) => {
        if (cancelled) return;

        if (error instanceof ApiError && error.status === 401) {
          router.replace("/login");
          return;
        }

        setLoaded({ month, error: errorMessage(error) });
      });

    return () => {
      cancelled = true;
    };
  }, [month, router]);

  function move(months: number) {
    const next = shiftMonth(month, months);
    setMonth(next);
    // 戻る・再読み込みで同じ月が開くように、履歴を増やさずに URL を替える
    window.history.replaceState(null, "", `/daily-expenses?month=${next}`);
  }

  const data = loaded?.month === month ? loaded.data : undefined;
  const buttonClass = "rounded-md border border-black/15 px-3 py-1.5 text-sm dark:border-white/15";
  // 1 日の曜日の分だけ、前を空ける
  const leading = data ? new Date(`${data.days[0].date}T00:00:00`).getDay() : 0;
  const max = data ? Math.max(0, ...data.days.map((day) => day.spent)) : 0;

  return (
    <div className="flex flex-col gap-4">
      <div className="flex items-center justify-between">
        <button type="button" className={buttonClass} onClick={() => move(-1)}>
          前月
        </button>
        <span className="text-base font-medium">{formatMonth(month)}</span>
        <button type="button" className={buttonClass} onClick={() => move(1)}>
          翌月
        </button>
      </div>

      {loaded?.month === month && loaded.error && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          {loaded.error}
        </p>
      )}

      {loading && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>}

      {data && (
        <>
          <dl className="grid grid-cols-3 gap-2 rounded-xl border border-black/10 bg-white px-4 py-3 text-sm shadow-sm dark:border-white/10 dark:bg-black/20">
            <div className="flex flex-col">
              <dt className="text-xs text-black/60 dark:text-white/60">ふだん</dt>
              <dd className="font-semibold tabular-nums">{formatYen(data.total_spent)}</dd>
            </div>
            <div className="flex flex-col">
              <dt className="text-xs text-black/60 dark:text-white/60">1 日の平均</dt>
              <dd className="font-semibold tabular-nums">
                {data.average_spent === null ? "−" : formatYen(data.average_spent)}
              </dd>
            </div>
            <div className="flex flex-col">
              <dt className="text-xs text-violet-700 dark:text-violet-300">決まった支払い</dt>
              <dd className="font-semibold tabular-nums text-violet-700 dark:text-violet-300">
                {formatYen(data.total_recurring)}
              </dd>
            </div>
          </dl>

          <div className="grid grid-cols-7 gap-1">
            {WEEKDAYS.map((label, index) => (
              <span key={label} className={`text-center text-xs ${weekdayClass(index)}`}>
                {label}
              </span>
            ))}
            {Array.from({ length: leading }, (_, index) => (
              <span key={`blank-${index}`} />
            ))}
            {data.days.map((day) => (
              <DayCell key={day.date} day={day} today={data.today} max={max} />
            ))}
          </div>

          <p className="text-xs text-black/50 dark:text-white/50">
            黒い数字はふだんの支出（使った日で数え、カード払いも含む）で、多い日ほど色が濃くなります。紫の数字は、家賃・サブスクなど「決まった収支」から登録した支払いです。日を押すと、その日の仕訳一覧が開きます。
          </p>
        </>
      )}
    </div>
  );
}
