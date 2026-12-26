import { inputClass } from "../../accounts/components/styles";

const MONTHS = Array.from({ length: 12 }, (_, i) => i + 1);

type MonthInputProps = {
  label: string;
  // YYYY-MM。片方だけ入れている間は「2027-」「-04」のような途中の値、両方とも空なら ""
  value: string;
  onChange: (value: string) => void;
  required?: boolean;
};

// 年は入力、月は 1〜12 から選ぶ欄（type="month" の表示はブラウザの言語で変わるので使わない）
export default function MonthInput({ label, value, onChange, required = false }: MonthInputProps) {
  const separator = value.lastIndexOf("-");
  const year = separator < 0 ? "" : value.slice(0, separator);
  const month = value.slice(separator + 1);
  const change = (nextYear: string, nextMonth: string) =>
    onChange(nextYear === "" && nextMonth === "" ? "" : `${nextYear}-${nextMonth}`);
  const partRequired = required || value !== "";

  return (
    <div role="group" aria-label={label} className="flex min-w-0 flex-col gap-1 text-sm">
      <span className="text-xs text-black/60 dark:text-white/60">{label}</span>
      <div className="flex items-center gap-1.5">
        <input
          type="text"
          inputMode="numeric"
          placeholder="2027"
          aria-label={`${label}の年`}
          value={year}
          maxLength={4}
          onChange={(e) => change(e.target.value, month)}
          // 全角の数字は、変換の途中で書き換えないように、欄を離れたときに直す
          onBlur={() => change(year.normalize("NFKC").replace(/\D/g, ""), month)}
          required={partRequired}
          className={`${inputClass} w-20`}
        />
        年
        <select
          aria-label={`${label}の月`}
          value={month}
          onChange={(e) => change(year, e.target.value)}
          required={partRequired}
          className={`${inputClass} w-20`}
        >
          <option value="">--</option>
          {MONTHS.map((m) => (
            <option key={m} value={String(m).padStart(2, "0")}>
              {m}
            </option>
          ))}
        </select>
        月
      </div>
    </div>
  );
}
