"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { localToday } from "@/lib/dates/localToday";
import { getAssetAccounts, type AssetAccount } from "@/lib/masters/assetAccounts";
import {
  createPayLaterPayment,
  getPayLaterBills,
  type PayLaterBill,
  type PayLaterBills,
  type PayLaterBillStatus,
  type PayLaterItem
} from "@/lib/reports/payLaterBills";

// 払うのに使える口座: 現金・預金・電子マネー
const SPENDABLE_ASSET_TYPES = [1, 2, 3];

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

function formatDate(date: string) {
  return date.replaceAll("-", "/");
}

// 期日までの日数の言い方
function dueText(bill: PayLaterBill, today: string) {
  const days = Math.round((Date.parse(bill.due_date) - Date.parse(today)) / 86_400_000);
  if (days < 0) return `期日を ${-days} 日過ぎています`;
  if (days === 0) return "今日が期日";

  return `あと ${days} 日`;
}

const STATUS_CLASSES: Record<PayLaterBillStatus, string> = {
  overdue: "border-red-300 bg-red-50 dark:border-red-800 dark:bg-red-950/40",
  soon: "border-amber-300 bg-amber-50 dark:border-amber-800 dark:bg-amber-950/30",
  later: "border-black/10 bg-white dark:border-white/10 dark:bg-black/20"
};

const STATUS_TEXT_CLASSES: Record<PayLaterBillStatus, string> = {
  overdue: "text-red-700 dark:text-red-300",
  soon: "text-amber-800 dark:text-amber-300",
  later: "text-black/55 dark:text-white/55"
};

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "pay_later_bill_not_found":
        return "この請求は払った登録があるか、見つかりません。画面を再読み込みしてください。";
      case "asset_account_not_found":
        return "払った口座が見つかりません。現金・預金・電子マネーの口座を選んでください。";
      case "fee_account_not_found":
        return "手数料・延滞金を入れる費用科目「手数料」が見つかりません。「設定」の「科目」で、名前が「手数料」の費用科目を作ってください。";
    }

    if (error.data?.errors?.length) {
      return "払った日、口座、手数料・延滞金（0 以上の整数）を入れてください。";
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

const isAmount = (value: string) => value.trim() === "" || /^\d+$/.test(value.trim());

function Items({ items }: { items: PayLaterItem[] }) {
  return (
    <ul className="flex flex-col gap-0.5">
      {items.map((item) => (
        <li key={item.journal_id} className="flex items-baseline gap-2 text-xs text-black/65 dark:text-white/65">
          <span className="tabular-nums">{formatDate(item.journal_date)}</span>
          <Link
            href={`/journal-entries/${item.journal_id}`}
            className="min-w-0 flex-1 truncate underline-offset-2 hover:underline"
          >
            {item.store_name || "（店名なし）"}
          </Link>
          <span className="tabular-nums">{formatYen(item.amount)}</span>
        </li>
      ))}
    </ul>
  );
}

type PaymentFormProps = {
  bill: PayLaterBill;
  accounts: AssetAccount[];
  onSaved: () => void;
  onCancel: () => void;
};

// 1 つの請求を払った登録。手数料（コンビニ払いなど）と延滞金は、払ったときの額を入れる
function PaymentForm({ bill, accounts, onSaved, onCancel }: PaymentFormProps) {
  const router = useRouter();
  const [paymentDate, setPaymentDate] = useState(localToday());
  const [accountId, setAccountId] = useState(String(accounts[0]?.id ?? ""));
  const [fee, setFee] = useState("");
  const [lateFee, setLateFee] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const total = bill.amount + (Number(fee.trim()) || 0) + (Number(lateFee.trim()) || 0);
  const isComplete = paymentDate && accountId && isAmount(fee) && isAmount(lateFee);

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);

    try {
      await createPayLaterPayment({
        credit_ids: bill.credit_ids,
        payment_date: paymentDate,
        asset_account_id: Number(accountId),
        fee: Number(fee.trim() || 0),
        late_fee: Number(lateFee.trim() || 0)
      });
      onSaved();
    } catch (err) {
      if (err instanceof ApiError && err.status === 401) {
        router.replace("/login");
        return;
      }

      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <form onSubmit={submit} className="flex flex-col gap-2 border-t border-black/10 pt-2 dark:border-white/10">
      {error && <p className="text-sm text-red-600 dark:text-red-400">{error}</p>}
      <div className="flex flex-wrap items-center gap-2">
        <input
          type="date"
          aria-label="払った日"
          value={paymentDate}
          onChange={(e) => setPaymentDate(e.target.value)}
          required
          className={inputClass}
        />
        <select
          aria-label="払った口座"
          value={accountId}
          onChange={(e) => setAccountId(e.target.value)}
          required
          className={`${inputClass} min-w-0 flex-1`}
        >
          <option value="">払った口座を選択</option>
          {accounts.map((account) => (
            <option key={account.id} value={account.id}>
              {account.name}
            </option>
          ))}
        </select>
      </div>
      <div className="flex flex-wrap items-center gap-2 text-sm">
        <label className="flex items-center gap-1">
          <span className="shrink-0">手数料</span>
          <input
            type="text"
            inputMode="numeric"
            aria-label="手数料"
            placeholder="0"
            value={fee}
            onChange={(e) => setFee(e.target.value)}
            className={`${inputClass} w-24 text-right`}
          />
          <span>円</span>
        </label>
        <label className="flex items-center gap-1">
          <span className="shrink-0">延滞金</span>
          <input
            type="text"
            inputMode="numeric"
            aria-label="延滞金"
            placeholder="0"
            value={lateFee}
            onChange={(e) => setLateFee(e.target.value)}
            className={`${inputClass} w-24 text-right`}
          />
          <span>円</span>
        </label>
      </div>
      <p className={hintClass}>
        払った額 {formatYen(total)}（請求 {formatYen(bill.amount)} + 手数料・延滞金）。手数料・延滞金は費用「手数料」に入ります。
      </p>
      <div className="flex justify-end gap-2">
        <button type="button" onClick={onCancel} disabled={busy} className={buttonClass}>
          やめる
        </button>
        <button type="submit" disabled={busy || !isComplete} className={primaryButtonClass}>
          {busy ? "登録中..." : "払ったので登録"}
        </button>
      </div>
    </form>
  );
}

function billKey(bill: PayLaterBill) {
  return bill.credit_ids.join("-");
}

// 請求書で払う後払い（M52）の、まだ払っていない請求（期日の早い順）と、払った請求
export default function PayLaterBillsView() {
  const router = useRouter();
  const [data, setData] = useState<PayLaterBills | null>(null);
  const [accounts, setAccounts] = useState<AssetAccount[]>([]);
  const [reloadCount, setReloadCount] = useState(0);
  const [payingKey, setPayingKey] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;

    Promise.all([getPayLaterBills(), getAssetAccounts()])
      .then(([bills, assetAccounts]) => {
        if (cancelled) return;

        setData(bills);
        setAccounts(assetAccounts.filter((a) => SPENDABLE_ASSET_TYPES.includes(a.payment_method_type)));
      })
      .catch((e) => {
        if (cancelled) return;

        if (e instanceof ApiError && e.status === 401) {
          router.replace("/login");
          return;
        }

        setError("後払いの請求の取得に失敗しました。時間をおいて再度お試しください。");
      });

    return () => {
      cancelled = true;
    };
  }, [reloadCount, router]);

  if (error) return <p className="text-sm text-red-600 dark:text-red-400">{error}</p>;
  if (!data) return <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>;

  return (
    <div className="flex flex-col gap-6">
      {message && <p className="text-sm text-green-700 dark:text-green-300">{message}</p>}

      <section className="flex flex-col gap-3">
        <div className="flex items-baseline justify-between">
          <h2 className="text-base font-semibold text-foreground">まだ払っていない請求</h2>
          <span className="text-sm text-black/65 dark:text-white/65">
            合計 <span className="font-semibold tabular-nums text-foreground">{formatYen(data.unpaid_total)}</span>
          </span>
        </div>

        {data.bills.length === 0 ? (
          <p className={hintClass}>
            まだ払っていない請求はありません。後払いのサービスは「設定」の
            <Link href="/accounts/cards" className="mx-0.5 underline underline-offset-2">
              カード
            </Link>
            で登録し、お買い物登録の支払い方法で選びます。
          </p>
        ) : (
          <ul className="flex flex-col gap-3">
            {data.bills.map((bill) => {
              const key = billKey(bill);

              return (
                <li key={key} className={`flex flex-col gap-2 rounded-xl border px-4 py-3 ${STATUS_CLASSES[bill.status]}`}>
                  <div className="flex items-baseline gap-2">
                    <span className="min-w-0 flex-1 truncate text-sm font-medium text-foreground">{bill.service.name}</span>
                    <span className="text-base font-semibold tabular-nums text-foreground">{formatYen(bill.amount)}</span>
                  </div>
                  <div className="flex items-baseline gap-2 text-sm">
                    <span className="tabular-nums">期日 {formatDate(bill.due_date)}</span>
                    <span className={`text-xs font-medium ${STATUS_TEXT_CLASSES[bill.status]}`}>
                      {dueText(bill, data.today)}
                    </span>
                  </div>
                  <Items items={bill.items} />
                  {payingKey === key ? (
                    <PaymentForm
                      bill={bill}
                      accounts={accounts}
                      onCancel={() => setPayingKey(null)}
                      onSaved={() => {
                        setPayingKey(null);
                        setMessage(`${bill.service.name}の ${formatYen(bill.amount)} を払った登録をしました。`);
                        setReloadCount((n) => n + 1);
                      }}
                    />
                  ) : (
                    <div className="flex justify-end">
                      <button
                        type="button"
                        onClick={() => {
                          setMessage(null);
                          setPayingKey(key);
                        }}
                        className={buttonClass}
                      >
                        払った
                      </button>
                    </div>
                  )}
                </li>
              );
            })}
          </ul>
        )}
        <p className={hintClass}>
          月ごとにまとめて請求するサービスは、締め日までのお買い物を 1 つの請求にまとめます。期日の 7 日前から黄色、過ぎたら赤で出します（トップにも出ます）。
        </p>
      </section>

      <section className="flex flex-col gap-3">
        <h2 className="text-base font-semibold text-foreground">払った請求</h2>
        {data.paid.length === 0 ? (
          <p className={hintClass}>まだありません。</p>
        ) : (
          <ul className="flex flex-col divide-y divide-black/10 dark:divide-white/10">
            {data.paid.map((paid) => (
              <li key={paid.journal_id} className="flex flex-col gap-1 py-2.5">
                <div className="flex items-baseline gap-2 text-sm">
                  <span className="tabular-nums">{formatDate(paid.payment_date)}</span>
                  <span className="min-w-0 flex-1 truncate text-foreground">{paid.service?.name ?? "（不明なサービス）"}</span>
                  <span className="tabular-nums">{formatYen(paid.amount + paid.fee + paid.late_fee)}</span>
                </div>
                <span className={hintClass}>
                  {paid.due_date && `期日 ${formatDate(paid.due_date)}・`}
                  {paid.asset_account_name ?? "（不明な口座）"}で払った
                  {paid.fee > 0 && `・手数料 ${formatYen(paid.fee)}`}
                  {paid.late_fee > 0 && `・延滞金 ${formatYen(paid.late_fee)}`}
                </span>
                <Items items={paid.items} />
              </li>
            ))}
          </ul>
        )}
        <p className={hintClass}>
          払った登録を間違えたときは、
          <Link href="/journals" className="mx-0.5 underline underline-offset-2">
            仕訳一覧
          </Link>
          で「後払いを払った」の仕訳を削除すると、まだ払っていない請求に戻ります。最近の 20 件を出します。
        </p>
      </section>
    </div>
  );
}
