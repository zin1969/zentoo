"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { getBalanceShortfalls, type BalanceShortfall } from "@/lib/reports/balanceShortfalls";

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

// "2026-12-27" → "12/27"。今日なら「今日」
function formatDate(date: string, today: string) {
  if (date === today) return "今日";

  const [, month, day] = date.split("-");
  return `${Number(month)}/${Number(day)}`;
}

function withdrawalText(shortfall: BalanceShortfall) {
  return shortfall.withdrawals
    .map((w) =>
      w.row_type === "card_payment"
        ? `${w.description ?? "カード"}の引き落とし ${formatYen(w.amount)}`
        : w.row_type === "recurring"
          ? `${w.description ?? "決まった収支"}（予定） ${formatYen(w.amount)}`
          : `${w.description ?? "出金"} ${formatYen(w.amount)}`
    )
    .join("、");
}

// 預金口座の残高が、引き落とし（などの予定）で足りなくなる日を、先に知らせる（M38）。
// 足りていれば何も出さない。取得に失敗したときも、ほかの画面の邪魔をしないよう何も出さない
export default function BalanceShortfallWarning() {
  const [data, setData] = useState<{ today: string; shortfalls: BalanceShortfall[] } | null>(null);

  useEffect(() => {
    let cancelled = false;

    getBalanceShortfalls()
      .then((result) => {
        if (!cancelled) setData(result);
      })
      .catch(() => {
        // 警告は補助なので、失敗（認証切れを含む）は画面に出さない
      });

    return () => {
      cancelled = true;
    };
  }, []);

  if (!data || data.shortfalls.length === 0) return null;

  return (
    <section
      role="alert"
      className="flex flex-col gap-3 rounded-xl border border-red-300 bg-red-50 px-4 py-3 text-red-800 dark:border-red-800 dark:bg-red-950/40 dark:text-red-200"
    >
      <h2 className="text-sm font-semibold">残高が足りなくなる口座があります</h2>
      <ul className="flex flex-col gap-3">
        {data.shortfalls.map((shortfall) => {
          const withdrawals = withdrawalText(shortfall);

          return (
            <li key={shortfall.account.id} className="flex flex-col gap-0.5 text-sm">
              <span>
                <span className="font-medium">{formatDate(shortfall.date, data.today)}</span>{" "}
                {shortfall.account.name}: 残高が{" "}
                <span className="font-medium tabular-nums">−{formatYen(shortfall.shortfall)}</span> になります（あと{" "}
                <span className="font-medium tabular-nums">{formatYen(shortfall.shortfall)}</span> 必要）
              </span>
              {withdrawals && <span className="text-xs opacity-80">{withdrawals}</span>}
              <span className="flex gap-4">
                {/* 足りない額を入れた状態で、通帳の「入れる」の欄を開く（M39） */}
                <Link
                  href={`/bank-account-ledgers?${new URLSearchParams({
                    account: String(shortfall.account.id),
                    deposit: String(shortfall.shortfall),
                    by: shortfall.date
                  })}`}
                  className="text-xs font-medium underline underline-offset-2"
                >
                  この口座に入れる
                </Link>
                <Link
                  href={`/bank-account-ledgers?account=${shortfall.account.id}`}
                  className="text-xs font-medium underline underline-offset-2"
                >
                  通帳を見る
                </Link>
              </span>
            </li>
          );
        })}
      </ul>
      <p className="text-xs opacity-70">
        登録してある仕訳と、まだ登録していない決まった収支（給料・家賃など）の予定で計算しています。予定の金額は目安です。
      </p>
    </section>
  );
}
