import type { Journal } from "@/lib/journals/journals";

// 仕訳のコピーと修正を、画面で見分けられるようにする（取り違えて上書きしないため）。
// 修正は琥珀色（今の仕訳を書き換える）、コピーは緑（新しく登録する。元の仕訳は変えない）
export type JournalFormMode = "edit" | "copy";

function describe(journal: Journal) {
  const date = journal.journal_date.replaceAll("-", "/");

  return journal.store_name ? `${date} ${journal.store_name}` : date;
}

type NoticeProps = {
  mode: JournalFormMode;
  journal: Journal;
  // 修正のときに足す説明（引き落とし仕訳も作り直す など）
  note?: string;
};

// フォームの上に出す帯
export function JournalFormModeNotice({ mode, journal, note }: NoticeProps) {
  if (mode === "edit") {
    return (
      <div className="flex flex-col gap-1 rounded-md border-l-4 border-amber-500 bg-amber-50 px-4 py-3 text-sm text-amber-900 dark:bg-amber-900/30 dark:text-amber-200">
        <p className="font-semibold">修正：#{journal.id}（{describe(journal)}）の仕訳を書き換えます</p>
        <p>
          新しく登録するのではありません。同じ内容をもう一度登録したいときは、仕訳一覧の「コピー」から開いてください。
          {note && ` ${note}`}
        </p>
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-1 rounded-md border-l-4 border-emerald-500 bg-emerald-50 px-4 py-3 text-sm text-emerald-900 dark:bg-emerald-900/30 dark:text-emerald-200">
      <p className="font-semibold">コピー：#{journal.id}（{describe(journal)}）をもとに、新しく登録します</p>
      <p>日付は今日になります。元の仕訳は変わりません。違うところを直してから登録してください。</p>
    </div>
  );
}

// 登録ボタンの文字と色。mode が無ければ、ふつうの登録
export function journalSubmitButton(mode: JournalFormMode | undefined, isSubmitting: boolean) {
  const label = mode === "edit" ? "この仕訳を上書き" : mode === "copy" ? "コピーして登録" : "登録";
  const color =
    mode === "edit"
      ? "bg-amber-600 hover:bg-amber-700"
      : mode === "copy"
        ? "bg-emerald-600 hover:bg-emerald-700"
        : "bg-blue-600 hover:bg-blue-700";

  const busyLabel = mode === "edit" ? "上書き中..." : "登録中...";

  return { label: isSubmitting ? busyLabel : label, color };
}
