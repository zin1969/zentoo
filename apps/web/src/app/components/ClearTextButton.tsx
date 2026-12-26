type Props = {
  // 何を消すか（読み上げ用。「店舗名」など）
  label: string;
  onClear: () => void;
};

// 文字の欄の右端に重ねる「×」。長い文字を 1 回で消して、入れ直せるようにする。
// 親を relative にし、欄には右の余白（pr-9）を付ける。Tab では止まらない
export default function ClearTextButton({ label, onClear }: Props) {
  return (
    <button
      type="button"
      tabIndex={-1}
      onClick={onClear}
      aria-label={`${label}を消す`}
      className="absolute inset-y-0 right-0 flex w-9 items-center justify-center text-black/35 hover:text-black/70 dark:text-white/35 dark:hover:text-white/70"
    >
      <svg width="16" height="16" viewBox="0 0 16 16" fill="none" aria-hidden="true">
        <circle cx="8" cy="8" r="6.5" fill="currentColor" fillOpacity="0.2" />
        <path d="M5.75 5.75l4.5 4.5M10.25 5.75l-4.5 4.5" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" />
      </svg>
    </button>
  );
}
