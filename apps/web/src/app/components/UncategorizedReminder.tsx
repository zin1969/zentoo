"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { getUncategorizedExpenses, type UncategorizedExpenses } from "@/lib/reports/uncategorizedExpenses";
import { journalListUrl } from "@/lib/journals/journalListUrl";

const EXPENSE_ELEMENT_TYPE = 5;

// 科目を選ばずに登録した支出（かんたん入力。M56）の件数と合計。押すと、未分類だけの仕訳一覧へ移る。
// 無ければ何も出さない。取得に失敗したときも、ほかの画面の邪魔をしないよう何も出さない
export default function UncategorizedReminder({ note }: { note?: string }) {
  const [data, setData] = useState<UncategorizedExpenses | null>(null);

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
    <section className="flex flex-col gap-1 rounded-xl border border-black/10 bg-white px-4 py-3 text-sm text-foreground shadow-sm dark:border-white/10 dark:bg-black/20">
      <p>
        未分類の支出が {data.count} 件（<span className="tabular-nums">¥{data.total.toLocaleString("ja-JP")}</span>
        ）あります
      </p>
      {note && <p className="text-xs text-black/60 dark:text-white/60">{note}</p>}
      <Link href={href} className="text-xs font-medium text-blue-600 underline underline-offset-2 dark:text-blue-400">
        一覧を見る（「修正」で科目を選ぶ）
      </Link>
    </section>
  );
}
