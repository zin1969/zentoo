"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { getPayLaterBills, type PayLaterBill, type PayLaterBills } from "@/lib/reports/payLaterBills";

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

// "2026-12-27" → "12/27"。今日なら「今日」
function formatDate(date: string, today: string) {
  if (date === today) return "今日";

  const [, month, day] = date.split("-");
  return `${Number(month)}/${Number(day)}`;
}

function BillLine({ bill, today }: { bill: PayLaterBill; today: string }) {
  return (
    <li className="text-sm">
      <span className="font-medium">{formatDate(bill.due_date, today)}</span> {bill.service.name}{" "}
      <span className="font-medium tabular-nums">{formatYen(bill.amount)}</span>
    </li>
  );
}

// 請求書で払う後払い（M52）の、期日が過ぎた請求（赤）と、期日まで 7 日以内の請求（黄）を知らせる。
// 無ければ何も出さない。取得に失敗したときも、ほかの画面の邪魔をしないよう何も出さない
export default function PayLaterReminder() {
  const [data, setData] = useState<PayLaterBills | null>(null);

  useEffect(() => {
    let cancelled = false;

    getPayLaterBills()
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

  if (!data) return null;

  const overdue = data.bills.filter((bill) => bill.status === "overdue");
  const soon = data.bills.filter((bill) => bill.status === "soon");
  if (overdue.length === 0 && soon.length === 0) return null;

  return (
    <>
      {overdue.length > 0 && (
        <section
          role="alert"
          className="flex flex-col gap-2 rounded-xl border border-red-300 bg-red-50 px-4 py-3 text-red-800 dark:border-red-800 dark:bg-red-950/40 dark:text-red-200"
        >
          <h2 className="text-sm font-semibold">期日を過ぎた後払いがあります</h2>
          <ul className="flex flex-col gap-1">
            {overdue.map((bill) => (
              <BillLine key={bill.credit_ids.join("-")} bill={bill} today={data.today} />
            ))}
          </ul>
          <Link href="/pay-later-bills" className="text-xs font-medium underline underline-offset-2">
            後払いの請求を見る（払ったら登録）
          </Link>
        </section>
      )}
      {soon.length > 0 && (
        <section className="flex flex-col gap-2 rounded-xl border border-amber-300 bg-amber-50 px-4 py-3 text-amber-900 dark:border-amber-800 dark:bg-amber-950/30 dark:text-amber-200">
          <h2 className="text-sm font-semibold">もうすぐ期日の後払いがあります</h2>
          <ul className="flex flex-col gap-1">
            {soon.map((bill) => (
              <BillLine key={bill.credit_ids.join("-")} bill={bill} today={data.today} />
            ))}
          </ul>
          <Link href="/pay-later-bills" className="text-xs font-medium underline underline-offset-2">
            後払いの請求を見る（払ったら登録）
          </Link>
        </section>
      )}
    </>
  );
}
