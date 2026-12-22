"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { localToday } from "@/lib/dates/localToday";
import { REVOLVING_METHOD_LABELS } from "@/lib/masters/creditCards";
import {
  createOpeningRevolvingBalance,
  createRevolvingPayment,
  getCardRevolvings,
  type CardRevolving,
  type CardRevolvings
} from "@/lib/reports/cardRevolvings";

const LIABILITY_ELEMENT_TYPE = 2;
// 予定の表は、はじめはこの回数だけ出す
const SCHEDULE_PREVIEW = 6;

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

// 「2026-12-28」を「2026/12/28」に
function formatDate(date: string) {
  return date.replaceAll("-", "/");
}

// 「2026-12-28」を「2026 年 12 月」に
function formatMonth(date: string) {
  const [year, month] = date.split("-");
  return `${year} 年 ${Number(month)} 月`;
}

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "revolving_payment_exceeds_balance":
        return "元金がリボの残高より多くなっています。明細の額を確かめてください。";
      case "fee_account_not_found":
        return "利息を入れる費用科目「手数料」が見つかりません。「設定」の「科目」で、名前が「手数料」の費用科目を作ってください。";
      case "opening_revolving_already_exists":
        return "このカードのリボの開始残高は登録済みです。直すときは、仕訳の一覧で削除してから登録し直してください。";
      case "revolving_not_set":
        return "このカードにはリボ払いの設定がありません。画面を再読み込みしてください。";
      case "credit_card_setting_not_found":
        return "カードの引き落とし口座が見つかりません。「設定」の「クレジットカード」で確かめてください。";
    }

    if (error.data?.errors?.length) {
      return "日付と金額（0 以上の整数。元金と利息の両方が 0 はだめ）を入れてください。";
    }
  }

  return "登録に失敗しました。時間をおいて再度お試しください。";
}

const inputClass =
  "rounded-md border border-black/15 bg-white px-2.5 py-1.5 text-sm text-foreground dark:border-white/15 dark:bg-black/20";
const buttonClass =
  "rounded-md border border-black/15 px-3 py-1.5 text-sm text-foreground disabled:cursor-not-allowed disabled:opacity-40 dark:border-white/15";
const primaryButtonClass =
  "rounded-md bg-foreground px-3 py-1.5 text-sm text-background disabled:cursor-not-allowed disabled:opacity-40";
const hintClass = "text-xs text-black/50 dark:text-white/50";

const isAmount = (value: string) => /^\d+$/.test(value.trim());

type FormProps = {
  card: CardRevolving;
  onSaved: () => void;
  onCancel: () => void;
};

// 毎月の引き落としの登録。予定の額から始めて、明細の通りに直す
function PaymentForm({ card, onSaved, onCancel }: FormProps) {
  const router = useRouter();
  const [paymentDate, setPaymentDate] = useState(card.next?.payment_date ?? localToday());
  const [principal, setPrincipal] = useState(String(card.next?.principal ?? ""));
  const [interest, setInterest] = useState(String(card.next?.interest ?? ""));
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const valid =
    paymentDate && isAmount(principal) && isAmount(interest) && Number(principal) + Number(interest) > 0;

  const save = async () => {
    setSaving(true);
    setError(null);

    try {
      await createRevolvingPayment({
        liability_account_id: card.card.account_id,
        payment_date: paymentDate,
        principal: Number(principal),
        interest: Number(interest)
      });
      onSaved();
    } catch (e) {
      if (e instanceof ApiError && e.status === 401) {
        router.replace("/login");
        return;
      }

      setError(errorMessage(e));
    } finally {
      setSaving(false);
    }
  };

  return (
    <form
      className="flex flex-col gap-2 rounded-lg bg-black/[0.03] p-3 dark:bg-white/[0.04]"
      onSubmit={(e) => {
        e.preventDefault();
        save();
      }}
    >
      <span className="text-sm font-medium">引き落としを登録</span>
      <div className="flex flex-wrap items-center gap-2 text-sm">
        <input
          type="date"
          aria-label="引き落とし日"
          value={paymentDate}
          onChange={(e) => setPaymentDate(e.target.value)}
          className={inputClass}
        />
        <label className="flex items-center gap-1">
          元金
          <input
            type="text"
            inputMode="numeric"
            aria-label="元金"
            value={principal}
            onChange={(e) => setPrincipal(e.target.value)}
            className={`${inputClass} w-28 text-right`}
          />
        </label>
        <label className="flex items-center gap-1">
          利息
          <input
            type="text"
            inputMode="numeric"
            aria-label="利息"
            value={interest}
            onChange={(e) => setInterest(e.target.value)}
            className={`${inputClass} w-24 text-right`}
          />
        </label>
        <span className="tabular-nums text-black/60 dark:text-white/60">
          合計 {valid ? formatYen(Number(principal) + Number(interest)) : "-"}
        </span>
      </div>
      {error && <p className="text-xs text-red-700 dark:text-red-300">{error}</p>}
      <p className={hintClass}>
        予定の額を入れてあります。カード会社のアプリや明細の元金と利息（手数料）に直して登録してください。元金はカードの未払いを減らし、利息は費用「手数料」になります。
      </p>
      <div className="flex justify-end gap-2">
        <button type="button" onClick={onCancel} disabled={saving} className={buttonClass}>
          やめる
        </button>
        <button type="submit" disabled={saving || !valid} className={primaryButtonClass}>
          {saving ? "登録中..." : "登録"}
        </button>
      </div>
    </form>
  );
}

// 今のリボの残高（カードごとに 1 つ）。家族などの、これまでのリボの残高を入れる
function OpeningForm({ card, onSaved, onCancel }: FormProps) {
  const router = useRouter();
  const [journalDate, setJournalDate] = useState(localToday());
  const [amount, setAmount] = useState("");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const valid = journalDate && isAmount(amount) && Number(amount) > 0;

  const save = async () => {
    setSaving(true);
    setError(null);

    try {
      await createOpeningRevolvingBalance({
        journal_date: journalDate,
        liability_account_id: card.card.account_id,
        amount: Number(amount)
      });
      onSaved();
    } catch (e) {
      if (e instanceof ApiError && e.status === 401) {
        router.replace("/login");
        return;
      }

      setError(errorMessage(e));
    } finally {
      setSaving(false);
    }
  };

  return (
    <form
      className="flex flex-col gap-2 rounded-lg bg-black/[0.03] p-3 dark:bg-white/[0.04]"
      onSubmit={(e) => {
        e.preventDefault();
        save();
      }}
    >
      <span className="text-sm font-medium">今のリボの残高を登録</span>
      <div className="flex flex-wrap items-center gap-2 text-sm">
        <input
          type="date"
          aria-label="残高の日付"
          value={journalDate}
          onChange={(e) => setJournalDate(e.target.value)}
          className={inputClass}
        />
        <label className="flex items-center gap-1">
          残高
          <input
            type="text"
            inputMode="numeric"
            aria-label="リボの残高"
            value={amount}
            onChange={(e) => setAmount(e.target.value)}
            className={`${inputClass} w-32 text-right`}
          />
        </label>
      </div>
      {error && <p className="text-xs text-red-700 dark:text-red-300">{error}</p>}
      <p className={hintClass}>
        カード会社のアプリや明細の、今のリボの残高（元金）を入れます。日付は、直近の引き落としの日にすると予定が合いやすくなります。カードごとに 1 回だけ登録できます。
      </p>
      <div className="flex justify-end gap-2">
        <button type="button" onClick={onCancel} disabled={saving} className={buttonClass}>
          やめる
        </button>
        <button type="submit" disabled={saving || !valid} className={primaryButtonClass}>
          {saving ? "登録中..." : "登録"}
        </button>
      </div>
    </form>
  );
}

type CardPanelProps = {
  card: CardRevolving;
  // 通帳のリボの予定の行（M51）から開いたとき、はじめから登録欄を開く
  openPayment: boolean;
  onChanged: () => void;
};

function CardPanel({ card, openPayment, onChanged }: CardPanelProps) {
  const [form, setForm] = useState<"payment" | "opening" | null>(openPayment && card.balance > 0 ? "payment" : null);
  const [showAll, setShowAll] = useState(false);

  const rows = showAll ? card.schedule : card.schedule.slice(0, SCHEDULE_PREVIEW);
  const saved = () => {
    setForm(null);
    onChanged();
  };

  return (
    <li
      id={`revolving-${card.card.account_id}`}
      className="flex scroll-mt-4 flex-col gap-3 rounded-xl border border-black/10 bg-white px-4 py-3 shadow-sm dark:border-white/10 dark:bg-black/20"
    >
      <div className="flex items-baseline justify-between gap-2">
        <Link
          href={`/journals?${new URLSearchParams({ account: `${LIABILITY_ELEMENT_TYPE}:${card.card.account_id}` })}`}
          className="min-w-0 truncate text-sm font-medium text-blue-600 hover:underline dark:text-blue-400"
        >
          {card.card.account_name}
        </Link>
        <span className="shrink-0 text-xs text-black/60 dark:text-white/60">
          {REVOLVING_METHOD_LABELS[card.revolving_method]}・毎月 {formatYen(card.monthly_amount)}・年率 {card.annual_rate}%
        </span>
      </div>

      <div className="flex flex-col gap-0.5">
        <span className={hintClass}>リボの残高</span>
        <span className="text-2xl font-semibold tabular-nums">{formatYen(card.balance)}</span>
      </div>

      {card.never_decreases && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          このままでは残高が減りません。毎月の額が利息より少ないためです。毎月の額を増やすか、繰り上げて返すことを考えてください。
        </p>
      )}

      {card.overdue_count > 0 && (
        <p className="rounded-md bg-amber-50 px-3 py-2 text-sm text-amber-800 dark:bg-amber-900/30 dark:text-amber-300">
          引き落とし日を過ぎて、まだ登録していない回が {card.overdue_count} 回あります。明細を見て登録してください。
        </p>
      )}

      {card.next && (
        <div className="grid grid-cols-2 gap-x-3 gap-y-1 text-sm sm:grid-cols-4">
          <div className="flex flex-col">
            <span className={hintClass}>次の引き落とし</span>
            <span className="tabular-nums">
              {formatDate(card.next.payment_date)} {formatYen(card.next.payment)}
            </span>
          </div>
          <div className="flex flex-col">
            <span className={hintClass}>払い終わる月</span>
            <span>{card.payoff_date ? `${formatMonth(card.payoff_date)}（${card.payment_count} 回）` : "見込めません"}</span>
          </div>
          <div className="flex flex-col">
            <span className={hintClass}>これから払う利息</span>
            <span className="tabular-nums">{card.never_decreases ? "-" : formatYen(card.remaining_interest_total)}</span>
          </div>
          <div className="flex flex-col">
            <span className={hintClass}>これまでの利息</span>
            <span className="tabular-nums">{formatYen(card.paid_interest_total)}</span>
          </div>
        </div>
      )}

      {rows.length > 0 && (
        <div className="overflow-x-auto">
          <table className="w-full text-sm tabular-nums">
            <thead>
              <tr className="text-xs text-black/50 dark:text-white/50">
                <th className="py-1 text-left font-normal">引き落とし日</th>
                <th className="py-1 text-right font-normal">元金</th>
                <th className="py-1 text-right font-normal">利息</th>
                <th className="py-1 text-right font-normal">払う額</th>
                <th className="py-1 text-right font-normal">残高</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-black/5 dark:divide-white/5">
              {rows.map((row) => (
                <tr key={row.payment_date} className={row.overdue ? "text-amber-700 dark:text-amber-300" : undefined}>
                  <td className="py-1">
                    {formatDate(row.payment_date)}
                    {row.overdue && "（未登録）"}
                  </td>
                  <td className="py-1 text-right">{formatYen(row.principal)}</td>
                  <td className="py-1 text-right">{formatYen(row.interest)}</td>
                  <td className="py-1 text-right">{formatYen(row.payment)}</td>
                  <td className="py-1 text-right">{formatYen(row.balance_after)}</td>
                </tr>
              ))}
            </tbody>
          </table>
          {card.schedule.length > SCHEDULE_PREVIEW && (
            <button
              type="button"
              onClick={() => setShowAll((v) => !v)}
              className="mt-1 text-xs text-blue-600 hover:underline dark:text-blue-400"
            >
              {showAll ? "はじめの分だけ見る" : `全部の予定を見る（${card.schedule.length} 回）`}
            </button>
          )}
        </div>
      )}

      {card.balance === 0 && !form && (
        <p className={hintClass}>
          リボの残高はありません。仕訳の一覧で、1 回払いのカード払いを「リボにする」か、今の残高を登録してください。
        </p>
      )}

      {form === "payment" && <PaymentForm card={card} onSaved={saved} onCancel={() => setForm(null)} />}
      {form === "opening" && <OpeningForm card={card} onSaved={saved} onCancel={() => setForm(null)} />}

      {!form && (
        <div className="flex flex-wrap justify-end gap-2">
          <button type="button" onClick={() => setForm("opening")} className={buttonClass}>
            今の残高を登録
          </button>
          {card.balance > 0 && (
            <button type="button" onClick={() => setForm("payment")} className={primaryButtonClass}>
              引き落としを登録
            </button>
          )}
        </div>
      )}
    </li>
  );
}

// カードのリボ払い（M50）。カードごとの残高・次の引き落とし・払い終わる月・これから払う利息と、毎月の予定
export default function CardRevolvingsSection() {
  const router = useRouter();
  const [data, setData] = useState<CardRevolvings | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [reloadCount, setReloadCount] = useState(0);
  // 通帳から「#revolving-<カードの ID>」で開いたカード（M51）
  const [targetCardId] = useState<number | null>(() => {
    if (typeof window === "undefined") return null;

    const match = window.location.hash.match(/^#revolving-(\d+)$/);
    return match ? Number(match[1]) : null;
  });

  // 読み込んだあと、通帳から開いたカードまでスクロールする
  useEffect(() => {
    if (!data || targetCardId === null) return;

    document.getElementById(`revolving-${targetCardId}`)?.scrollIntoView({ block: "start" });
  }, [data, targetCardId]);

  useEffect(() => {
    let cancelled = false;

    getCardRevolvings()
      .then((result) => {
        if (!cancelled) setData(result);
      })
      .catch((e) => {
        if (cancelled) return;

        if (e instanceof ApiError && e.status === 401) {
          router.replace("/login");
          return;
        }

        setError("リボの残りの取得に失敗しました。時間をおいて再度お試しください。");
      });

    return () => {
      cancelled = true;
    };
  }, [router, reloadCount]);

  return (
    <section className="flex flex-col gap-3">
      <h2 className="text-base font-semibold text-foreground">リボの残り</h2>

      {error && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">{error}</p>
      )}

      {!data && !error && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>}

      {data && data.cards.length === 0 && (
        <p className="rounded-xl border border-dashed border-black/15 px-4 py-6 text-center text-sm text-black/50 dark:border-white/15 dark:text-white/50">
          リボ払いを設定したカードはありません。「設定」の「クレジットカード」で、リボの方式・毎月の額・年率を入れると使えます。
        </p>
      )}

      {data && data.cards.length > 0 && (
        <ul className="flex flex-col gap-3 lg:grid lg:grid-cols-2 lg:items-start">
          {data.cards.map((card) => (
            <CardPanel
              key={card.card.account_id}
              card={card}
              openPayment={card.card.account_id === targetCardId}
              onChanged={() => setReloadCount((n) => n + 1)}
            />
          ))}
        </ul>
      )}

      <p className={hintClass}>
        予定は、この先リボを増やさないとしたときの見込みです。利息は 残高 × 年率 × 日数 ÷ 365 で計算するので、カード会社の額と少しずれることがあります。毎月の引き落としは明細の通りに直して登録してください。
      </p>
    </section>
  );
}
