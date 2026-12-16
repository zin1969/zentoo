"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { getCardInstallments, type CardInstallments } from "@/lib/reports/cardInstallments";

const LIABILITY_ELEMENT_TYPE = 2;

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

// 「2026-12-28」を「2026/12/28」に
function formatDate(date: string) {
  return date.replaceAll("-", "/");
}

// 引き落としが残っているカードの分割払い（M49）。残りの元金・手数料・回数と、最後の引き落とし日
export default function CardInstallmentsSection() {
  const router = useRouter();
  const [data, setData] = useState<CardInstallments | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;

    getCardInstallments()
      .then((result) => {
        if (!cancelled) setData(result);
      })
      .catch((e) => {
        if (cancelled) return;

        if (e instanceof ApiError && e.status === 401) {
          router.replace("/login");
          return;
        }

        setError("分割払いの残りの取得に失敗しました。時間をおいて再度お試しください。");
      });

    return () => {
      cancelled = true;
    };
  }, [router]);

  const hintClass = "text-xs text-black/50 dark:text-white/50";

  return (
    <section className="flex flex-col gap-3">
      <h2 className="text-base font-semibold text-foreground">分割払いの残り</h2>

      {error && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">{error}</p>
      )}

      {!data && !error && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>}

      {data && data.items.length === 0 && (
        <p className="rounded-xl border border-dashed border-black/15 px-4 py-6 text-center text-sm text-black/50 dark:border-white/15 dark:text-white/50">
          支払い中の分割払いはありません。
        </p>
      )}

      {data && data.items.length > 0 && (
        <>
          <div className="flex flex-col gap-1 rounded-xl border border-black/10 bg-white px-4 py-4 shadow-sm dark:border-white/10 dark:bg-black/20">
            <span className="text-xs text-black/50 dark:text-white/50">これから払う額（元金 + 手数料）</span>
            <span className="text-2xl font-semibold tabular-nums">
              {formatYen(data.remaining_principal_total + data.remaining_fee_total)}
            </span>
            {data.remaining_fee_total > 0 && (
              <span className={hintClass}>うち手数料 {formatYen(data.remaining_fee_total)}</span>
            )}
          </div>

          <ul className="flex flex-col gap-3 lg:grid lg:grid-cols-2 lg:items-start">
            {data.items.map((item) => (
              <li
                key={`${item.original_journal_id}-${item.card.account_id}`}
                className="flex flex-col gap-2 rounded-xl border border-black/10 bg-white px-4 py-3 shadow-sm dark:border-white/10 dark:bg-black/20"
              >
                <div className="flex items-baseline justify-between gap-2">
                  <Link
                    href={`/journals?${new URLSearchParams({
                      from: item.journal_date,
                      to: item.journal_date,
                      account: `${LIABILITY_ELEMENT_TYPE}:${item.card.account_id}`
                    })}`}
                    className="min-w-0 truncate text-sm font-medium text-blue-600 hover:underline dark:text-blue-400"
                  >
                    {item.store_name || item.item_names || `仕訳 #${item.original_journal_id}`}
                  </Link>
                  <span className="shrink-0 tabular-nums font-medium">
                    {formatYen(item.remaining_principal + item.remaining_fee)}
                  </span>
                </div>
                <div className="flex flex-wrap gap-x-3 gap-y-1 text-xs text-black/60 dark:text-white/60">
                  <span>{item.card.account_name}</span>
                  <span>
                    {formatDate(item.journal_date)} に {formatYen(item.principal)}
                    {item.fee > 0 && `（手数料 ${formatYen(item.fee)}）`}
                  </span>
                </div>
                {/* 払った回数の割合 */}
                <div
                  className="h-1.5 overflow-hidden rounded-full bg-black/10 dark:bg-white/10"
                  role="progressbar"
                  aria-valuemin={0}
                  aria-valuemax={item.installment_count}
                  aria-valuenow={item.paid_count}
                  aria-label="払った回数"
                >
                  <div
                    className="h-full rounded-full bg-blue-500"
                    style={{ width: `${(item.paid_count / item.installment_count) * 100}%` }}
                  />
                </div>
                <div className="flex flex-wrap justify-between gap-x-3 gap-y-1 text-xs text-black/60 dark:text-white/60">
                  <span>
                    {item.paid_count}/{item.installment_count} 回払い済み・残り {item.remaining_count} 回
                  </span>
                  <span>
                    次は {formatDate(item.next_payment_date)}、最後は {formatDate(item.last_payment_date)}
                  </span>
                </div>
              </li>
            ))}
          </ul>
        </>
      )}

      <p className={hintClass}>
        お買い物登録で、カード払いの支払い回数を 2 回以上にしたものです。今日までの日付の引き落としは払い済みとしています。手数料は、引き落としの日に費用「手数料」になります。
      </p>
    </section>
  );
}
