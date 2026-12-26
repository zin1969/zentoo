"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { getAvailableMoney, type AvailableMoney } from "@/lib/reports/availableMoney";

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

// "2026-12-25" → "12/25"
function formatDate(date: string) {
  const [, month, day] = date.split("-");
  return `${Number(month)}/${Number(day)}`;
}

function BreakdownRow({ label, amount, sign }: { label: string; amount: number; sign?: "−" | "+" }) {
  return (
    <li className="flex items-baseline justify-between gap-2">
      <span className="min-w-0 truncate">{label}</span>
      <span className="shrink-0 tabular-nums">
        {sign}
        {formatYen(amount)}
      </span>
    </li>
  );
}

// 次の給料日まで、本当に使えるお金（M41）。
// すぐ使えるお金（現金・預金・電子マネー）から、未払いのカードと、給料日までの決まった支払いを引いた額と、1 日あたり。
// 前の給料日からの使うペースと、そのペースで無くなる日も出す（M42）。
// 取得に失敗したときは、ほかの画面の邪魔をしないよう何も出さない
export default function AvailableMoneyCard() {
  const [data, setData] = useState<AvailableMoney | null>(null);

  useEffect(() => {
    let cancelled = false;

    getAvailableMoney()
      .then((result) => {
        if (!cancelled) setData(result);
      })
      .catch(() => {
        // 補助の表示なので、失敗（認証切れを含む）は画面に出さない
      });

    return () => {
      cancelled = true;
    };
  }, []);

  if (!data) return null;

  const short = data.available < 0;
  const period = data.payday ? `次の給料日（${formatDate(data.payday)}）まで` : `月末（${formatDate(data.end_date)}）まで`;
  const recurringItems = data.recurring.items;
  const pace = data.pace;
  const runOut = pace?.run_out_date ?? null;
  // ペースが、使える 1 日あたりより多い
  const overPace = pace !== null && data.per_day !== null && pace.per_day > data.per_day;

  return (
    <section
      className={`flex flex-col gap-2 rounded-xl border px-4 py-3 ${
        short
          ? "border-red-300 bg-red-50 text-red-800 dark:border-red-800 dark:bg-red-950/40 dark:text-red-200"
          : runOut
            ? "border-amber-400 bg-amber-50 text-amber-900 dark:border-amber-700 dark:bg-amber-950/40 dark:text-amber-100"
            : "border-emerald-300 bg-emerald-50 text-emerald-900 dark:border-emerald-800 dark:bg-emerald-950/40 dark:text-emerald-100"
      }`}
    >
      <h2 className="text-sm">
        {period} 使えるお金（あと {data.days} 日）
      </h2>
      {short ? (
        <p className="text-2xl font-semibold tabular-nums">{formatYen(-data.available)} 足りません</p>
      ) : (
        <p className="flex flex-wrap items-baseline gap-x-3">
          <span className="text-2xl font-semibold tabular-nums">{formatYen(data.available)}</span>
          {data.per_day !== null && <span className="text-sm tabular-nums">1 日あたり {formatYen(data.per_day)}</span>}
        </p>
      )}

      {/* 取り置きに手を付けている口座（M47） */}
      {data.reserve_shortfalls.map((r) => (
        <p key={r.id} role="alert" className="text-sm font-semibold">
          {r.name}の取り置きに {formatYen(r.amount)} 手を付けています
        </p>
      ))}

      {/* 今日使った額と、今日あといくら使えるか（M46）。押すと日ごとの支出のカレンダーへ */}
      <p className="text-sm">
        <Link href="/daily-expenses" className="underline decoration-dotted underline-offset-2">
          今日 <span className="tabular-nums">{formatYen(data.today_spent)}</span> 使いました
        </Link>
        {data.per_day !== null &&
          (data.today_spent <= data.per_day ? (
            <span className="text-xs opacity-80">（今日はあと {formatYen(data.per_day - data.today_spent)}）</span>
          ) : (
            <span className="text-xs font-semibold">（1 日あたりを {formatYen(data.today_spent - data.per_day)} 超えています）</span>
          ))}
      </p>

      {/* 使うペース（M42） */}
      {pace && (
        <p className="text-sm">
          {formatDate(pace.start_date)} から 1 日あたり{" "}
          <span className={`tabular-nums ${overPace ? "font-semibold" : ""}`}>{formatYen(pace.per_day)}</span> 使っています
          {data.per_day !== null && (
            <span className="text-xs opacity-80">（使えるのは 1 日 {formatYen(data.per_day)}）</span>
          )}
        </p>
      )}
      {runOut && (
        <p role="alert" className="text-sm font-semibold">
          このペースだと {formatDate(runOut)} に使えるお金が無くなります
          {data.payday ? `（給料日は ${formatDate(data.payday)}）` : `（月末は ${formatDate(data.end_date)}）`}
        </p>
      )}

      <details className="text-sm">
        <summary className="cursor-pointer text-xs underline underline-offset-2">内訳</summary>
        <ul className="mt-2 flex flex-col gap-1 rounded-md bg-white/60 px-3 py-2 dark:bg-black/20">
          <BreakdownRow
            label={data.spendable.reserved_total > 0 ? "すぐ使えるお金（取り置きを除く）" : "すぐ使えるお金（現金・預金・電子マネー）"}
            amount={data.spendable.total}
          />
          {data.spendable.accounts.map((a) => (
            <li key={`s-${a.id}`} className="flex items-baseline justify-between gap-2 pl-3 text-xs opacity-80">
              <span className="min-w-0 truncate">
                {a.name}
                {/* 取り置き（M47）がある口座は「残高 − 取り置き」も出す */}
                {a.reserved > 0 && (
                  <span className="tabular-nums">
                    {" "}
                    （{formatYen(a.balance)} − 取り置き {formatYen(a.reserved)}）
                  </span>
                )}
              </span>
              <span className={`shrink-0 tabular-nums ${a.available < 0 ? "font-semibold" : ""}`}>
                {a.available < 0 ? `−${formatYen(-a.available)}` : formatYen(a.available)}
              </span>
            </li>
          ))}
          <BreakdownRow label="未払いのカード" amount={data.cards.total} sign="−" />
          {data.cards.accounts
            .filter((a) => a.amount !== 0)
            .map((a) => (
              <li key={`c-${a.id}`} className="flex items-baseline justify-between gap-2 pl-3 text-xs opacity-80">
                <span className="min-w-0 truncate">{a.name}</span>
                <span className="shrink-0 tabular-nums">{formatYen(a.amount)}</span>
              </li>
            ))}
          {/* 分割払い（M49）の、この期間より後の引き落としの元金は引かない */}
          {data.cards.installments_later_total > 0 && (
            <li className="flex items-baseline justify-between gap-2 pl-3 text-xs opacity-80">
              <span className="min-w-0 truncate">分割払いの、この期間より後の支払い（引かない）</span>
              <span className="shrink-0 tabular-nums">{formatYen(data.cards.installments_later_total)}</span>
            </li>
          )}
          {/* リボ払い（M51）は、この期間に引き落とされる予定（元金 + 利息）だけを引く。後の元金は引かない */}
          {data.cards.revolving_later_total > 0 && (
            <li className="flex items-baseline justify-between gap-2 pl-3 text-xs opacity-80">
              <span className="min-w-0 truncate">リボの残り、この期間より後の支払い（引かない）</span>
              <span className="shrink-0 tabular-nums">{formatYen(data.cards.revolving_later_total)}</span>
            </li>
          )}
          {data.cards.revolving_interest_total > 0 && (
            <li className="flex items-baseline justify-between gap-2 pl-3 text-xs opacity-80">
              <span className="min-w-0 truncate">うち、この期間のリボの利息（見込み）</span>
              <span className="shrink-0 tabular-nums">{formatYen(data.cards.revolving_interest_total)}</span>
            </li>
          )}
          <BreakdownRow label="決まった支払い（まだ登録していない分）" amount={data.recurring.total} sign="−" />
          {recurringItems.map((item) => (
            <li
              key={`r-${item.recurring_entry_id}-${item.date}`}
              className="flex items-baseline justify-between gap-2 pl-3 text-xs opacity-80"
            >
              <span className="min-w-0 truncate">
                {formatDate(item.date)} {item.name}
                {item.card && "（カード）"}
              </span>
              <span className="shrink-0 tabular-nums">
                {item.deposit > 0 ? `+${formatYen(item.deposit)}` : formatYen(item.withdrawal)}
              </span>
            </li>
          ))}
          {/* 請求書の後払い（M52）。期日がこの期間のもの（過ぎたものも）を引く */}
          {data.pay_later.items.length > 0 && (
            <>
              <BreakdownRow label="後払いの請求（期日がこの期間まで）" amount={data.pay_later.total} sign="−" />
              {data.pay_later.items.map((item, index) => (
                <li
                  key={`p-${index}`}
                  className={`flex items-baseline justify-between gap-2 pl-3 text-xs ${
                    item.status === "overdue" ? "font-medium text-red-700 dark:text-red-300" : "opacity-80"
                  }`}
                >
                  <span className="min-w-0 truncate">
                    {formatDate(item.due_date)} {item.service.name}
                    {item.status === "overdue" && "（期日を過ぎた）"}
                  </span>
                  <span className="shrink-0 tabular-nums">{formatYen(item.amount)}</span>
                </li>
              ))}
            </>
          )}
          {/* ローンの返済（M55）。この期間の返済（未登録のまま過ぎたものも）だけを引く。残りの元金は引かない */}
          {data.loans.items.length > 0 && (
            <>
              <BreakdownRow label="ローンの返済（まだ登録していない分）" amount={data.loans.total} sign="−" />
              {data.loans.items.map((item) => (
                <li
                  key={`l-${item.loan_id}-${item.date}`}
                  className="flex items-baseline justify-between gap-2 pl-3 text-xs opacity-80"
                >
                  <span className="min-w-0 truncate">
                    {formatDate(item.date)} {item.name}
                    {item.overdue && "（未登録）"}
                  </span>
                  <span className="shrink-0 tabular-nums">{formatYen(item.amount)}</span>
                </li>
              ))}
            </>
          )}
        </ul>
        <p className="mt-2 text-xs opacity-70">
          残高は {formatDate(data.end_date)} の時点（先の日付で登録してある分を含む）です。取り置き額（「口座」の画面で設定）は除いています。カードは引き落とし日に関わらず全額を引いています。決まった支払いの金額は目安です。
          {pace &&
            ` 使うペースは ${formatDate(pace.start_date)} から昨日まで（${pace.days} 日、${formatYen(pace.spent)}）の支出で、決まった収支から登録した分は入れていません。`}
        </p>
      </details>
    </section>
  );
}
