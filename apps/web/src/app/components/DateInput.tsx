"use client";

import { useEffect, useRef, useState } from "react";

const MONTHS = Array.from({ length: 12 }, (_, i) => i + 1);
const YEAR = /^[1-9]\d{3}$/;
const pad = (n: number) => String(n).padStart(2, "0");

const controlClass =
  "w-14 rounded-md border border-black/15 px-2 py-1.5 text-sm focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 dark:border-white/15 dark:bg-black/20";

type Parts = { year: string; month: string; day: string };

function split(value: string): Parts {
  const [year = "", month = "", day = ""] = value.split("-");

  return { year, month, day };
}

// その月の日数。年か月が決まっていなければ 31
function daysIn(year: string, month: string) {
  return YEAR.test(year) && month !== "" ? new Date(Number(year), Number(month), 0).getDate() : 31;
}

type DateInputProps = {
  // 読み上げ用の名前（「日付」など）。「日付の年」「日付の月」「日付の日」になる
  label: string;
  // YYYY-MM-DD か ""
  value: string;
  // そろった日付（YYYY-MM-DD）か、欠けているときは ""
  onChange: (value: string) => void;
  // 年の欄の id（<label htmlFor> とつなぐ）
  id?: string;
  min?: string;
  required?: boolean;
  disabled?: boolean;
  // 空に戻すボタンを出す（任意の日付の欄）
  clearable?: boolean;
};

// 年は入力、月と日は選ぶ日付の欄（type="date" の表示はブラウザの言語で変わるので使わない）
export default function DateInput({
  label,
  value,
  onChange,
  id,
  min,
  required = false,
  disabled = false,
  clearable = false
}: DateInputProps) {
  // 年・月・日の一部だけが入っている間の値（親には "" を渡している）
  const [parts, setParts] = useState<Parts | null>(null);
  // 入力中の年。4 桁になるまで親に渡さない
  const [yearDraft, setYearDraft] = useState<string | null>(null);
  const [previousValue, setPreviousValue] = useState(value);
  const yearRef = useRef<HTMLInputElement>(null);

  // 親が日付を入れ直したら、途中の値は捨てる
  if (value !== previousValue) {
    setPreviousValue(value);
    if (value !== "") setParts(null);
  }

  const tooEarly = Boolean(min && value && value < min);
  useEffect(() => {
    const { year, month, day } = split(min ?? "");
    yearRef.current?.setCustomValidity(
      tooEarly ? `${Number(year)} 年 ${Number(month)} 月 ${Number(day)} 日以降の日付にしてください。` : ""
    );
  }, [tooEarly, min]);

  const shown = parts ?? split(value);
  const partRequired = required || shown.year !== "" || shown.month !== "" || shown.day !== "";

  const commit = (next: Parts) => {
    // 31 日のまま 30 日までの月に変えたら、月末にする
    const day = next.day === "" ? "" : pad(Math.min(Number(next.day), daysIn(next.year, next.month)));

    if (next.year && next.month && day) {
      setParts(null);
      onChange(`${next.year}-${next.month}-${day}`);
      return;
    }

    setParts(next.year || next.month || day ? { ...next, day } : null);
    if (value !== "") onChange("");
  };

  const normalizeYear = (text: string) => text.normalize("NFKC").replace(/\D/g, "");

  return (
    <div role="group" aria-label={label} className="flex min-w-0 flex-wrap items-center gap-1 text-sm">
      <input
        ref={yearRef}
        id={id}
        type="text"
        inputMode="numeric"
        autoComplete="off"
        placeholder="2027"
        aria-label={`${label}の年`}
        value={yearDraft ?? shown.year}
        maxLength={4}
        pattern="[1-9１-９][0-9０-９]{3}"
        disabled={disabled}
        required={partRequired}
        onChange={(e) => {
          setYearDraft(e.target.value);
          const year = normalizeYear(e.target.value);
          if (YEAR.test(year) && year !== shown.year) commit({ ...shown, year });
        }}
        // 途中までの年は元に戻し、消したときだけ空にする
        onBlur={() => {
          if (yearDraft !== null && normalizeYear(yearDraft) === "" && shown.year !== "") commit({ ...shown, year: "" });
          setYearDraft(null);
        }}
        className={`${controlClass} disabled:opacity-40`}
      />
      年
      <select
        aria-label={`${label}の月`}
        value={shown.month}
        disabled={disabled}
        required={partRequired}
        onChange={(e) => commit({ ...shown, month: e.target.value })}
        className={`${controlClass} disabled:opacity-40`}
      >
        <option value="">--</option>
        {MONTHS.map((month) => (
          <option key={month} value={pad(month)}>
            {month}
          </option>
        ))}
      </select>
      月
      <select
        aria-label={`${label}の日`}
        value={shown.day}
        disabled={disabled}
        required={partRequired}
        onChange={(e) => commit({ ...shown, day: e.target.value })}
        className={`${controlClass} disabled:opacity-40`}
      >
        <option value="">--</option>
        {Array.from({ length: daysIn(shown.year, shown.month) }, (_, i) => i + 1).map((day) => (
          <option key={day} value={pad(day)}>
            {day}
          </option>
        ))}
      </select>
      日
      {clearable && partRequired && !disabled && (
        <button
          type="button"
          aria-label={`${label}を空にする`}
          onClick={() => {
            setYearDraft(null);
            commit({ year: "", month: "", day: "" });
          }}
          className="px-1 text-xs underline"
        >
          消す
        </button>
      )}
    </div>
  );
}
