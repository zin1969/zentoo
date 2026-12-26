"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import {
  deleteJournal,
  getJournals,
  isEditableJournal,
  isIncomeJournal,
  isJournalKind,
  isSettlementJournal,
  isTransferJournal,
  type Journal,
  type JournalPage
} from "@/lib/journals/journals";
import DirectDebitDateEditor from "./DirectDebitDateEditor";
import RevolvingToggle from "./RevolvingToggle";
import { journalListUrl, rememberJournalListUrl } from "@/lib/journals/journalListUrl";
import { currentMonth, periodPresets, type Period } from "@/lib/journals/periodPresets";
import JournalSearch, {
  EMPTY_CONDITIONS,
  hasConditions,
  parseAccountKey,
  type JournalSearchConditions
} from "./JournalSearch";
import DateInput from "@/app/components/DateInput";

type Loaded = {
  key: string;
  data?: JournalPage;
  error?: string;
};

function formatYen(amount: number) {
  return `¥${amount.toLocaleString("ja-JP")}`;
}

function errorMessage(error: unknown) {
  if (error instanceof ApiError && error.status === 422) {
    return error.data?.errors?.join(" / ") ?? "期間か検索の条件の指定が正しくありません。";
  }

  return "仕訳の取得に失敗しました。時間をおいて再度お試しください。";
}

function deleteErrorMessage(error: unknown) {
  if (error instanceof ApiError && error.status === 404) {
    return "この仕訳は見つかりませんでした。すでに削除されている可能性があります。";
  }

  if (error instanceof ApiError && error.data?.error === "direct_debit_journal_not_deletable") {
    return "引き落とし仕訳だけは削除できません。元のカード払いの仕訳を削除してください。";
  }

  if (error instanceof ApiError && error.data?.error === "pay_later_already_paid") {
    return "払った登録のある後払いのお買い物は、削除できません。先に払った登録の仕訳を削除してください。";
  }

  if (error instanceof ApiError && error.data?.error === "loan_opening_not_deletable") {
    return "ローンの開始残高は削除できません。額は「ローンの返済」の画面の「変更」で直し、やめるときはローンを削除してください。";
  }

  return "仕訳の削除に失敗しました。時間をおいて再度お試しください。";
}

// 仕訳は DB から完全に消えるので、内容が分かる形で確認する
function deleteConfirmMessage(journal: Journal) {
  const total = journal.debits.reduce((sum, debit) => sum + debit.amount, 0);
  const lines = [
    "この仕訳を削除しますか？削除すると元に戻せません。",
    "",
    `${journal.journal_date} ${storeLabel(journal)} ${formatYen(total)}`
  ];

  if (journal.direct_debit_journal_ids.length > 1) {
    lines.push("", `分割払いの引き落とし仕訳（${journal.direct_debit_journal_ids.length} 回分）も一緒に削除されます。`);
  } else if (journal.direct_debit_journal_id) {
    lines.push("", `カードの引き落とし仕訳（#${journal.direct_debit_journal_id}）も一緒に削除されます。`);
  }

  return lines.join("\n");
}

// 払うカードへの請求（M53。引き落とし先がカードのカードの引き落とし仕訳）。貸方がカード
function isCardCharge(journal: Journal) {
  return journal.original_journal_id !== null && journal.credits.some((credit) => credit.element_type === 2);
}

function DirectDebitBadge({ journal }: { journal: Journal }) {
  if (isCardCharge(journal)) {
    return (
      <span className="rounded bg-amber-100 px-1.5 py-0.5 text-xs text-amber-800 dark:bg-amber-900/30 dark:text-amber-300">
        カードへの請求（元の仕訳 #{journal.original_journal_id}）
      </span>
    );
  }

  if (journal.original_journal_id) {
    return (
      <span className="rounded bg-amber-100 px-1.5 py-0.5 text-xs text-amber-800 dark:bg-amber-900/30 dark:text-amber-300">
        カード引き落とし（元の仕訳 #{journal.original_journal_id}）
        {journal.installment_number !== null &&
          `・分割 ${journal.installment_number}/${journal.installment_count} 回`}
        {journal.payment_date_overridden && "・日付を変更済み"}
      </span>
    );
  }

  // 分割払い（M49）は回数と手数料を出す。引き落とし仕訳は回数分ある
  const installment = journal.credits.find((credit) => credit.installment_count > 1);
  if (installment) {
    return (
      <span className="rounded bg-blue-100 px-1.5 py-0.5 text-xs text-blue-800 dark:bg-blue-900/30 dark:text-blue-300">
        カード払い（分割 {installment.installment_count} 回
        {installment.installment_fee > 0 && `・手数料 ${formatYen(installment.installment_fee)}`}、引き落とし #
        {journal.direct_debit_journal_ids.join("・#")}）
      </span>
    );
  }

  // リボ払い（M50）にしたカード払い。引き落とし仕訳は無く、カードのリボの残高に入る
  if (journal.credits.some((credit) => credit.revolving)) {
    return (
      <span className="rounded bg-purple-100 px-1.5 py-0.5 text-xs text-purple-800 dark:bg-purple-900/30 dark:text-purple-300">
        カード払い（リボ）
      </span>
    );
  }

  // 請求書の後払い（M52）。期日と、払ったかどうか
  const payLater = journal.credits.find((credit) => credit.due_date !== null);
  if (payLater) {
    return (
      <span className="rounded bg-teal-100 px-1.5 py-0.5 text-xs text-teal-800 dark:bg-teal-900/30 dark:text-teal-300">
        後払い（期日 {payLater.due_date}
        {payLater.pay_later_paid_journal_id !== null
          ? `・払った #${payLater.pay_later_paid_journal_id}`
          : "・まだ払っていない"}
        ）
      </span>
    );
  }

  if (journal.pay_later_payment) {
    return (
      <span className="rounded bg-teal-100 px-1.5 py-0.5 text-xs text-teal-800 dark:bg-teal-900/30 dark:text-teal-300">
        後払いを払った
      </span>
    );
  }

  if (journal.loan_payment) {
    return (
      <span className="rounded bg-indigo-100 px-1.5 py-0.5 text-xs text-indigo-800 dark:bg-indigo-900/30 dark:text-indigo-300">
        ローンの返済
      </span>
    );
  }

  if (journal.revolving_payment) {
    return (
      <span className="rounded bg-purple-100 px-1.5 py-0.5 text-xs text-purple-800 dark:bg-purple-900/30 dark:text-purple-300">
        リボの引き落とし
      </span>
    );
  }

  if (journal.direct_debit_journal_id) {
    return (
      <span className="rounded bg-blue-100 px-1.5 py-0.5 text-xs text-blue-800 dark:bg-blue-900/30 dark:text-blue-300">
        カード払い（引き落とし #{journal.direct_debit_journal_id}）
      </span>
    );
  }

  return null;
}

// お買い物・収入・振替は、それぞれの画面で直したり、コピーして新しく登録したりできる。精算は直せるが、コピーはしない。
// それ以外の仕訳（開始残高・株の売買など）は、削除して登録し直す
function journalPath(journal: Journal) {
  if (isSettlementJournal(journal)) return `/settlement-journals/${journal.id}`;
  if (isEditableJournal(journal)) return `/journal-entries/${journal.id}`;
  if (isIncomeJournal(journal)) return `/income-journals/${journal.id}`;
  if (isTransferJournal(journal)) return `/transfer-journals/${journal.id}`;

  return null;
}

// お店を入れずに登録したお買い物（かんたん入力。M56）は「（店名なし）」と出す
function storeLabel(journal: Journal) {
  return journal.store_name || (isEditableJournal(journal) ? "（店名なし）" : "");
}

type JournalRowProps = {
  journal: Journal;
  deleting: boolean;
  onDelete: (journal: Journal) => void;
  onChanged: () => void;
};

const mutedXs = "text-xs text-black/50 dark:text-white/50";

// お買い物登録で入れた値引き（M37）。"percent" は %、それ以外は円
function discountLabel(value: number, unit: string | null) {
  return unit === "percent" ? `${value}%` : formatYen(value);
}

// レシート全体の値引き（小計から・合計から）。無ければ null
function receiptDiscountText(journal: Journal) {
  const parts = [
    journal.subtotal_discount_value !== null &&
      `小計から −${discountLabel(journal.subtotal_discount_value, journal.subtotal_discount_unit)}`,
    journal.total_discount !== null && `合計から −${formatYen(journal.total_discount)}`
  ].filter((part): part is string => typeof part === "string");

  return parts.length > 0 ? `レシートの値引き: ${parts.join("・")}` : null;
}

function DebitLines({ journal }: { journal: Journal }) {
  const receiptDiscount = receiptDiscountText(journal);

  return (
    <>
      {journal.debits.map((debit, i) => (
        <div key={i} className="flex flex-col">
          <span>{debit.account_name ?? "(不明な科目)"}</span>
          {debit.item_name && <span className={mutedXs}>{debit.item_name}</span>}
          {debit.discount_value !== null && (
            <span className={mutedXs}>
              値引き −{discountLabel(debit.discount_value, debit.discount_unit)}
              {debit.entered_amount !== null && `（${formatYen(debit.entered_amount)} から）`}
            </span>
          )}
          {debit.shares !== null && <span className={mutedXs}>+{debit.shares.toLocaleString("ja-JP")} 株</span>}
          {debit.tags.length > 0 && (
            <span className="flex flex-wrap gap-1">
              {debit.tags.map((tag) => (
                <span
                  key={tag.id}
                  className="rounded bg-violet-100 px-1.5 py-0.5 text-xs text-violet-800 dark:bg-violet-900/30 dark:text-violet-300"
                >
                  #{tag.name}
                </span>
              ))}
            </span>
          )}
          <span className="text-right tabular-nums">{formatYen(debit.amount)}</span>
        </div>
      ))}
      {receiptDiscount && <span className={mutedXs}>{receiptDiscount}</span>}
    </>
  );
}

function CreditLines({ journal }: { journal: Journal }) {
  return (
    <>
      {journal.credits.map((credit, i) => (
        <div key={i} className="flex flex-col">
          <span>{credit.account_name ?? "(不明な科目)"}</span>
          {credit.shares !== null && <span className={mutedXs}>−{credit.shares.toLocaleString("ja-JP")} 株</span>}
          <span className="text-right tabular-nums">{formatYen(credit.amount)}</span>
        </div>
      ))}
    </>
  );
}

// コピー・修正・削除のボタン。コピー（緑）と修正（琥珀色）は、開いた画面の帯・登録ボタンと同じ色にして見分けやすくする。引き落とし仕訳は自動で作られたものなので、日付だけを変えられる（修正・削除は元のカード払いの仕訳から）
function JournalActions({ journal, deleting, onDelete, onChanged }: JournalRowProps) {
  const path = journalPath(journal);
  const copyable = !isSettlementJournal(journal);

  // 払うカードへの請求（M53）の日付は変えない（元のカード払いの仕訳を直す）
  if (isCardCharge(journal)) return null;

  if (journal.original_journal_id !== null) {
    return <DirectDebitDateEditor journal={journal} onChanged={onChanged} />;
  }

  return (
    <div className="flex flex-wrap justify-end gap-2">
      {path && (
        <>
          {/* 同じ内容で、日付を今日にして新しく登録する（元の仕訳は変えない） */}
          {copyable && (
            <Link
              href={`${path}/copy`}
              className="rounded-md border border-emerald-400 px-3 py-1.5 text-sm text-emerald-700 dark:border-emerald-700 dark:text-emerald-300"
            >
              コピー
            </Link>
          )}
          <Link
            href={`${path}/edit`}
            className="rounded-md border border-amber-400 px-3 py-1.5 text-sm text-amber-700 dark:border-amber-700 dark:text-amber-300"
          >
            修正
          </Link>
        </>
      )}
      <RevolvingToggle journal={journal} onChanged={onChanged} />
      <button
        type="button"
        disabled={deleting}
        onClick={() => onDelete(journal)}
        className="rounded-md border border-red-300 px-3 py-1.5 text-sm text-red-700 disabled:cursor-not-allowed disabled:opacity-40 dark:border-red-800 dark:text-red-300"
      >
        {deleting ? "削除中..." : "削除"}
      </button>
    </div>
  );
}

// スマホ: 仕訳ごとのカード
function JournalCard(props: JournalRowProps) {
  const { journal } = props;

  return (
    <li className="flex flex-col gap-2 rounded-xl border border-black/10 bg-white p-4 shadow-sm dark:border-white/10 dark:bg-black/20">
      <div className="flex items-baseline justify-between gap-2">
        <span className="text-sm font-medium text-foreground">{journal.journal_date}</span>
        <span className="min-w-0 truncate text-sm text-black/60 dark:text-white/60">{storeLabel(journal)}</span>
      </div>

      <DirectDebitBadge journal={journal} />

      <div className="grid grid-cols-2 gap-3 text-sm">
        <div className="flex flex-col gap-1">
          <span className={mutedXs}>借方</span>
          <DebitLines journal={journal} />
        </div>
        <div className="flex flex-col gap-1">
          <span className={mutedXs}>貸方</span>
          <CreditLines journal={journal} />
        </div>
      </div>

      <JournalActions {...props} />
    </li>
  );
}

// PC: 1 つの仕訳を表の 1 行に（M31）
function JournalTableRow(props: JournalRowProps) {
  const { journal } = props;

  return (
    <tr className="align-top">
      <td className="px-3 py-3 whitespace-nowrap tabular-nums">{journal.journal_date}</td>
      <td className="px-3 py-3">
        <div className="flex flex-col items-start gap-1">
          <span>{storeLabel(journal)}</span>
          <DirectDebitBadge journal={journal} />
        </div>
      </td>
      <td className="px-3 py-3">
        <div className="flex flex-col gap-1.5">
          <DebitLines journal={journal} />
        </div>
      </td>
      <td className="px-3 py-3">
        <div className="flex flex-col gap-1.5">
          <CreditLines journal={journal} />
        </div>
      </td>
      <td className="px-3 py-3">
        <JournalActions {...props} />
      </td>
    </tr>
  );
}

const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

// URL で渡された初期の条件（予算の画面から開くとき、修正の画面から戻るときなど）。形の合わないものは使わない
type InitialConditions = {
  from: string;
  to: string;
  all?: boolean;
  q?: string;
  accountKey: string;
  tagId: string;
  kind?: string;
  page?: string;
};

export default function JournalList({ initial }: { initial?: InitialConditions } = {}) {
  const router = useRouter();
  // 最初は今月
  const [range, setRange] = useState<Period>(() =>
    initial && DATE_PATTERN.test(initial.from) && DATE_PATTERN.test(initial.to)
      ? { from: initial.from, to: initial.to }
      : currentMonth()
  );
  // 期間を外して、全期間から探す
  const [allPeriods, setAllPeriods] = useState(initial?.all ?? false);
  const [conditions, setConditions] = useState<JournalSearchConditions>(() => ({
    ...EMPTY_CONDITIONS,
    q: initial?.q ?? "",
    accountKey: initial && parseAccountKey(initial.accountKey) ? initial.accountKey : "",
    tagId: initial && /^\d+$/.test(initial.tagId) ? initial.tagId : "",
    kind: initial?.kind && isJournalKind(initial.kind) ? initial.kind : ""
  }));
  const [page, setPage] = useState(() => (initial?.page && /^[1-9]\d*$/.test(initial.page) ? Number(initial.page) : 1));
  const [loaded, setLoaded] = useState<Loaded | null>(null);
  // 削除や引き落とし日の変更のあとに、同じ期間・ページを読み直すための番号
  const [reloadCount, setReloadCount] = useState(0);
  const [deletingId, setDeletingId] = useState<number | null>(null);
  const [deleteError, setDeleteError] = useState<string | null>(null);

  const from = allPeriods ? undefined : range.from;
  const to = allPeriods ? undefined : range.to;
  const q = conditions.q.trim();
  const { accountKey, tagId, kind } = conditions;
  const key = JSON.stringify([from, to, q, accountKey, tagId, kind, page, reloadCount]);
  const loading = loaded?.key !== key;

  useEffect(() => {
    let cancelled = false;

    getJournals({
      from,
      to,
      page,
      q,
      account: parseAccountKey(accountKey),
      tagId: tagId ? Number(tagId) : undefined,
      kind: kind || undefined
    })
      .then((data) => {
        if (!cancelled) setLoaded({ key, data });
      })
      .catch((error) => {
        if (cancelled) return;

        // 認証切れ（BFF がトークン Cookie を破棄済み）の場合は、ログイン画面へ誘導する
        if (error instanceof ApiError && error.status === 401) {
          router.replace("/login");
          return;
        }

        setLoaded({ key, error: errorMessage(error) });
      });

    return () => {
      cancelled = true;
    };
  }, [key, from, to, q, accountKey, tagId, kind, page, router]);

  // 検索の条件を URL に書き戻す（M36）。再読み込み・修正の画面から戻ったときに同じ条件で開くため。
  // Next.js のナビゲーションにすると画面を読み直すので、履歴を差し替えるだけにする。最後の URL はタブごとに覚えておく
  useEffect(() => {
    const url = journalListUrl({
      from: range.from,
      to: range.to,
      all: allPeriods,
      q,
      account: accountKey,
      tag: tagId,
      kind,
      page
    });
    window.history.replaceState(null, "", url);
    rememberJournalListUrl(url);
  }, [range.from, range.to, allPeriods, q, accountKey, tagId, kind, page]);

  const data = loaded?.key === key ? loaded.data : undefined;
  const totalPages = data ? Math.max(1, Math.ceil(data.total_count / data.per_page)) : 1;

  const handleDelete = async (journal: Journal) => {
    if (!window.confirm(deleteConfirmMessage(journal))) return;

    setDeletingId(journal.id);
    setDeleteError(null);

    try {
      await deleteJournal(journal.id);
      setReloadCount((n) => n + 1);
    } catch (error) {
      if (error instanceof ApiError && error.status === 401) {
        router.replace("/login");
        return;
      }

      setDeleteError(deleteErrorMessage(error));
      // すでに削除されていた場合に備えて、一覧を最新にする
      setReloadCount((n) => n + 1);
    } finally {
      setDeletingId(null);
    }
  };

  const rowProps = (journal: Journal): JournalRowProps => ({
    journal,
    deleting: deletingId === journal.id,
    onDelete: handleDelete,
    onChanged: () => setReloadCount((n) => n + 1)
  });

  const changeRange = (patch: Partial<typeof range>) => {
    setRange((current) => ({ ...current, ...patch }));
    setPage(1);
    setDeleteError(null);
  };

  // 期間のボタン。null は「すべて」（期間の値は残しておく）
  const selectPeriod = (period: Period | null) => {
    if (period) setRange(period);
    setAllPeriods(period === null);
    setPage(1);
    setDeleteError(null);
  };

  const changeConditions = (next: JournalSearchConditions) => {
    setConditions(next);
    setPage(1);
    setDeleteError(null);
  };

  const periodButtons = [
    ...periodPresets().map(({ label, period }) => ({
      label,
      period,
      selected: !allPeriods && period.from === range.from && period.to === range.to
    })),
    { label: "すべて", period: null, selected: allPeriods }
  ];

  const pagerClass =
    "rounded-md border border-black/15 px-3 py-1.5 text-sm disabled:cursor-not-allowed disabled:opacity-40 dark:border-white/15";

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap gap-2" role="group" aria-label="期間">
        {periodButtons.map(({ label, period, selected }) => (
          <button
            key={label}
            type="button"
            aria-pressed={selected}
            onClick={() => selectPeriod(period)}
            className={`rounded-full border px-3 py-1.5 text-sm ${
              selected
                ? "border-blue-600 bg-blue-600 text-white"
                : "border-black/15 text-foreground hover:bg-black/5 dark:border-white/15 dark:hover:bg-white/10"
            }`}
          >
            {label}
          </button>
        ))}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <DateInput
          label="開始日"
          value={range.from}
          disabled={allPeriods}
          onChange={(value) => changeRange({ from: value })}
        />
        <span className="text-sm text-black/50 dark:text-white/50">〜</span>
        <DateInput
          label="終了日"
          value={range.to}
          disabled={allPeriods}
          onChange={(value) => changeRange({ to: value })}
        />
      </div>

      <div className="lg:max-w-2xl">
        <JournalSearch conditions={conditions} onChange={changeConditions} />
      </div>

      {loaded?.key === key && loaded.error && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          {loaded.error}
        </p>
      )}

      {deleteError && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          {deleteError}
        </p>
      )}

      {loading && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>}

      {data && (
        <>
          <p className="text-sm text-black/60 dark:text-white/60">{data.total_count} 件</p>

          {/* 科目で絞り込んだときは、条件に合う仕訳全体での、その科目の合計を出す（立替金を精算書と突き合わせるなど） */}
          {data.account_totals && (
            <div className="grid grid-cols-2 gap-3 lg:max-w-md rounded-xl border border-black/10 bg-white px-4 py-3 text-sm shadow-sm dark:border-white/10 dark:bg-black/20">
              <div className="flex flex-col">
                <span className="text-xs text-black/50 dark:text-white/50">借方合計</span>
                <span className="tabular-nums font-medium">{formatYen(data.account_totals.debit_total)}</span>
              </div>
              <div className="flex flex-col">
                <span className="text-xs text-black/50 dark:text-white/50">貸方合計</span>
                <span className="tabular-nums font-medium">{formatYen(data.account_totals.credit_total)}</span>
              </div>
              <span className="col-span-2 text-xs text-black/50 dark:text-white/50">
                選んだ科目の、条件に合う仕訳すべて（全ページ）の合計です。立替金なら、借方が立て替えた額、貸方が精算した額です。
              </span>
            </div>
          )}

          {data.journals.length === 0 ? (
            <p className="rounded-xl border border-dashed border-black/15 px-4 py-8 text-center text-sm text-black/50 dark:border-white/15 dark:text-white/50">
              {hasConditions(conditions) ? "条件に合う仕訳はありません。" : "この期間の仕訳はありません。"}
            </p>
          ) : (
            <>
              <ul className="flex flex-col gap-3 lg:hidden">
                {data.journals.map((journal) => (
                  <JournalCard key={journal.id} {...rowProps(journal)} />
                ))}
              </ul>
              <div className="hidden overflow-x-auto rounded-xl border border-black/10 bg-white shadow-sm lg:block dark:border-white/10 dark:bg-black/20">
                <table className="w-full text-sm">
                  <thead className="border-b border-black/10 text-left text-xs text-black/50 dark:border-white/10 dark:text-white/50">
                    <tr>
                      <th className="w-28 px-3 py-2 font-normal">日付</th>
                      <th className="px-3 py-2 font-normal">店・摘要</th>
                      <th className="w-1/4 px-3 py-2 font-normal">借方</th>
                      <th className="w-1/5 px-3 py-2 font-normal">貸方</th>
                      <th className="w-64 px-3 py-2 font-normal" aria-label="操作" />
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-black/10 dark:divide-white/10">
                    {data.journals.map((journal) => (
                      <JournalTableRow key={journal.id} {...rowProps(journal)} />
                    ))}
                  </tbody>
                </table>
              </div>
            </>
          )}

          <div className="flex items-center justify-between">
            <button
              type="button"
              className={pagerClass}
              disabled={page <= 1}
              onClick={() => setPage((p) => p - 1)}
            >
              前へ
            </button>
            <span className="text-sm text-black/60 dark:text-white/60">
              {data.page} / {totalPages}
            </span>
            <button
              type="button"
              className={pagerClass}
              disabled={page >= totalPages}
              onClick={() => setPage((p) => p + 1)}
            >
              次へ
            </button>
          </div>
        </>
      )}
    </div>
  );
}
