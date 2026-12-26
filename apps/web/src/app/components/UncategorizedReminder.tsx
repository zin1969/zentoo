"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import {
  getUncategorizedExpenses,
  setUncategorizedReminderHidden,
  type UncategorizedExpenses
} from "@/lib/reports/uncategorizedExpenses";
import { journalListUrl } from "@/lib/journals/journalListUrl";

const EXPENSE_ELEMENT_TYPE = 5;

const cardClass =
  "flex flex-col gap-1 rounded-xl border border-black/10 bg-white px-4 py-3 text-sm text-foreground shadow-sm dark:border-white/10 dark:bg-black/20";
const buttonClass =
  "text-xs text-black/60 underline underline-offset-2 disabled:opacity-40 dark:text-white/60";

type Props = {
  // ホームの案内は、人ごとに消せる。予算の画面では、予算に入っていない額が分かるよう、いつも出す（ホームに戻すのもここから）
  place: "home" | "budgets";
};

// 科目を選ばずに登録した支出（かんたん入力。M56）の件数と合計。押すと、未分類だけの仕訳一覧へ移る。
// 無ければ何も出さない。取得に失敗したときも、ほかの画面の邪魔をしないよう何も出さない
export default function UncategorizedReminder({ place }: Props) {
  const [data, setData] = useState<UncategorizedExpenses | null>(null);
  // この画面で「出さない」を押した直後は、元に戻せるように知らせを残す
  const [justHidden, setJustHidden] = useState(false);
  const [saving, setSaving] = useState(false);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    let cancelled = false;

    getUncategorizedExpenses()
      .then((result) => {
        if (!cancelled) setData(result);
      })
      .catch(() => {
        // 知らせは補助なので、失敗（認証切れを含む）は画面に出さない
      });

    return () => {
      cancelled = true;
    };
  }, []);

  if (!data || data.account_id === null || data.count === 0) return null;

  const changeHidden = async (hidden: boolean) => {
    setSaving(true);
    setFailed(false);

    try {
      await setUncategorizedReminderHidden(hidden);
      setData({ ...data, reminder_hidden: hidden });
      setJustHidden(hidden);
    } catch {
      setFailed(true);
    } finally {
      setSaving(false);
    }
  };

  const error = failed && (
    <p role="alert" className="text-xs text-red-700 dark:text-red-300">
      変更できませんでした。画面を再読み込みして、もう一度お試しください。
    </p>
  );

  if (place === "home" && data.reminder_hidden) {
    if (!justHidden) return null;

    return (
      <section role="status" className={cardClass}>
        <p>未分類の案内を、ホームに出さないようにしました。</p>
        <p className="text-xs text-black/60 dark:text-white/60">あとで戻すときは、「予算」の画面から戻せます。</p>
        <div>
          <button type="button" disabled={saving} onClick={() => changeHidden(false)} className={buttonClass}>
            元に戻す
          </button>
        </div>
        {error}
      </section>
    );
  }

  const href = journalListUrl({
    from: "",
    to: "",
    all: true,
    q: "",
    account: `${EXPENSE_ELEMENT_TYPE}:${data.account_id}`,
    tag: "",
    page: 1
  });

  return (
    <section className={cardClass}>
      <p>
        未分類の支出が {data.count} 件（<span className="tabular-nums">¥{data.total.toLocaleString("ja-JP")}</span>
        ）あります
      </p>
      {place === "budgets" && (
        <p className="text-xs text-black/60 dark:text-white/60">科目を選ぶまで、ほかの科目の予算には入りません。</p>
      )}
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
        <Link href={href} className="text-xs font-medium text-blue-600 underline underline-offset-2 dark:text-blue-400">
          一覧を見る（「修正」で科目を選ぶ）
        </Link>
        {place === "home" && (
          <button type="button" disabled={saving} onClick={() => changeHidden(true)} className={buttonClass}>
            この案内を出さない
          </button>
        )}
        {place === "budgets" && data.reminder_hidden && (
          <button type="button" disabled={saving} onClick={() => changeHidden(false)} className={buttonClass}>
            ホームにも案内を出す
          </button>
        )}
      </div>
      {error}
    </section>
  );
}
