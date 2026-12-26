"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { getAssetAccounts, type AssetAccount } from "@/lib/masters/assetAccounts";
import { getBankAccountLedger, type BankAccountLedger, type LedgerEntry } from "@/lib/reports/bankAccountLedger";
import LedgerEntryPanel, { type LedgerEntryMode } from "./LedgerEntryPanel";
import DateInput from "@/app/components/DateInput";

const DEPOSIT_ASSET_TYPE = 2;

type Period = { from?: string; to?: string };

type Loaded = {
  key: string;
  data?: BankAccountLedger;
  error?: string;
};

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

// 年が同じ通帳の中で読みやすいよう「MM/DD」で表示する
function formatDate(date: string) {
  return date.slice(5).replace("-", "/");
}

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    if (error.status === 422) {
      return error.data?.errors?.join(" / ") ?? "期間の指定が正しくありません。";
    }

    if (error.status === 404) {
      return "口座が見つかりません。画面を再読み込みしてください。";
    }
  }

  return "通帳の取得に失敗しました。時間をおいて再度お試しください。";
}

// 決まった収支でまだ登録していない予定（M40）の印。押すと、決まった収支の画面（登録・今回はなし）へ
function RecurringBadge() {
  return (
    <Link
      href="/recurring-entries"
      className="shrink-0 rounded bg-violet-100 px-1.5 py-0.5 text-xs text-violet-800 dark:bg-violet-900/30 dark:text-violet-300"
    >
      決まった収支
    </Link>
  );
}

// リボ払いのまだ登録していない回の予定（M51）の印。押すと、カードの画面の「リボの残り」の登録欄を開く。
// 引き落とし日を過ぎて未登録の回は、本来の日を出す（今日の日付で入れている）
function RevolvingBadge({ entry }: { entry: LedgerEntry }) {
  return (
    <Link
      href={`/card-usages#revolving-${entry.card_account_id}`}
      className="shrink-0 rounded bg-purple-100 px-1.5 py-0.5 text-xs text-purple-800 dark:bg-purple-900/30 dark:text-purple-300"
    >
      {entry.overdue && entry.planned_date ? `リボ・${formatDate(entry.planned_date)} 分が未登録` : "リボ・登録"}
    </Link>
  );
}

// ローンのまだ登録していない返済の予定（M55）の印。押すと、「ローンの返済」のそのローンの登録欄を開く
function LoanBadge({ entry }: { entry: LedgerEntry }) {
  return (
    <Link
      href={`/loans#loan-${entry.loan_id}`}
      className="shrink-0 rounded bg-teal-100 px-1.5 py-0.5 text-xs text-teal-800 dark:bg-teal-900/30 dark:text-teal-300"
    >
      {entry.overdue && entry.planned_date ? `ローン・${formatDate(entry.planned_date)} 分が未登録` : "ローン・登録"}
    </Link>
  );
}

function entryKey(entry: LedgerEntry, index: number) {
  return `${entry.row_type}-${entry.date}-${entry.card_account_id ?? entry.loan_id ?? ""}-${entry.journal_ids[0] ?? entry.recurring_entry_id ?? entry.planned_date ?? index}`;
}

type EntryRowProps = {
  entry: LedgerEntry;
  open: boolean;
  onToggle: () => void;
};

function EntryRow({ entry, open, onToggle }: EntryRowProps) {
  const isCard = entry.row_type === "card_payment";
  const isShort = entry.balance < 0;

  const content = (
    <div className="flex flex-col gap-0.5">
      <div className="flex items-baseline gap-2">
        <span className="w-12 shrink-0 text-sm tabular-nums text-black/60 dark:text-white/60">
          {entry.row_type === "carried_over" ? "" : formatDate(entry.date)}
        </span>
        <span className="min-w-0 flex-1 truncate text-sm text-foreground">
          {entry.description ?? "(摘要なし)"}
          {isCard && ` (${entry.items.length} 件)`}
        </span>
        {entry.row_type === "recurring" && <RecurringBadge />}
            {entry.row_type === "revolving" && <RevolvingBadge entry={entry} />}
            {entry.row_type === "loan" && <LoanBadge entry={entry} />}
        {entry.scheduled && (
          <span className="shrink-0 rounded bg-amber-100 px-1.5 py-0.5 text-xs text-amber-800 dark:bg-amber-900/30 dark:text-amber-300">
            予定
          </span>
        )}
      </div>
      <div className="flex items-baseline justify-between gap-2 pl-14 text-sm tabular-nums">
        <span>
          {entry.withdrawal > 0 && <span className="text-red-700 dark:text-red-300">出金 {formatYen(entry.withdrawal)}</span>}
          {entry.deposit > 0 && <span className="text-blue-700 dark:text-blue-300">入金 {formatYen(entry.deposit)}</span>}
        </span>
        <span className={isShort ? "font-semibold text-red-700 dark:text-red-300" : "text-foreground"}>
          {isShort && "不足 "}
          {formatYen(entry.balance)}
        </span>
      </div>
    </div>
  );

  return (
    <li className={entry.scheduled ? "bg-amber-50/50 py-2.5 dark:bg-amber-900/10" : "py-2.5"}>
      {isCard ? (
        <button type="button" onClick={onToggle} aria-expanded={open} className="w-full text-left">
          {content}
        </button>
      ) : (
        content
      )}

      {/* カードの行は、同じ日・同じカードの引き落としのまとめ。開くと元のお買い物の内訳を出す */}
      {isCard && open && (
        <ul className="mt-2 flex flex-col gap-1 rounded-md bg-black/5 px-3 py-2 pl-14 text-xs dark:bg-white/5">
          {entry.items.map((item) => (
            <li key={item.journal_id} className="flex items-baseline justify-between gap-2">
              <span className="min-w-0 truncate">
                {formatDate(item.journal_date)} {item.store_name ?? ""}
              </span>
              <span className="tabular-nums">{formatYen(item.amount)}</span>
            </li>
          ))}
        </ul>
      )}
    </li>
  );
}

// PC: 通帳と同じ並び（日付・摘要・出金・入金・残高）の表の行（M31）。カードの行は、開くと内訳の行を下に出す
function EntryTableRows({ entry, open, onToggle }: EntryRowProps) {
  const isCard = entry.row_type === "card_payment";
  const isShort = entry.balance < 0;
  const description = (
    <>
      {entry.description ?? "(摘要なし)"}
      {isCard && ` (${entry.items.length} 件)`}
    </>
  );

  return (
    <>
      <tr className={entry.scheduled ? "bg-amber-50/50 dark:bg-amber-900/10" : ""}>
        <td className="px-3 py-2 whitespace-nowrap tabular-nums text-black/60 dark:text-white/60">
          {entry.row_type === "carried_over" ? "" : formatDate(entry.date)}
        </td>
        <td className="px-3 py-2">
          <span className="flex items-baseline gap-2">
            {isCard ? (
              <button type="button" onClick={onToggle} aria-expanded={open} className="text-left underline decoration-dotted">
                {description}
              </button>
            ) : (
              <span>{description}</span>
            )}
            {entry.row_type === "recurring" && <RecurringBadge />}
            {entry.row_type === "revolving" && <RevolvingBadge entry={entry} />}
            {entry.row_type === "loan" && <LoanBadge entry={entry} />}
            {entry.scheduled && (
              <span className="shrink-0 rounded bg-amber-100 px-1.5 py-0.5 text-xs text-amber-800 dark:bg-amber-900/30 dark:text-amber-300">
                予定
              </span>
            )}
          </span>
        </td>
        <td className="px-3 py-2 text-right tabular-nums text-red-700 dark:text-red-300">
          {entry.withdrawal > 0 && formatYen(entry.withdrawal)}
        </td>
        <td className="px-3 py-2 text-right tabular-nums text-blue-700 dark:text-blue-300">
          {entry.deposit > 0 && formatYen(entry.deposit)}
        </td>
        <td className={`px-3 py-2 text-right tabular-nums ${isShort ? "font-semibold text-red-700 dark:text-red-300" : ""}`}>
          {isShort && "不足 "}
          {formatYen(entry.balance)}
        </td>
      </tr>
      {isCard &&
        open &&
        entry.items.map((item) => (
          <tr key={item.journal_id} className="bg-black/[0.03] text-xs dark:bg-white/5">
            <td />
            <td className="px-3 py-1.5">
              {formatDate(item.journal_date)} {item.store_name ?? ""}
            </td>
            <td className="px-3 py-1.5 text-right tabular-nums">{formatYen(item.amount)}</td>
            <td colSpan={2} />
          </tr>
        ))}
    </>
  );
}

// 預金口座の通帳。繰越から残高を積み上げ、未来の引き落とし予定と残高の不足も出す
type Panel = {
  mode: LedgerEntryMode;
  // 残高不足の警告から開いたときの、足りない額と足りなくなる日
  amount?: number;
  deadline?: string;
};

type Props = {
  // はじめに開く口座（残高不足の警告から）。預金口座に無ければ、最初の口座を開く
  initialAccountId?: number | null;
  // 残高不足の警告の「入れる」から開いたとき、「入れる」の欄を足りない額で開く
  initialDeposit?: { amount: number; deadline?: string } | null;
};

export default function BankAccountLedgerView({ initialAccountId = null, initialDeposit = null }: Props) {
  const router = useRouter();
  const [accounts, setAccounts] = useState<AssetAccount[] | null>(null);
  // 本人の資産の口座すべて（通帳から登録するときの、振替の相手の候補）
  const [assetAccounts, setAssetAccounts] = useState<AssetAccount[]>([]);
  const [panel, setPanel] = useState<Panel | null>(() =>
    initialDeposit ? { mode: "in", amount: initialDeposit.amount, deadline: initialDeposit.deadline } : null
  );
  // 登録したら通帳を読み直す（増やすと key が変わる）
  const [reloadSeq, setReloadSeq] = useState(0);
  const [notice, setNotice] = useState<string | null>(null);
  const [accountId, setAccountId] = useState<number | null>(null);
  // 空の日付は、Rails の既定の期間（先月の初め〜最後の予定日）を使う
  const [period, setPeriod] = useState<Period>({});
  const [loaded, setLoaded] = useState<Loaded | null>(null);
  const [openKeys, setOpenKeys] = useState<Set<string>>(new Set());
  const [accountError, setAccountError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;

    getAssetAccounts()
      .then((data) => {
        if (cancelled) return;

        const deposits = data.filter((account) => account.payment_method_type === DEPOSIT_ASSET_TYPE);
        setAccounts(deposits);
        setAssetAccounts(data);
        const initial = deposits.find((account) => account.id === initialAccountId)?.id;
        setAccountId((current) => current ?? initial ?? deposits[0]?.id ?? null);
      })
      .catch((e) => {
        if (cancelled) return;

        if (e instanceof ApiError && e.status === 401) {
          router.replace("/login");
          return;
        }

        setAccountError("口座の取得に失敗しました。時間をおいて再度お試しください。");
      });

    return () => {
      cancelled = true;
    };
  }, [router, initialAccountId]);

  const key = `${accountId}|${period.from ?? ""}|${period.to ?? ""}|${reloadSeq}`;

  useEffect(() => {
    if (accountId === null) return;

    let cancelled = false;

    getBankAccountLedger(accountId, period)
      .then((data) => {
        if (!cancelled) setLoaded({ key, data });
      })
      .catch((e) => {
        if (cancelled) return;

        if (e instanceof ApiError && e.status === 401) {
          router.replace("/login");
          return;
        }

        setLoaded({ key, error: errorMessage(e) });
      });

    return () => {
      cancelled = true;
    };
  }, [key, accountId, period, router]);

  const current = loaded?.key === key ? loaded : null;
  const selectedAccount = accounts?.find((account) => account.id === accountId) ?? null;
  const data = current?.data;
  const shortEntry = data?.entries.find((entry) => entry.balance < 0);

  const toggle = (entryId: string) => {
    setOpenKeys((keys) => {
      const next = new Set(keys);
      if (next.has(entryId)) {
        next.delete(entryId);
      } else {
        next.add(entryId);
      }
      return next;
    });
  };

  const inputClass =
    "min-w-0 flex-1 rounded-md border border-black/15 px-3 py-2 text-sm focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 dark:border-white/15 dark:bg-black/20";

  if (accountError) {
    return (
      <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
        {accountError}
      </p>
    );
  }

  if (accounts !== null && accounts.length === 0) {
    return (
      <p className="rounded-xl border border-dashed border-black/15 px-4 py-8 text-center text-sm text-black/50 dark:border-white/15 dark:text-white/50">
        預金口座がありません。「口座・カード・科目の管理」から追加してください。
      </p>
    );
  }

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-col gap-4 lg:max-w-md">
        <select
          aria-label="口座"
          value={accountId ?? ""}
          onChange={(e) => {
            setAccountId(Number(e.target.value));
            setOpenKeys(new Set());
            setPanel(null);
            setNotice(null);
          }}
          className={inputClass}
        >
          {(accounts ?? []).map((account) => (
            <option key={account.id} value={account.id}>
              {account.name}
            </option>
          ))}
        </select>

        <div className="flex flex-wrap items-center gap-2">
          <DateInput
            label="開始日"
            value={period.from ?? data?.from ?? ""}
            onChange={(value) => setPeriod((p) => ({ ...p, from: value || undefined }))}
          />
          <span className="text-sm text-black/50 dark:text-white/50">〜</span>
          <DateInput
            label="終了日"
            value={period.to ?? data?.to ?? ""}
            onChange={(value) => setPeriod((p) => ({ ...p, to: value || undefined }))}
          />
        </div>
      </div>

      {/* 通帳から、この口座への預け入れ・引き出し・支払いを登録する（M39） */}
      {selectedAccount && !panel && (
        <div className="flex gap-2 lg:max-w-md">
          {(
            [
              ["in", "入れる"],
              ["out", "出す"],
              ["pay", "払う"]
            ] as const
          ).map(([mode, label]) => (
            <button
              key={mode}
              type="button"
              onClick={() => {
                setPanel({ mode });
                setNotice(null);
              }}
              className="flex-1 rounded-md border border-black/15 px-3 py-2 text-sm font-medium text-foreground hover:border-blue-500 dark:border-white/15"
            >
              {label}
            </button>
          ))}
        </div>
      )}

      {selectedAccount && panel && (
        <LedgerEntryPanel
          key={`${selectedAccount.id}-${panel.mode}`}
          account={selectedAccount}
          assetAccounts={assetAccounts}
          mode={panel.mode}
          initialAmount={panel.amount}
          deadline={panel.deadline}
          onCancel={() => setPanel(null)}
          onDone={(date) => {
            setPanel(null);
            setReloadSeq((n) => n + 1);
            // 警告から開いたときの「入れる額」を URL から外す（読み直しでまた開かないように）
            window.history.replaceState(null, "", `/bank-account-ledgers?account=${selectedAccount.id}`);
            const outside = data && (date < data.from || date > data.to);
            setNotice(
              outside
                ? `登録しました。${formatDate(date)} は表示している期間の外なので、期間を変えると見られます。`
                : "登録しました。"
            );
          }}
        />
      )}

      {notice && (
        <p className="rounded-md bg-green-50 px-3 py-2 text-sm text-green-800 dark:bg-green-900/30 dark:text-green-300">
          {notice}
        </p>
      )}

      {current?.error && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          {current.error}
        </p>
      )}

      {!current && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>}

      {data && (
        <>
          {shortEntry && (
            <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
              {formatDate(shortEntry.date)} に残高が {formatYen(-shortEntry.balance)} 足りなくなります。
            </p>
          )}

          <ul className="flex flex-col divide-y divide-black/10 rounded-xl border border-black/10 bg-white px-4 shadow-sm lg:hidden dark:divide-white/10 dark:border-white/10 dark:bg-black/20">
            {data.entries.map((entry, index) => {
              const id = entryKey(entry, index);

              return <EntryRow key={id} entry={entry} open={openKeys.has(id)} onToggle={() => toggle(id)} />;
            })}
          </ul>
          <div className="hidden overflow-x-auto rounded-xl border border-black/10 bg-white shadow-sm lg:block dark:border-white/10 dark:bg-black/20">
            <table className="w-full text-sm">
              <thead className="border-b border-black/10 text-left text-xs text-black/50 dark:border-white/10 dark:text-white/50">
                <tr>
                  <th className="w-20 px-3 py-2 font-normal">日付</th>
                  <th className="px-3 py-2 font-normal">摘要</th>
                  <th className="w-32 px-3 py-2 text-right font-normal">出金</th>
                  <th className="w-32 px-3 py-2 text-right font-normal">入金</th>
                  <th className="w-36 px-3 py-2 text-right font-normal">残高</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-black/10 dark:divide-white/10">
                {data.entries.map((entry, index) => {
                  const id = entryKey(entry, index);

                  return <EntryTableRows key={id} entry={entry} open={openKeys.has(id)} onToggle={() => toggle(id)} />;
                })}
              </tbody>
            </table>
          </div>

          <p className="text-xs text-black/50 dark:text-white/50">
            今日（{formatDate(data.today)}）より後の行は予定です。カードの引き落としは、同じ日・同じカードの分を 1 行にまとめています（タップ・クリックで内訳）。
            「決まった収支」の行は、まだ登録していない決まった収支の予定です（金額は目安。押すと決まった収支の画面へ）。
          </p>
        </>
      )}
    </div>
  );
}
