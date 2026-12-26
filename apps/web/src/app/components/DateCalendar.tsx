"use client";

import { useState } from "react";

const WEEKDAYS = ["日", "月", "火", "水", "木", "金", "土"];
const pad = (n: number) => String(n).padStart(2, "0");

const navClass = "rounded-md px-2 py-1 text-sm hover:bg-black/5 dark:hover:bg-white/10";

type DateCalendarProps = {
  // 選んでいる日（YYYY-MM-DD か ""）
  value: string;
  today: string;
  min?: string;
  onSelect: (value: string) => void;
  onClear?: () => void;
  onClose: () => void;
};

// 日付を選ぶカレンダー（ブラウザのカレンダーは、ブラウザの言語で出るので使わない）
export default function DateCalendar({ value, today, min, onSelect, onClear, onClose }: DateCalendarProps) {
  // 見せている月（年 × 12 + 月 - 1）
  const [shown, setShown] = useState(() => {
    const [year, month] = (value || today).split("-").map(Number);

    return year * 12 + month - 1;
  });
  const year = Math.floor(shown / 12);
  const month = (shown % 12) + 1;
  const firstWeekday = new Date(year, month - 1, 1).getDay();
  const days = Array.from({ length: new Date(year, month, 0).getDate() }, (_, i) => i + 1);
  const move = (months: number) => setShown((current) => Math.min(Math.max(current + months, 1000 * 12), 9999 * 12 + 11));

  return (
    <div className="flex flex-col gap-2 text-sm text-foreground">
      <div className="flex items-center justify-between">
        <span>
          <button type="button" aria-label="前の年" onClick={() => move(-12)} className={navClass}>
            «
          </button>
          <button type="button" aria-label="前の月" onClick={() => move(-1)} className={navClass}>
            ‹
          </button>
        </span>
        <span aria-live="polite" className="font-medium">
          {year} 年 {month} 月
        </span>
        <span>
          <button type="button" aria-label="次の月" onClick={() => move(1)} className={navClass}>
            ›
          </button>
          <button type="button" aria-label="次の年" onClick={() => move(12)} className={navClass}>
            »
          </button>
        </span>
      </div>
      <div className="grid grid-cols-7 gap-0.5 text-center">
        {WEEKDAYS.map((weekday) => (
          <span key={weekday} className="text-xs text-black/50 dark:text-white/50">
            {weekday}
          </span>
        ))}
        {days.map((day, i) => {
          const date = `${year}-${pad(month)}-${pad(day)}`;
          const selected = date === value;

          return (
            <button
              key={day}
              type="button"
              aria-label={`${year} 年 ${month} 月 ${day} 日`}
              aria-pressed={selected}
              disabled={Boolean(min && date < min)}
              onClick={() => onSelect(date)}
              // 1 日の曜日の分だけ、前を空ける
              style={i === 0 ? { gridColumnStart: firstWeekday + 1 } : undefined}
              className={`rounded-md py-1.5 disabled:cursor-not-allowed disabled:opacity-30 ${
                selected
                  ? "bg-blue-600 text-white"
                  : `hover:bg-black/5 dark:hover:bg-white/10 ${date === today ? "font-semibold ring-1 ring-blue-500" : ""}`
              }`}
            >
              {day}
            </button>
          );
        })}
      </div>
      <div className="flex justify-between text-xs">
        <button
          type="button"
          disabled={Boolean(min && today < min)}
          onClick={() => onSelect(today)}
          className="px-1 py-0.5 underline disabled:opacity-30"
        >
          今日
        </button>
        {onClear && (
          <button type="button" onClick={onClear} className="px-1 py-0.5 underline">
            空にする
          </button>
        )}
        <button type="button" onClick={onClose} className="px-1 py-0.5 underline">
          閉じる
        </button>
      </div>
    </div>
  );
}
