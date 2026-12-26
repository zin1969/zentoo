"use client";

import { useEffect, useRef, useState } from "react";
import { localToday } from "@/lib/dates/localToday";
import { parseDateText } from "@/lib/dates/parseDateText";
import DateCalendar from "./DateCalendar";

const CALENDAR_WIDTH = 272;
const CALENDAR_HEIGHT = 330;
const MARGIN = 8;

const toText = (value: string) => value.replaceAll("-", "/");

// カレンダーを出す位置。欄の下（入らなければ上）で、画面からはみ出さないところ
function calendarPosition(root: HTMLElement) {
  const rect = root.getBoundingClientRect();
  const fitsBelow = rect.bottom + CALENDAR_HEIGHT + MARGIN <= window.innerHeight;
  const top = fitsBelow || rect.top < CALENDAR_HEIGHT + MARGIN ? rect.bottom + 4 : rect.top - CALENDAR_HEIGHT - 4;

  return {
    left: Math.max(MARGIN, Math.min(rect.left, window.innerWidth - CALENDAR_WIDTH - MARGIN)),
    top: Math.max(MARGIN, Math.min(top, window.innerHeight - CALENDAR_HEIGHT - MARGIN))
  };
}

type DateInputProps = {
  // 読み上げ用の名前（「日付」など）
  label: string;
  // YYYY-MM-DD か ""
  value: string;
  // 日付（YYYY-MM-DD）か、空・日付でないときは ""
  onChange: (value: string) => void;
  // 入力の欄の id（<label htmlFor> とつなぐ）
  id?: string;
  min?: string;
  required?: boolean;
  disabled?: boolean;
  // カレンダーに「空にする」を出す（任意の日付の欄）
  clearable?: boolean;
};

// 日付の欄。yyyy/mm/dd で入力するか、カレンダーから選ぶ
// （type="date" の表示とカレンダーは、ブラウザの言語で変わるので使わない）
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
  // 入力中の文。null なら value を見せる
  const [draft, setDraft] = useState<string | null>(null);
  // 日付でない文のまま欄を離れた
  const [invalid, setInvalid] = useState(false);
  const [previousValue, setPreviousValue] = useState(value);
  // 開いているカレンダーの位置（画面が基準。表の枠で切れないようにする）
  const [position, setPosition] = useState<{ left: number; top: number } | null>(null);
  const rootRef = useRef<HTMLDivElement>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const buttonRef = useRef<HTMLButtonElement>(null);
  const open = position !== null;

  // 親が別の日付を入れたら、入力中の文は捨てる
  if (value !== previousValue) {
    setPreviousValue(value);
    if (value !== "" && draft !== null && parseDateText(draft) !== value) {
      setDraft(null);
      setInvalid(false);
    }
  }

  const minText = toText(min ?? "");
  const badDraft = draft !== null && draft.trim() !== "" && parseDateText(draft) === null;
  const problem = badDraft
    ? "日付は 2026/12/26 の形で入力してください。"
    : min && value && value < min
      ? `${minText} 以降の日付にしてください。`
      : "";

  useEffect(() => {
    inputRef.current?.setCustomValidity(problem);
  }, [problem]);

  useEffect(() => {
    if (!open) return;

    const place = () => {
      if (rootRef.current) setPosition(calendarPosition(rootRef.current));
    };
    const closeOutside = (event: PointerEvent) => {
      if (!rootRef.current?.contains(event.target as Node)) setPosition(null);
    };
    const closeOnEscape = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      setPosition(null);
      buttonRef.current?.focus();
    };

    document.addEventListener("pointerdown", closeOutside);
    document.addEventListener("keydown", closeOnEscape);
    window.addEventListener("scroll", place, true);
    window.addEventListener("resize", place);

    return () => {
      document.removeEventListener("pointerdown", closeOutside);
      document.removeEventListener("keydown", closeOnEscape);
      window.removeEventListener("scroll", place, true);
      window.removeEventListener("resize", place);
    };
  }, [open]);

  const emit = (next: string) => {
    if (next !== value) onChange(next);
  };

  // 入力を終えたとき（欄を離れる・Enter）。日付でない文は残して、直してもらう
  const finish = () => {
    if (draft === null) return;

    const parsed = parseDateText(draft);
    emit(parsed ?? "");
    setInvalid(badDraft);
    if (!badDraft) setDraft(null);
  };

  const select = (next: string) => {
    setDraft(null);
    setInvalid(false);
    setPosition(null);
    emit(next);
    buttonRef.current?.focus();
  };

  return (
    <div ref={rootRef} className="flex min-w-0 flex-col gap-1 text-sm">
      <div className="flex items-center gap-1">
        <input
          ref={inputRef}
          id={id}
          type="text"
          inputMode="numeric"
          autoComplete="off"
          placeholder="yyyy/mm/dd"
          aria-label={label}
          aria-invalid={invalid || undefined}
          value={draft ?? toText(value)}
          maxLength={10}
          disabled={disabled}
          required={required}
          onChange={(e) => {
            const text = e.target.value;
            setDraft(text);
            setInvalid(false);
            // 月日の桁がそろったら、すぐ渡す（2026/1/1 は 2026/1/15 の途中かもしれないので、欄を離れたときに渡す）
            const parsed = parseDateText(text);
            if (parsed && text.replace(/\D/g, "").length === 8) emit(parsed);
          }}
          onBlur={finish}
          onKeyDown={(e) => {
            if (e.key === "Enter" && !e.nativeEvent.isComposing) finish();
          }}
          className="w-28 min-w-0 rounded-md border border-black/15 px-2.5 py-1.5 text-sm focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 disabled:opacity-40 dark:border-white/15 dark:bg-black/20"
        />
        <button
          ref={buttonRef}
          type="button"
          aria-label={`${label}をカレンダーから選ぶ`}
          aria-expanded={open}
          disabled={disabled}
          onClick={() => setPosition(open || !rootRef.current ? null : calendarPosition(rootRef.current))}
          className="shrink-0 rounded-md border border-black/15 p-2 disabled:cursor-not-allowed disabled:opacity-40 dark:border-white/15"
        >
          <svg aria-hidden="true" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.3" className="h-4 w-4">
            <rect x="2" y="3" width="12" height="11" rx="1.5" />
            <path d="M2 6.5h12M5 1.5v3M11 1.5v3" />
          </svg>
        </button>
      </div>
      {invalid && <span className="text-xs text-red-600 dark:text-red-400">{problem}</span>}
      {position && (
        <div
          role="dialog"
          aria-label={`${label}のカレンダー`}
          style={{ left: position.left, top: position.top, width: CALENDAR_WIDTH }}
          className="fixed z-50 rounded-xl border border-black/15 bg-background p-3 shadow-lg dark:border-white/15"
        >
          <DateCalendar
            value={value}
            today={localToday()}
            min={min}
            onSelect={select}
            onClear={clearable ? () => select("") : undefined}
            onClose={() => setPosition(null)}
          />
        </div>
      )}
    </div>
  );
}
