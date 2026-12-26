"use client";

import { useEffect, useRef, useState } from "react";
import { flushSync } from "react-dom";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { journalListUrlOfDay, lastJournalListUrl } from "@/lib/journals/journalListUrl";
import { createJournalEntry } from "../actions/createJournalEntry";
import { updateJournalEntry } from "../actions/updateJournalEntry";
import { ExpenseAccount, getExpenseAccounts } from "@/lib/masters/expenseAccounts";
import {
  POINT_ASSET_TYPE,
  RECEIVABLE_ASSET_TYPE,
  getAssetAccounts,
  type AssetAccount
} from "@/lib/masters/assetAccounts";
import { getRevenueAccounts, type RevenueAccount } from "@/lib/masters/revenueAccounts";
import {
  getLiabilityAccounts,
  isPayableLiability,
  PAYMENT_METHOD_PAY_LATER,
  type LiabilityAccount
} from "@/lib/masters/liabilityAccounts";
import { ApiError, type ApiErrorBody } from "@/lib/api/apiFetch";
import type { Journal } from "@/lib/journals/journals";
import { createTag, getTags, type Tag } from "@/lib/masters/tags";
import { getUncategorizedExpenses } from "@/lib/reports/uncategorizedExpenses";
import { defaultTax } from "@/lib/journals/consumptionTax";
import { computeReceipt, type DiscountUnit } from "@/lib/journals/receiptDiscounts";
import { localToday } from "@/lib/dates/localToday";
import { addDays } from "@/lib/dates/addDays";
import { journalSubmitButton } from "@/app/components/JournalFormMode";
import ClearTextButton from "@/app/components/ClearTextButton";
import DateInput from "@/app/components/DateInput";

type Status = "idle" | "submitting" | "success" | "error";

const EXPENSE_ELEMENT_TYPE = 5;
const MAX_TAG_NAME_LENGTH = 30;
const MAX_TAX_RATE = 100;
// 外税のときに選べる税率。一時的な税率などは「その他」で数値を入れる
const TAX_RATE_CHOICES = ["10", "8"];

// 税込: 明細の金額は税込（今まで通り）。税抜: 外税のレシートで、明細の金額は税抜
type TaxMode = "included" | "excluded";

type DebitLine = {
  key: string;
  itemName: string;
  // タグの名前（任意）。当面は明細ごとに 1 つ。無い名前は、登録の前にその場で作る
  tagName: string;
  // 選んだ親の科目。空なら、選んだ科目（expenseAccountId）からたどる（修正で開いたとき）
  parentId: string;
  // 登録する科目。子科目か、親の科目そのもの（「〇〇のまま」）
  expenseAccountId: string;
  // 税込のときは税込の金額、税抜（外税）のときは税抜の金額
  amount: string;
  // 税抜（外税）のときの税率。「10」「8」か「other」（customRate に数値を入れる）
  rateChoice: string;
  customRate: string;
  // 明細ごとの値引き（M35。割引 20% など）。金額（円）か %。外税のときは税抜の金額から引く。
  // 入れた値と値引きの前の金額（amount）を保存し、修正・コピーで元の通りに開く（M37）
  discount: string;
  discountUnit: DiscountUnit;
  // 値引きの欄を開いたか（値引きの無い明細では、欄を閉じておく）
  discountOpen: boolean;
};

// 立て替えた分（ほかの人・会社の分）。立替金の口座の明細になり、支出には入らない
type AdvanceLine = {
  key: string;
  receivableId: string;
  amount: string;
};

// もらったポイント（M33）。ポイントの口座の明細（借方の資産）になり、同じ額を収益科目（ふつうは「ポイント」）に入れる。
// 支払いの合計（借方合計）には入らない
type EarnedPointLine = {
  key: string;
  pointId: string;
  amount: string;
};

type CreditLine = {
  key: string;
  // 資産と負債は別テーブルで ID が重なるため、「種別-ID」で区別する（paymentKey 参照）
  paymentKey: string;
  amount: string;
  // カードの分割払い（M49）。回数（"1" は 1 回払い）と手数料の合計（カード会社のアプリ・明細に出る額）
  installmentCount: string;
  installmentFee: string;
  // リボ払い（M50）にしたカード払い。修正で作り直すときに受け渡す（カードを変えたら外す。リボにするのは仕訳の一覧から）
  revolving: boolean;
  // 請求書の後払い（M52）の、買うごとに請求するサービスの期日。"" は買った日 + 目安の日数
  dueDate: string;
};

type PaymentAccount = {
  id: number;
  name: string;
  element_type: number;
  payment_method_type: number;
  category: "asset" | "liability";
  // 請求書の後払い（M52）の請求の仕方。後払い以外は null か無し
  pay_later?: LiabilityAccount["pay_later"];
  // 引き落とし先がカードのカード（M53）。分割にできない
  paid_by_card?: boolean;
};

const CASH_PAYMENT_METHOD_TYPE = 1;
const E_MONEY_PAYMENT_METHOD_TYPE = 3;
// 負債の支払い方法のうち、クレジットカード払い（分割払いにできる）
const CREDIT_CARD_PAYMENT_METHOD_TYPE = 3;
// 分割払いの回数の選択肢（M49）。カード会社でよく選べる回数
const INSTALLMENT_COUNTS = [1, 2, 3, 5, 6, 10, 12, 15, 18, 20, 24, 30, 36];
const ASSET_ELEMENT_TYPE = 1;
const REVENUE_ELEMENT_TYPE = 4;
// もらったポイントの収益科目の初期値（共通の科目の名前）
const DEFAULT_POINT_REVENUE_NAME = "ポイント";

// PC の幅で、明細を 1 行に並べる列（品目名・勘定科目・子科目・金額・タグ・削除）
const LINE_GRID =
  "lg:grid-cols-[minmax(0,2fr)_minmax(0,1.3fr)_minmax(0,1.3fr)_7.5rem_minmax(0,1.2fr)_1.75rem]";

function paymentKey(account: Pick<PaymentAccount, "category" | "id">) {
  return `${account.category}-${account.id}`;
}

let lineKeySeq = 0;
function nextKey() {
  lineKeySeq += 1;
  return `line-${lineKeySeq}`;
}

function emptyDebitLine(): DebitLine {
  return {
    key: nextKey(),
    itemName: "",
    tagName: "",
    parentId: "",
    expenseAccountId: "",
    amount: "",
    rateChoice: TAX_RATE_CHOICES[0],
    customRate: "",
    discount: "",
    discountUnit: "yen",
    discountOpen: false
  };
}

function emptyAdvanceLine(): AdvanceLine {
  return { key: nextKey(), receivableId: "", amount: "" };
}

function emptyEarnedPointLine(): EarnedPointLine {
  return { key: nextKey(), pointId: "", amount: "" };
}

function emptyCreditLine(): CreditLine {
  return {
    key: nextKey(),
    paymentKey: "",
    amount: "",
    installmentCount: "1",
    installmentFee: "",
    revolving: false,
    dueDate: ""
  };
}

// 分割払いにできるカード。引き落とし先がカードのカード（M53。キャリア決済など）は分割にしない
function isCardAccount(account: PaymentAccount | undefined) {
  return (
    account?.category === "liability" &&
    account.payment_method_type === CREDIT_CARD_PAYMENT_METHOD_TYPE &&
    !account.paid_by_card
  );
}

function isPayLaterAccount(account: PaymentAccount | undefined) {
  return account?.category === "liability" && account.payment_method_type === PAYMENT_METHOD_PAY_LATER;
}

// 買うごとに請求する後払い（M52）。期日をお買い物ごとに入れる
function isPerPurchasePayLater(account: PaymentAccount | undefined) {
  return isPayLaterAccount(account) && account?.pay_later?.billing_type === "per_purchase";
}

// 手数料は空なら 0。0 以上の整数だけ
function installmentFeeValid(line: CreditLine) {
  return line.installmentFee.trim() === "" || /^\d+$/.test(line.installmentFee.trim());
}

// 修正のときは、元の仕訳の内容をフォームの初期値にする。外税で登録した明細は、税抜の金額と税率で開く
function debitLinesFrom(journal: Journal): DebitLine[] {
  return journal.debits.filter((debit) => debit.element_type === EXPENSE_ELEMENT_TYPE).map((debit) => {
    const rate = debit.tax_rate === null ? null : String(debit.tax_rate);
    const isChoice = rate !== null && TAX_RATE_CHOICES.includes(rate);

    return {
      key: nextKey(),
      itemName: debit.item_name ?? "",
      tagName: debit.tags[0]?.name ?? "",
      parentId: "",
      expenseAccountId: String(debit.account_id),
      amount: String(debit.tax_excluded_amount ?? debit.amount),
      rateChoice: rate === null ? TAX_RATE_CHOICES[0] : isChoice ? rate : "other",
      customRate: rate !== null && !isChoice ? rate : "",
      // 値引きを保存していない仕訳（M37 より前・値引きの無い仕訳）は、値引きのあとの金額で開く
      discount: "",
      discountUnit: "yen" as const,
      discountOpen: false
    };
  });
}

// 立替金の明細（借方の資産）。立て替えた分の金額は、いつも税込
function advanceLinesFrom(journal: Journal): AdvanceLine[] {
  return journal.debits
    .filter((debit) => debit.element_type === ASSET_ELEMENT_TYPE && debit.asset_type === RECEIVABLE_ASSET_TYPE)
    .map((debit) => ({ key: nextKey(), receivableId: String(debit.account_id), amount: String(debit.amount) }));
}

// もらったポイントの明細（借方のポイントの口座）
function earnedPointLinesFrom(journal: Journal): EarnedPointLine[] {
  return journal.debits
    .filter((debit) => debit.element_type === ASSET_ELEMENT_TYPE && debit.asset_type === POINT_ASSET_TYPE)
    .map((debit) => ({ key: nextKey(), pointId: String(debit.account_id), amount: String(debit.amount) }));
}

// もらったポイントの収益科目（貸方の収益）。複数あっても、最初の科目にまとめる
function pointRevenueIdFrom(journal?: Journal): string {
  const revenue = journal?.credits.find((credit) => credit.element_type === REVENUE_ELEMENT_TYPE);
  return revenue ? String(revenue.account_id) : "";
}

function isExcludedJournal(journal?: Journal) {
  return journal?.debits.some((debit) => debit.tax_rate !== null) ?? false;
}

// 修正のときに、登録したときの税率ごとの消費税を再現する（自動の計算と違えば、手で直した値として開く）
function taxOverridesFrom(journal?: Journal): Record<string, string> {
  if (!isExcludedJournal(journal)) return {};

  const groups = new Map<number, { subtotal: number; tax: number }>();
  for (const debit of journal?.debits ?? []) {
    if (debit.tax_rate === null || debit.tax_excluded_amount === null) continue;

    const group = groups.get(debit.tax_rate) ?? { subtotal: 0, tax: 0 };
    group.subtotal += debit.tax_excluded_amount;
    group.tax += debit.amount - debit.tax_excluded_amount;
    groups.set(debit.tax_rate, group);
  }

  return Object.fromEntries(
    [...groups].flatMap(([rate, group]) =>
      group.tax === defaultTax(group.subtotal, rate) ? [] : [[String(rate), String(group.tax)]]
    )
  );
}

// 明細の税率。数値になっていなければ null
function lineTaxRate(line: DebitLine): number | null {
  const raw = line.rateChoice === "other" ? line.customRate.trim() : line.rateChoice;
  if (!/^\d+$/.test(raw)) return null;

  const rate = Number(raw);
  return rate <= MAX_TAX_RATE ? rate : null;
}

// 手で直した消費税（キーは税率）のうち、数値になっているもの
function taxOverrideMap(overrides: Record<string, string>): Map<number, number> {
  return new Map(
    Object.entries(overrides).flatMap(([rate, value]) =>
      /^\d+$/.test(value.trim()) ? [[Number(rate), Number(value)] as [number, number]] : []
    )
  );
}

// 明細の金額を、値引き・消費税を入れて計算する
function receiptOf(
  lines: DebitLine[],
  excluded: boolean,
  receipt: { subtotalDiscount: string; subtotalDiscountUnit: DiscountUnit; totalDiscount: string },
  overrides: Record<string, string>
) {
  return computeReceipt({
    lines: lines.map((line) => ({
      key: line.key,
      price: Number(line.amount) || 0,
      discount: line.discount,
      discountUnit: line.discountUnit,
      taxRate: lineTaxRate(line)
    })),
    excluded,
    subtotalDiscount: receipt.subtotalDiscount,
    subtotalDiscountUnit: receipt.subtotalDiscountUnit,
    totalDiscount: receipt.totalDiscount,
    taxOverrides: taxOverrideMap(overrides)
  });
}

function discountUnitOf(unit: string | null, fallback: DiscountUnit): DiscountUnit {
  return unit === "yen" || unit === "percent" ? unit : fallback;
}

type DiscountedForm = {
  debitLines: DebitLine[];
  subtotalDiscount: string;
  subtotalDiscountUnit: DiscountUnit;
  totalDiscount: string;
  taxOverrides: Record<string, string>;
};

// 値引きを保存した仕訳（M37）を、入れたときの金額・値引きで開く。保存した値から計算し直して、
// 登録した金額（と外税の税抜の金額）と同じにならなければ null（今までどおり値引きのあとの金額で開く）
function discountedFormFrom(journal: Journal): DiscountedForm | null {
  const expenses = journal.debits.filter((debit) => debit.element_type === EXPENSE_ELEMENT_TYPE);
  const hasDiscount =
    journal.subtotal_discount_value !== null ||
    journal.total_discount !== null ||
    expenses.some((debit) => debit.discount_value !== null);
  if (!hasDiscount || expenses.some((debit) => debit.entered_amount === null)) return null;

  const excluded = isExcludedJournal(journal);
  const debitLines = debitLinesFrom(journal).map((line, index) => {
    const debit = expenses[index];
    return {
      ...line,
      amount: String(debit.entered_amount),
      discount: debit.discount_value === null ? "" : String(debit.discount_value),
      discountUnit: discountUnitOf(debit.discount_unit, "yen"),
      discountOpen: debit.discount_value !== null
    };
  });
  const receipt = {
    subtotalDiscount: journal.subtotal_discount_value === null ? "" : String(journal.subtotal_discount_value),
    subtotalDiscountUnit: discountUnitOf(journal.subtotal_discount_unit, "percent"),
    totalDiscount: journal.total_discount === null ? "" : String(journal.total_discount)
  };

  // 手で直した消費税。合計からの値引きが無ければ、明細の税込と税抜の差から分かる。
  // 合計からの値引きがあるときは、自動の計算か、税率が 1 つなら値引きを戻した差を試す
  const candidates: Record<string, string>[] = [];
  if (journal.total_discount === null) {
    candidates.push(taxOverridesFrom(journal));
  } else {
    candidates.push({});
    const rates = [...new Set(expenses.map((debit) => debit.tax_rate))];
    if (excluded && rates.length === 1 && rates[0] !== null) {
      const sum = (pick: (debit: (typeof expenses)[number]) => number) =>
        expenses.reduce((total, debit) => total + pick(debit), 0);
      const tax = sum((debit) => debit.amount) + journal.total_discount - sum((debit) => debit.tax_excluded_amount ?? 0);
      candidates.push({ [String(rates[0])]: String(tax) });
    }
  }

  const taxOverrides = candidates.find((overrides) => {
    const result = receiptOf(debitLines, excluded, receipt, overrides);
    return debitLines.every((line, index) => {
      const debit = expenses[index];
      return (
        result.finalAmounts.get(line.key) === debit.amount &&
        (!excluded || result.baseAmounts.get(line.key) === debit.tax_excluded_amount)
      );
    });
  });
  if (taxOverrides === undefined) return null;

  return { debitLines, ...receipt, taxOverrides };
}

// 支払い方法（もらったポイントの収益の貸方は除く）
// コピーは新しいお買い物なので、リボの印は受け継がない（1 回払いで登録する）
function creditLinesFrom(journal: Journal, copy: boolean): CreditLine[] {
  return journal.credits.filter((credit) => credit.element_type !== REVENUE_ELEMENT_TYPE).map((credit) => ({
    key: nextKey(),
    paymentKey: paymentKey({
      category: credit.element_type === ASSET_ELEMENT_TYPE ? "asset" : "liability",
      id: credit.account_id
    }),
    amount: String(credit.amount),
    installmentCount: String(credit.installment_count ?? 1),
    installmentFee: (credit.installment_count ?? 1) > 1 ? String(credit.installment_fee ?? 0) : "",
    revolving: !copy && credit.revolving,
    // 写して登録するときは、期日を目安に戻す
    dueDate: copy ? "" : (credit.due_date ?? "")
  }));
}

type PayLaterDueDateProps = {
  account: PaymentAccount | undefined;
  journalDate: string;
  dueDate: string;
  onChange: (dueDate: string) => void;
};

// 請求書の後払い（M52）の期日。買うごとに請求するサービスは請求書の期日を入れる（空なら買った日 + 目安の日数）。
// 月ごとにまとめて請求するサービスは、締め日・期日から決まる
function PayLaterDueDate({ account, journalDate, dueDate, onChange }: PayLaterDueDateProps) {
  if (!isPayLaterAccount(account)) return null;

  if (!isPerPurchasePayLater(account)) {
    return (
      <p className="text-xs text-black/55 dark:text-white/55">
        後払い（払う期日は、サービスの締め日・期日から決まります。「後払いの請求」で確かめられます）
      </p>
    );
  }

  const defaultDueDate = addDays(journalDate, account?.pay_later?.due_days ?? 0);

  return (
    <div className="flex flex-wrap items-center gap-2 text-xs text-black/65 dark:text-white/65">
      <span className="shrink-0">払う期日</span>
      <DateInput
        label="後払いの払う期日"
        value={dueDate}
        min={journalDate || undefined}
        onChange={onChange}
        clearable
      />
      <span className="min-w-0">{dueDate ? "" : defaultDueDate ? `空なら ${defaultDueDate}（目安）` : "空なら目安の日数"}</span>
    </div>
  );
}

// 認証切れ（BFF がトークン Cookie を破棄済み）の場合は、ログイン画面へ誘導する。
function isUnauthorized(error: unknown): boolean {
  return error instanceof ApiError && error.status === 401;
}

function sumAmounts(amounts: string[]) {
  return amounts.reduce((total, a) => total + (Number(a) || 0), 0);
}

function extractErrorMessage(error: unknown, isEdit: boolean): string {
  if (error instanceof ApiError) {
    const data: ApiErrorBody = error.data ?? {};

    if (Array.isArray(data?.errors) && data.errors.length > 0) {
      return data.errors.join(" / ");
    }

    if (data?.error === "unbalanced_journal") {
      return "貸方と借方の合計金額が一致していません。";
    }

    if (typeof data?.message === "string") {
      return data.message;
    }

    if (data?.error === "account_not_found") {
      return "選択した勘定科目が見つかりません。画面を再読み込みしてください。";
    }

    if (data?.error === "tag_not_found") {
      return "タグが見つかりません。画面を再読み込みしてください。";
    }

    if (data?.error === "earned_points_mismatch") {
      return "もらったポイントの合計と、収益科目に入れる額が合っていません。画面を再読み込みしてください。";
    }

    if (data?.error === "tax_only_for_expense_debits") {
      return "税率は費用の明細にだけ付けられます。";
    }

    if (data?.error === "discounts_only_for_expense_debits") {
      return "値引きは費用の明細にだけ付けられます。";
    }

    if (data?.error === "invalid_installment") {
      return "分割払いはクレジットカードの支払いだけにできます。回数と手数料を確かめてください。";
    }

    if (data?.error === "installment_fee_account_not_found") {
      return "分割払いの手数料を入れる費用科目「手数料」が見つかりません。「設定」の「科目」で、名前が「手数料」の費用科目を作ってください。";
    }

    if (data?.error === "pay_later_already_paid") {
      return "払った登録のある後払いのお買い物は、直せません。先に「後払いの請求」で払った登録の仕訳を消してください。";
    }

    if (data?.error === "invalid_due_date") {
      return "後払いの期日は、買った日以降の日付にしてください。";
    }

    if (data?.error === "pay_later_setting_not_found") {
      return "後払いのサービスの請求の仕方が見つかりません。「設定」の「カード」で、後払いのサービスを確かめてください。";
    }

    if (data?.error === "revolving_not_set") {
      return "リボ払いの支払いは、リボ払いを設定したカードにしかできません。カードを戻すか、仕訳の一覧で 1 回払いに戻してください。";
    }

    if (data?.error === "credit_card_setting_not_found") {
      return "クレジットカードの引き落とし設定が見つかりません。";
    }

    if (data?.error === "journal_not_found") {
      return "修正する仕訳が見つかりません。すでに削除されている可能性があります。";
    }

    if (
      data?.error === "journal_not_editable" ||
      data?.error === "direct_debit_journal_not_editable" ||
      data?.error === "expense_debits_required"
    ) {
      return "この仕訳は修正できません。削除して登録し直してください。";
    }
  }

  return isEdit
    ? "修正に失敗しました。時間をおいて再度お試しください。"
    : "登録に失敗しました。時間をおいて再度お試しください。";
}

type JournalEntryFormProps = {
  // 渡されたときは修正。元の仕訳の内容で開き、送信すると作り直して仕訳一覧に戻る
  journal?: Journal;
  // true のときは、journal の内容をコピーした新しい登録（日付は今日。元の仕訳は変えない）
  copy?: boolean;
};

export default function JournalEntryForm({ journal, copy = false }: JournalEntryFormProps = {}) {
  const isEdit = journal !== undefined && !copy;
  const router = useRouter();
  const [date, setDate] = useState(() => (journal && !copy ? journal.journal_date : localToday()));
  const [storeName, setStoreName] = useState(journal?.store_name ?? "");
  const [taxMode, setTaxMode] = useState<TaxMode>(isExcludedJournal(journal) ? "excluded" : "included");
  // 値引きを保存した仕訳（M37）は、入れたときの金額・値引きで開く。そうでなければ null
  const [discounted] = useState(() => (journal ? discountedFormFrom(journal) : null));
  // 税率ごとに手で直した消費税（キーは税率）。空の税率は自動の計算を使う
  // コピーのときは、手で直した消費税は引き継がない（今の金額で計算し直す）
  const [taxOverrides, setTaxOverrides] = useState<Record<string, string>>(() =>
    copy ? {} : (discounted?.taxOverrides ?? taxOverridesFrom(journal))
  );
  const [debitLines, setDebitLines] = useState<DebitLine[]>(() =>
    discounted ? discounted.debitLines : journal ? debitLinesFrom(journal) : [emptyDebitLine()]
  );
  const [creditLines, setCreditLines] = useState<CreditLine[]>(() =>
    journal ? creditLinesFrom(journal, copy) : [emptyCreditLine()]
  );
  const [advanceLines, setAdvanceLines] = useState<AdvanceLine[]>(() => (journal ? advanceLinesFrom(journal) : []));
  // レシート全体の値引き（M35）。小計からの値引きは税の前（外税）、合計からの値引きは税の後（外税のときだけ）
  const [subtotalDiscount, setSubtotalDiscount] = useState(discounted?.subtotalDiscount ?? "");
  const [subtotalDiscountUnit, setSubtotalDiscountUnit] = useState<DiscountUnit>(
    discounted?.subtotalDiscountUnit ?? "percent"
  );
  const [totalDiscount, setTotalDiscount] = useState(discounted?.totalDiscount ?? "");
  const [receiptDiscountOpen, setReceiptDiscountOpen] = useState(false);
  const [receivableAccounts, setReceivableAccounts] = useState<AssetAccount[]>([]);
  const [earnedPointLines, setEarnedPointLines] = useState<EarnedPointLine[]>(() =>
    journal ? earnedPointLinesFrom(journal) : []
  );
  const [pointRevenueId, setPointRevenueId] = useState(() => pointRevenueIdFrom(journal));
  const [pointAccounts, setPointAccounts] = useState<AssetAccount[]>([]);
  const [revenueAccounts, setRevenueAccounts] = useState<RevenueAccount[]>([]);

  const [expenseAccounts, setExpenseAccounts] = useState<ExpenseAccount[]>([]);
  // 「未分類」の科目。まだ取れていないか、見つからなければ null（科目を選んでもらう）
  const [uncategorizedId, setUncategorizedId] = useState<number | null>(null);
  const [tags, setTags] = useState<Tag[]>([]);
  const [paymentAccounts, setPaymentAccounts] = useState<PaymentAccount[]>([]);

  const [status, setStatus] = useState<Status>("idle");
  // 登録したばかりの仕訳（登録のあとの知らせから、その仕訳へ移れるように）
  const [saved, setSaved] = useState<{ journalId: number; date: string; amount: number } | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  // 明細ごとの品目名の欄（明細を足したときに、その欄へ移るため）
  const itemNameInputs = useRef(new Map<string, HTMLInputElement>());
  const storeNameInput = useRef<HTMLInputElement>(null);
  // 登録の結果（成功・エラー）はフォームの上に出るので、明細が多いときは上まで戻して見せる
  const formRef = useRef<HTMLFormElement>(null);
  const showResult = () => formRef.current?.scrollIntoView({ block: "start", behavior: "smooth" });

  useEffect(() => {
    const handleMasterError = (message: string) => (error: unknown) => {
      if (isUnauthorized(error)) {
        router.replace("/login");
        return;
      }

      setErrorMessage(message);
    };

    getTags()
      .then(setTags)
      .catch(handleMasterError("タグの取得に失敗しました。時間をおいて再度お試しください。"));

    getExpenseAccounts()
      .then(setExpenseAccounts)
      .catch(handleMasterError("勘定科目の取得に失敗しました。時間をおいて再度お試しください。"));

    getUncategorizedExpenses()
      .then((result) => setUncategorizedId(result.account_id))
      .catch((error) => {
        // 取れなくても、科目を選べば登録できるので、認証切れのほかは画面に出さない
        if (isUnauthorized(error)) router.replace("/login");
      });

    getRevenueAccounts()
      .then((accounts) => {
        setRevenueAccounts(accounts);
        // 収益科目の初期値は「ポイント」（共通の科目を先に探す）。修正・コピーで開いたときは元の科目のまま
        const preferred =
          accounts.find((a) => a.common && a.name === DEFAULT_POINT_REVENUE_NAME) ??
          accounts.find((a) => a.name === DEFAULT_POINT_REVENUE_NAME);
        setPointRevenueId((current) => current || (preferred ? String(preferred.id) : ""));
      })
      .catch(handleMasterError("収益科目の取得に失敗しました。時間をおいて再度お試しください。"));

    Promise.all([getAssetAccounts(), getLiabilityAccounts()])
      .then(([assetAccounts, liabilityAccounts]) => {
        setReceivableAccounts(assetAccounts.filter((a) => a.payment_method_type === RECEIVABLE_ASSET_TYPE));
        setPointAccounts(assetAccounts.filter((a) => a.payment_method_type === POINT_ASSET_TYPE));
        setPaymentAccounts([
          // 支払い方法は現金・電子マネー・ポイントだけ。預貯金（銀行口座）は選ばせない（カード払いの引き落としは自動仕訳で作る）。
          // 証券口座・投資の口座も、お買い物には使わない
          ...assetAccounts
            .filter(
              (a) =>
                a.payment_method_type === CASH_PAYMENT_METHOD_TYPE ||
                a.payment_method_type === E_MONEY_PAYMENT_METHOD_TYPE ||
                a.payment_method_type === POINT_ASSET_TYPE
            )
            .map((a) => ({ ...a, category: "asset" as const })),
          ...liabilityAccounts.filter(isPayableLiability).map((a) => ({ ...a, category: "liability" as const }))
        ]);
      })
      .catch(handleMasterError("支払い方法の取得に失敗しました。時間をおいて再度お試しください。"));
  }, [router]);

  const isExcluded = taxMode === "excluded";

  // 明細の金額は、値引き・消費税を入れて計算する（順番は computeReceipt）
  const {
    lineDiscounts,
    netTotal,
    subtotalDiscountValue,
    baseAmounts,
    taxResult,
    taxedTotal,
    totalDiscountValue,
    finalAmounts
  } = receiptOf(debitLines, isExcluded, { subtotalDiscount, subtotalDiscountUnit, totalDiscount }, taxOverrides);
  const lineDiscountOf = (line: DebitLine) => lineDiscounts.get(line.key) ?? null;
  // 税率がすべて数値で、手で直した消費税も数値になっていること（空のままでは登録しない）
  const ratesValid =
    !isExcluded ||
    (debitLines.every((line) => lineTaxRate(line) !== null) &&
      taxResult.groups.every((group) => {
        const value = taxOverrides[String(group.rate)];
        return value === undefined || /^\d+$/.test(value.trim());
      }));

  const expenseTotal = [...finalAmounts.values()].reduce((sum, amount) => sum + amount, 0);

  // レシート全体の値引きは、全部の明細に割り振る
  const hasReceiptDiscount = subtotalDiscount.trim() !== "" || (isExcluded && totalDiscount.trim() !== "");
  const hasDiscount = debitLines.some((line) => line.discount.trim() !== "") || hasReceiptDiscount;
  // 明細の右下の「値引き後」は、値引きが掛かる明細だけに出す（ほかの明細の値引きは関係ない）
  const isLineDiscounted = (line: DebitLine) => line.discount.trim() !== "" || hasReceiptDiscount;
  // 値引きが数値で、金額を超えず、値引きのあとも明細が 1 円以上残ること
  const discountsValid =
    !hasDiscount ||
    (debitLines.every((line) => {
      const discount = lineDiscountOf(line);
      return discount !== null && discount <= (Number(line.amount) || 0);
    }) &&
      subtotalDiscountValue !== null &&
      subtotalDiscountValue <= netTotal &&
      totalDiscountValue !== null &&
      totalDiscountValue <= taxedTotal &&
      debitLines.every((line) => (finalAmounts.get(line.key) ?? 0) > 0));

  const advanceTotal = sumAmounts(advanceLines.map((l) => l.amount));
  // もらったポイントの合計。同じ額を収益科目に入れるので、支払いの合計とは別に数える
  const earnedPointTotal = sumAmounts(earnedPointLines.map((l) => l.amount));
  // 自分の分（費用）と立て替えた分の合計。支払い方法の合計と一致させる
  const debitTotal = expenseTotal + advanceTotal;
  // 支払い方法が 1 つなら、その金額は合計で埋める（同じ金額を 2 回入れなくて済むように）
  const autoCreditAmount = creditLines.length === 1;
  const creditAmountOf = (line: CreditLine) => (autoCreditAmount ? debitTotal : Number(line.amount) || 0);
  const creditTotal = creditLines.reduce((total, line) => total + creditAmountOf(line), 0);
  // 分割払い（M49）の回数。カード以外を選んだときは 1 回払い
  const installmentCountOf = (line: CreditLine) =>
    isCardAccount(paymentAccounts.find((a) => paymentKey(a) === line.paymentKey)) ? Number(line.installmentCount) || 1 : 1;
  const installmentsValid = creditLines.every((line) => installmentCountOf(line) === 1 || installmentFeeValid(line));
  const isBalanced =
    debitTotal > 0 && debitTotal === creditTotal && ratesValid && discountsValid && installmentsValid;

  // 明細が 1 行だけなら、品目名と科目を省ける（M58）。科目を選ばなければ「未分類」に入る。
  // 明細を分けるときは、選び忘れに気づけるよう、どちらも必須にする
  const isSingleLine = debitLines.length === 1;
  const canOmitAccount = isSingleLine && uncategorizedId !== null;
  // 品目名が空の仕訳を開いたときは、明細が何行でも、空のまま直せるようにする
  const itemNameRequired = !isSingleLine && (!journal || journal.debits.every((debit) => debit.item_name));

  // 親の科目を選んでから、その子科目を選ぶ。親に子科目が無ければ、親の科目で登録する
  const hasAccount = (id: number | null) => id !== null && expenseAccounts.some((a) => a.id === id);
  const topLevelExpenseAccounts = expenseAccounts.filter((a) => !hasAccount(a.parent_id));
  const childrenOf = (parentId: string) => expenseAccounts.filter((a) => String(a.parent_id) === parentId);

  const parentIdOf = (line: DebitLine) => {
    if (line.parentId) return line.parentId;

    const account = expenseAccounts.find((a) => String(a.id) === line.expenseAccountId);
    if (!account) return "";

    return String(hasAccount(account.parent_id) ? account.parent_id : account.id);
  };

  const selectParent = (key: string, parentId: string) => {
    // 子科目があっても、まずは「〇〇のまま」にする。細かく分けたいときだけ、子科目を選んでもらう
    updateDebitLine(key, { parentId, expenseAccountId: parentId });
  };

  // 税率ごとの消費税を手で直す。自動の計算と同じ値なら、自動の計算に戻す
  const setTaxOverride = (rate: number, value: string, calculated: number) => {
    setTaxOverrides((current) => {
      const next = { ...current };
      if (value === String(calculated)) {
        delete next[String(rate)];
      } else {
        next[String(rate)] = value;
      }
      return next;
    });
  };

  const changeTaxMode = (mode: TaxMode) => {
    setTaxMode(mode);
    setTaxOverrides({});
  };

  const updateDebitLine = (key: string, patch: Partial<DebitLine>) => {
    setDebitLines((lines) => lines.map((l) => (l.key === key ? { ...l, ...patch } : l)));
  };

  const removeDiscounts = (lines: DebitLine[], receipt: Parameters<typeof receiptOf>[2]) => {
    setDebitLines(lines);
    setSubtotalDiscount(receipt.subtotalDiscount);
    setTotalDiscount(receipt.totalDiscount);
  };

  const removeLineDiscount = (key: string) =>
    removeDiscounts(
      debitLines.map((l) => (l.key === key ? { ...l, discount: "", discountOpen: false } : l)),
      { subtotalDiscount, subtotalDiscountUnit, totalDiscount }
    );

  const removeReceiptDiscount = () => {
    removeDiscounts(debitLines, { subtotalDiscount: "", subtotalDiscountUnit, totalDiscount: "" });
    setReceiptDiscountOpen(false);
  };

  // 明細を足したら、その品目名の欄に移って画面に見えるようにする（明細の多いレシートで、毎回スクロールしなくて済む）。
  // スマホでキーボードを出すには、押した操作の中で focus する必要があるので、flushSync で先に描画する
  const addDebitLine = () => {
    const line = emptyDebitLine();
    flushSync(() => setDebitLines((lines) => [...lines, line]));
    const input = itemNameInputs.current.get(line.key);
    input?.focus({ preventScroll: true });
    input?.scrollIntoView({ block: "center", behavior: "smooth" });
  };

  // 明細の欄で Enter を押したら、次の明細の品目名へ移る。最後の明細なら、明細を足す（品目名が空なら何もしない）。
  // 日本語の変換を確定する Enter では動かさない。Enter で登録してしまわないよう、フォームの送信も止める
  const moveToNextLine = (line: DebitLine) => (e: React.KeyboardEvent<HTMLInputElement>) => {
    if (e.key !== "Enter" || e.nativeEvent.isComposing || e.keyCode === 229) return;

    e.preventDefault();
    const index = debitLines.findIndex((l) => l.key === line.key);
    const next = debitLines[index + 1];

    if (next) {
      itemNameInputs.current.get(next.key)?.focus();
    } else if (line.itemName.trim()) {
      addDebitLine();
    }
  };

  const updateCreditLine = (key: string, patch: Partial<CreditLine>) => {
    setCreditLines((lines) => lines.map((l) => (l.key === key ? { ...l, ...patch } : l)));
  };

  // 支払い方法を足す。1 つ目の金額は、自動で入っていた合計から始める（分けた分だけ直してもらう）
  const addCreditLine = () => {
    setCreditLines((lines) => [
      ...(autoCreditAmount ? lines.map((l) => ({ ...l, amount: debitTotal > 0 ? String(debitTotal) : "" })) : lines),
      emptyCreditLine()
    ]);
  };

  // 立て替えがあれば、自分の分の明細を 0 件にできる（全額を立て替えたとき）
  const removeDebitLine = (key: string) => {
    setDebitLines((lines) => (lines.length > 1 || advanceLines.length > 0 ? lines.filter((l) => l.key !== key) : lines));
  };

  const updateAdvanceLine = (key: string, patch: Partial<AdvanceLine>) => {
    setAdvanceLines((lines) => lines.map((l) => (l.key === key ? { ...l, ...patch } : l)));
  };

  // 立て替えを全部消して、自分の分の明細も無いときは、空の明細を 1 つ出す
  const removeAdvanceLine = (key: string) => {
    const rest = advanceLines.filter((l) => l.key !== key);
    setAdvanceLines(rest);
    if (rest.length === 0 && debitLines.length === 0) setDebitLines([emptyDebitLine()]);
  };

  const updateEarnedPointLine = (key: string, patch: Partial<EarnedPointLine>) => {
    setEarnedPointLines((lines) => lines.map((l) => (l.key === key ? { ...l, ...patch } : l)));
  };

  const removeEarnedPointLine = (key: string) => {
    setEarnedPointLines((lines) => lines.filter((l) => l.key !== key));
  };

  const removeCreditLine = (key: string) => {
    setCreditLines((lines) => (lines.length > 1 ? lines.filter((l) => l.key !== key) : lines));
  };

  // タグの名前を ID にする。無い名前は、お買い物を登録する前にその場で作る
  const resolveTagIds = async () => {
    const ids = new Map(tags.map((tag) => [tag.name, tag.id]));
    const names = new Set(debitLines.map((line) => line.tagName.trim()).filter((name) => name !== ""));

    for (const name of names) {
      if (ids.has(name)) continue;

      try {
        const created = await createTag(name);
        ids.set(name, created.id);
        setTags((current) => [...current, { id: created.id, name: created.name, usage_count: 0 }]);
      } catch (error) {
        // 別の画面で同じ名前のタグが作られていたら、それを使う
        if (!(error instanceof ApiError && error.data?.error === "duplicate_tag_name")) throw error;

        const latest = await getTags();
        setTags(latest);
        const existing = latest.find((tag) => tag.name === name);
        if (!existing) throw error;
        ids.set(name, existing.id);
      }
    }

    return ids;
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setStatus("submitting");
    setErrorMessage(null);

    try {
      const tagIds = await resolveTagIds();
      // 外税の税率・税抜の金額は、修正で開くときの表示に使う。合計からの値引きが消費税より大きく、
      // 税込の金額が税抜の金額を下回る明細があるときは、税込の明細として登録する（API は税抜 ≦ 税込を求める）
      const keepTax =
        isExcluded &&
        debitLines.every((line) => (finalAmounts.get(line.key) ?? 0) >= (baseAmounts.get(line.key) ?? 0));
      // 入れた値引きと値引きの前の金額は、修正・コピーで元の通りに開くために送る（M37）。
      // 外税を税込の明細として登録するときは、元の計算に戻せないので送らない
      const saveDiscounts = hasDiscount && (!isExcluded || keepTax);
      const body = {
        date,
        store_name: storeName.trim() || null,
        ...(saveDiscounts && subtotalDiscount.trim() !== ""
          ? { subtotal_discount_value: Number(subtotalDiscount), subtotal_discount_unit: subtotalDiscountUnit }
          : {}),
        ...(saveDiscounts && isExcluded && totalDiscount.trim() !== "" ? { total_discount: Number(totalDiscount) } : {}),
        debits: [
          ...debitLines.map((line) => ({
            element_type: EXPENSE_ELEMENT_TYPE,
            account_id: line.expenseAccountId ? Number(line.expenseAccountId) : uncategorizedId,
            // 金額はいつも税込・値引きのあと。外税のときは、税率と税抜の金額（値引きのあと）も一緒に送る（修正のときの表示に使う）
            amount: finalAmounts.get(line.key),
            item_name: line.itemName.trim() || null,
            tag_ids: line.tagName.trim() ? [tagIds.get(line.tagName.trim())] : [],
            ...(keepTax ? { tax_rate: lineTaxRate(line), tax_excluded_amount: baseAmounts.get(line.key) } : {}),
            ...(saveDiscounts ? { entered_amount: Number(line.amount) || 0 } : {}),
            ...(saveDiscounts && line.discount.trim() !== ""
              ? { discount_value: Number(line.discount), discount_unit: line.discountUnit }
              : {})
          })),
          // 立て替えた分は立替金の口座の明細（資産）。支出には入らない
          ...advanceLines.map((line) => ({
            element_type: ASSET_ELEMENT_TYPE,
            account_id: Number(line.receivableId),
            amount: Number(line.amount),
            item_name: "立替"
          })),
          // もらったポイントはポイントの口座の明細（資産）。同じ額を貸方の収益科目に入れる
          ...earnedPointLines.map((line) => ({
            element_type: ASSET_ELEMENT_TYPE,
            account_id: Number(line.pointId),
            amount: Number(line.amount),
            item_name: "もらったポイント"
          }))
        ],
        credits: [
          ...creditLines.map((line) => {
            const account = paymentAccounts.find((a) => paymentKey(a) === line.paymentKey);

            const count = installmentCountOf(line);

            return {
              element_type: account?.element_type,
              payment_method_type: account?.payment_method_type,
              account_id: account?.id,
              amount: creditAmountOf(line),
              // 分割払い（M49）。カード払いで 2 回以上のときだけ送る
              ...(count > 1 ? { installment_count: count, installment_fee: Number(line.installmentFee.trim() || 0) } : {}),
              // リボ払い（M50）にしたカード払いは、リボのまま作り直す
              ...(line.revolving ? { revolving: true } : {}),
              // 買うごとに請求する後払い（M52）の期日。空なら API が買った日 + 目安の日数にする
              ...(isPerPurchasePayLater(account) && line.dueDate ? { due_date: line.dueDate } : {})
            };
          }),
          ...(earnedPointLines.length > 0
            ? [
                {
                  element_type: REVENUE_ELEMENT_TYPE,
                  payment_method_type: 0,
                  account_id: Number(pointRevenueId),
                  amount: earnedPointTotal
                }
              ]
            : [])
        ]
      };

      if (isEdit && journal) {
        await updateJournalEntry(journal.id, body);
        // 修正のあとは、開いていた条件（期間・キーワードなど）の仕訳一覧へ戻る（M36）
        router.push(lastJournalListUrl());
        return;
      }

      const { journal_id: journalId } = await createJournalEntry(body);

      setSaved({ journalId, date, amount: debitTotal });
      setStatus("success");
      setDate(localToday());
      setStoreName("");
      setDebitLines([emptyDebitLine()]);
      setAdvanceLines([]);
      setEarnedPointLines([]);
      setSubtotalDiscount("");
      setTotalDiscount("");
      setReceiptDiscountOpen(false);
      setCreditLines([emptyCreditLine()]);
      setTaxOverrides({});
      showResult();
    } catch (error) {
      if (isUnauthorized(error)) {
        router.replace("/login");
        return;
      }

      setStatus("error");
      setErrorMessage(extractErrorMessage(error, isEdit));
      showResult();
    }
  };

  const isSubmitting = status === "submitting";
  const submitButton = journalSubmitButton(isEdit ? "edit" : copy ? "copy" : undefined, isSubmitting);
  const inputClass =
    "rounded-md border border-black/15 px-3 py-2 text-sm focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 dark:border-white/15 dark:bg-black/20";
  const lineInputClass =
    "rounded-md border border-black/15 px-2.5 py-1.5 text-sm focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 dark:border-white/15 dark:bg-black/20";

  return (
    <form
      ref={formRef}
      onSubmit={handleSubmit}
      className="flex w-full flex-col gap-5 rounded-xl border border-black/10 bg-white p-6 shadow-sm dark:border-white/10 dark:bg-black/20"
    >
      {status === "success" && saved && (
        <div
          role="status"
          className="flex flex-col gap-2 rounded-md bg-green-50 px-3 py-2 text-sm text-green-700 dark:bg-green-900/30 dark:text-green-300"
        >
          <p>
            登録しました: {saved.date.replaceAll("-", "/")}{" "}
            <span className="font-semibold tabular-nums">¥{saved.amount.toLocaleString("ja-JP")}</span>
          </p>
          <div className="flex flex-wrap gap-4">
            <Link href={`/journal-entries/${saved.journalId}/edit`} className="font-medium underline underline-offset-2">
              くわしく直す
            </Link>
            <Link href={journalListUrlOfDay(saved.date)} className="font-medium underline underline-offset-2">
              この日の仕訳を見る
            </Link>
          </div>
        </div>
      )}

      {errorMessage && (
        <p className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-700 dark:bg-red-900/30 dark:text-red-300">
          {errorMessage}
        </p>
      )}

      {/* PC では日付と店舗名を横に並べる */}
      <div className="flex flex-col gap-5 lg:grid lg:grid-cols-[14rem_minmax(0,1fr)] lg:gap-4">
        <div className="flex flex-col gap-1.5">
          <label htmlFor="journal-date" className="text-sm font-medium text-foreground">
            日付
          </label>
          <DateInput
            id="journal-date"
            label="日付"
            value={date}
            onChange={setDate}
            required
          />
        </div>

        <div className="flex flex-col gap-1.5">
          <label htmlFor="store-name" className="text-sm font-medium text-foreground">
            店舗名（任意）
          </label>
          <div className="relative">
            <input
              id="store-name"
              type="text"
              ref={storeNameInput}
              value={storeName}
              onChange={(e) => setStoreName(e.target.value)}
              className={`${inputClass} w-full pr-9`}
            />
            {storeName !== "" && (
              <ClearTextButton
                label="店舗名"
                onClear={() => {
                  setStoreName("");
                  storeNameInput.current?.focus();
                }}
              />
            )}
          </div>
        </div>
      </div>

      {/* 外税のレシートは、税抜の金額と税率を入れれば、消費税を計算して税込で登録する */}
      <div className="flex flex-col gap-1.5">
        <span className="text-sm font-medium text-foreground">レシートの金額</span>
        <div className="grid grid-cols-2 gap-1 rounded-lg bg-black/5 p-1 lg:max-w-sm dark:bg-white/10" role="radiogroup">
          {(
            [
              ["included", "税込（内税）"],
              ["excluded", "税抜（外税）"]
            ] as const
          ).map(([mode, label]) => (
            <button
              key={mode}
              type="button"
              role="radio"
              aria-checked={taxMode === mode}
              onClick={() => changeTaxMode(mode)}
              className={
                taxMode === mode
                  ? "rounded-md bg-white px-3 py-1.5 text-sm font-medium text-foreground shadow-sm dark:bg-black/40"
                  : "rounded-md px-3 py-1.5 text-sm text-black/60 dark:text-white/60"
              }
            >
              {label}
            </button>
          ))}
        </div>
      </div>

      <div className="flex flex-col gap-2.5">
        <div className="flex items-center justify-between">
          <span className="text-sm font-medium text-foreground">明細</span>
          <span className="text-xs tabular-nums text-black/50 dark:text-white/50">{debitLines.length} 件</span>
        </div>

        <div className="flex flex-col gap-2">
          {/* PC: 列の見出し（明細は 1 行に並ぶ） */}
          <div className={`hidden gap-2 px-3.5 text-xs text-black/50 lg:grid dark:text-white/50 ${LINE_GRID}`}>
            <span>品目名</span>
            <span>勘定科目</span>
            <span>子科目</span>
            <span className="text-right">{isExcluded ? "税抜の金額" : "金額"}</span>
            <span>タグ（任意）</span>
          </div>
          {/* スマホ: 品目名 / 科目・金額 / 子科目 / 税率 / タグ の順に縦に積む。PC: 1 行に並べる（M32）。
              Tab で進む順（品目名 → 科目 → 子科目 → 金額 → 税率 → タグ）は、どちらも書いた順のまま */}
          {debitLines.map((line) => (
            <div
              key={line.key}
              className={`grid grid-cols-[minmax(0,1fr)_7rem_1.75rem] items-center gap-2 rounded-lg border border-black/10 p-3 lg:py-2 dark:border-white/10 ${LINE_GRID}`}
            >
              <div className="relative col-span-2 col-start-1 row-start-1 min-w-0 lg:col-span-1">
                <input
                  type="text"
                  placeholder={itemNameRequired ? "品目名" : "品目名（任意）"}
                  aria-label="品目名"
                  ref={(el) => {
                    if (el) itemNameInputs.current.set(line.key, el);
                    else itemNameInputs.current.delete(line.key);
                  }}
                  value={line.itemName}
                  onChange={(e) => updateDebitLine(line.key, { itemName: e.target.value })}
                  onKeyDown={moveToNextLine(line)}
                  required={itemNameRequired}
                  className={`${lineInputClass} w-full pr-9`}
                />
                {line.itemName !== "" && (
                  <ClearTextButton
                    label="品目名"
                    onClear={() => {
                      updateDebitLine(line.key, { itemName: "" });
                      itemNameInputs.current.get(line.key)?.focus();
                    }}
                  />
                )}
              </div>
              <select
                aria-label="勘定科目"
                value={parentIdOf(line)}
                onChange={(e) => selectParent(line.key, e.target.value)}
                required={!canOmitAccount}
                className={`${lineInputClass} col-start-1 row-start-2 min-w-0 lg:col-start-2 lg:row-start-1`}
              >
                <option value="">{canOmitAccount ? "選ばない（未分類）" : "勘定科目を選択"}</option>
                {/* 空の選択肢が「未分類」になるときは、同じ科目を二重に出さない（もう選んでいれば出す） */}
                {topLevelExpenseAccounts
                  .filter((a) => !canOmitAccount || a.id !== uncategorizedId || parentIdOf(line) === String(a.id))
                  .map((a) => (
                    <option key={a.id} value={a.id}>
                      {a.name}
                    </option>
                  ))}
              </select>
              {childrenOf(parentIdOf(line)).length > 0 && (
                <select
                  aria-label="子科目"
                  value={line.expenseAccountId}
                  onChange={(e) => updateDebitLine(line.key, { expenseAccountId: e.target.value })}
                  required
                  className={`${lineInputClass} col-span-3 min-w-0 lg:col-span-1 lg:col-start-3 lg:row-start-1`}
                >
                  {/* 親の科目を選んだときの初期値。子科目を選ばなくても登録できる */}
                  <option value={parentIdOf(line)}>
                    （{expenseAccounts.find((a) => String(a.id) === parentIdOf(line))?.name}のまま）
                  </option>
                  {childrenOf(parentIdOf(line)).map((a) => (
                    <option key={a.id} value={a.id}>
                      {a.name}
                    </option>
                  ))}
                </select>
              )}
              <div className="relative col-span-2 col-start-2 row-start-2 lg:col-span-1 lg:col-start-4 lg:row-start-1">
                <span className="pointer-events-none absolute inset-y-0 left-2.5 flex items-center text-sm text-black/40 dark:text-white/40">
                  ¥
                </span>
                <input
                  type="number"
                  min="1"
                  aria-label={isExcluded ? "税抜の金額" : "金額"}
                  placeholder={isExcluded ? "税抜" : ""}
                  value={line.amount}
                  onChange={(e) => updateDebitLine(line.key, { amount: e.target.value })}
                  onKeyDown={moveToNextLine(line)}
                  required
                  className={`${lineInputClass} w-full pl-6 text-right`}
                />
              </div>
              {/* 2 行目: 外税なら税率、値引き（M35）、値引き・消費税のあとの金額 */}
              <div className="col-span-3 flex flex-wrap items-center gap-2 lg:col-span-4 lg:col-start-2 lg:row-start-2">
                {isExcluded && (
                  <>
                    <select
                      aria-label="税率"
                      value={line.rateChoice}
                      onChange={(e) => updateDebitLine(line.key, { rateChoice: e.target.value })}
                      className={`${lineInputClass} w-24 shrink-0`}
                    >
                      {TAX_RATE_CHOICES.map((rate) => (
                        <option key={rate} value={rate}>
                          {rate}%
                        </option>
                      ))}
                      <option value="other">その他</option>
                    </select>
                    {line.rateChoice === "other" && (
                      <div className="relative w-20 shrink-0">
                        <input
                          type="number"
                          min="0"
                          max={MAX_TAX_RATE}
                          aria-label="税率（%）"
                          value={line.customRate}
                          onChange={(e) => updateDebitLine(line.key, { customRate: e.target.value })}
                          onKeyDown={moveToNextLine(line)}
                          required
                          className={`${lineInputClass} w-full pr-6 text-right`}
                        />
                        <span className="pointer-events-none absolute inset-y-0 right-2.5 flex items-center text-sm text-black/40 dark:text-white/40">
                          %
                        </span>
                      </div>
                    )}
                  </>
                )}
                {line.discountOpen || line.discount.trim() !== "" ? (
                  <div className="flex shrink-0 items-center gap-1.5">
                    <span className="text-xs text-black/55 dark:text-white/55">値引き</span>
                    <input
                      type="number"
                      min="0"
                      aria-label="明細の値引き"
                      value={line.discount}
                      onChange={(e) => updateDebitLine(line.key, { discount: e.target.value })}
                      onKeyDown={moveToNextLine(line)}
                      autoFocus={line.discount === ""}
                      className={`${lineInputClass} w-20 text-right`}
                    />
                    <select
                      aria-label="明細の値引きの単位"
                      value={line.discountUnit}
                      onChange={(e) => updateDebitLine(line.key, { discountUnit: e.target.value as DiscountUnit })}
                      className={`${lineInputClass} w-16`}
                    >
                      <option value="yen">円</option>
                      <option value="percent">%</option>
                    </select>
                    <button
                      type="button"
                      tabIndex={-1}
                      onClick={() => removeLineDiscount(line.key)}
                      className="px-1 py-1.5 text-xs font-medium text-blue-600 hover:text-blue-700"
                    >
                      値引きを外す
                    </button>
                  </div>
                ) : (
                  // 値引きの欄は押したときだけ開く（Tab では止まらない）
                  <button
                    type="button"
                    tabIndex={-1}
                    onClick={() => updateDebitLine(line.key, { discountOpen: true })}
                    className="text-xs font-medium text-blue-600 hover:text-blue-700"
                  >
                    + 値引き
                  </button>
                )}
                {(isExcluded || isLineDiscounted(line)) && (
                  <span className="ml-auto text-xs tabular-nums text-black/55 dark:text-white/55">
                    {isLineDiscounted(line) ? "値引き後" : "税込"} ¥{(finalAmounts.get(line.key) ?? 0).toLocaleString()}
                  </span>
                )}
              </div>
              {/* 何のために使ったか。候補に無い名前は、登録のときに新しいタグとして作る */}
              <input
                type="text"
                aria-label="タグ"
                placeholder="タグ（任意。勉強・娯楽など）"
                list="journal-entry-tags"
                value={line.tagName}
                maxLength={MAX_TAG_NAME_LENGTH}
                onChange={(e) => updateDebitLine(line.key, { tagName: e.target.value })}
                onKeyDown={moveToNextLine(line)}
                className={`${lineInputClass} col-span-3 min-w-0 lg:col-span-1 lg:col-start-5 lg:row-start-1 lg:placeholder:text-transparent`}
              />
              {/* 削除は Tab で止まらないようにする（キーボードで明細を入れていくときに、間に挟まらないよう） */}
              <button
                type="button"
                tabIndex={-1}
                onClick={() => removeDebitLine(line.key)}
                disabled={debitLines.length === 1 && advanceLines.length === 0}
                aria-label="この明細を削除"
                className="col-start-3 row-start-1 flex h-7 w-7 shrink-0 items-center justify-center justify-self-end rounded-md text-black/35 hover:text-red-600 disabled:cursor-not-allowed disabled:opacity-30 lg:col-start-6 dark:text-white/35"
              >
                <svg width="16" height="16" viewBox="0 0 16 16" fill="none">
                  <path
                    d="M3.5 4.5h9M6.5 4.5V3a1 1 0 0 1 1-1h1a1 1 0 0 1 1 1v1.5M4.5 4.5l.6 8a1 1 0 0 0 1 .9h3.8a1 1 0 0 0 1-.9l.6-8"
                    stroke="currentColor"
                    strokeWidth="1.3"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  />
                </svg>
              </button>
            </div>
          ))}
          {/* 最後の明細のすぐ下に置く。新しい明細はこのボタンの上に出るので、スクロールしなくて済む */}
          <button
            type="button"
            onClick={addDebitLine}
            className="rounded-lg border border-dashed border-blue-600/40 py-2.5 text-sm font-medium text-blue-600 hover:bg-blue-50 hover:text-blue-700 dark:hover:bg-blue-900/20"
          >
            + 明細を追加
          </button>
          {canOmitAccount && (
            <p className="text-xs text-black/50 dark:text-white/50">
              合計の金額だけでも登録できます。明細を分けるときは、品目名と科目を入れてください。
            </p>
          )}
          <p className="hidden text-xs text-black/50 lg:block dark:text-white/50">
            明細の欄で Enter を押すと、次の明細の品目名へ進みます（最後の明細なら、明細を足します）。Tab で次の欄へ進みます。
          </p>
          <datalist id="journal-entry-tags">
            {tags.map((tag) => (
              <option key={tag.id} value={tag.name} />
            ))}
          </datalist>
        </div>

        {/* レシート全体の値引き・クーポン（M35）。明細の金額の比で各明細に割り振る */}
        <div className="flex flex-col gap-2 lg:max-w-2xl">
          {receiptDiscountOpen || subtotalDiscount.trim() !== "" || totalDiscount.trim() !== "" ? (
            <div className="flex flex-col gap-2 rounded-lg border border-dashed border-black/15 p-3 dark:border-white/15">
              <div className="flex items-center justify-between gap-2">
                <span className="text-sm font-medium text-foreground">レシート全体の値引き・クーポン</span>
                <button
                  type="button"
                  onClick={removeReceiptDiscount}
                  className="shrink-0 px-1 py-1 text-xs font-medium text-blue-600 hover:text-blue-700"
                >
                  値引きを外す
                </button>
              </div>
              <div className="flex flex-wrap items-center gap-2">
                <label htmlFor="subtotal-discount" className="w-44 shrink-0 text-xs text-black/55 dark:text-white/55">
                  {isExcluded ? "小計からの値引き（税の前）" : "全体の値引き"}
                </label>
                <input
                  id="subtotal-discount"
                  type="number"
                  min="0"
                  value={subtotalDiscount}
                  onChange={(e) => setSubtotalDiscount(e.target.value)}
                  className={`${lineInputClass} w-24 text-right`}
                />
                <select
                  aria-label="全体の値引きの単位"
                  value={subtotalDiscountUnit}
                  onChange={(e) => setSubtotalDiscountUnit(e.target.value as DiscountUnit)}
                  className={`${lineInputClass} w-16`}
                >
                  <option value="percent">%</option>
                  <option value="yen">円</option>
                </select>
                <span className="ml-auto text-xs tabular-nums text-black/55 dark:text-white/55">
                  −¥{(subtotalDiscountValue ?? 0).toLocaleString()}
                </span>
              </div>
              {isExcluded && (
                <div className="flex flex-wrap items-center gap-2">
                  <label htmlFor="total-discount" className="w-44 shrink-0 text-xs text-black/55 dark:text-white/55">
                    合計からの値引き（税の後）
                  </label>
                  <div className="relative w-24">
                    <span className="pointer-events-none absolute inset-y-0 left-2.5 flex items-center text-sm text-black/40 dark:text-white/40">
                      ¥
                    </span>
                    <input
                      id="total-discount"
                      type="number"
                      min="0"
                      value={totalDiscount}
                      onChange={(e) => setTotalDiscount(e.target.value)}
                      className={`${lineInputClass} w-full pl-6 text-right`}
                    />
                  </div>
                  <span className="text-xs text-black/50 dark:text-white/50">金額クーポンなど</span>
                </div>
              )}
              <p className="text-xs text-black/50 dark:text-white/50">
                {isExcluded
                  ? "小計からの値引きは消費税を計算する前に、合計からの値引きは消費税を足した後に引きます。"
                  : "値引きを引いた後の金額で入れます。"}
                どちらも明細の金額の比で各明細に割り振ります。ポイントで払った分は、値引きではなく支払い方法で入れてください。
              </p>
            </div>
          ) : (
            <button
              type="button"
              onClick={() => setReceiptDiscountOpen(true)}
              className="self-start text-sm font-medium text-blue-600 hover:text-blue-700"
            >
              + レシート全体の値引き・クーポン
            </button>
          )}
          {hasDiscount && !discountsValid && (
            <p className="text-xs text-red-600 dark:text-red-400">
              値引きが数値になっていないか、金額を超えています（値引きの後も、明細は 1 円以上残してください）。
            </p>
          )}
        </div>

        {isExcluded && taxResult.groups.length > 0 && (
          <div className="flex flex-col gap-1.5 rounded-lg bg-black/5 p-3 text-sm dark:bg-white/5">
            {taxResult.groups.map((group) => (
              <div key={group.rate} className="flex items-center justify-between gap-2">
                <span className="text-black/60 dark:text-white/60">
                  {group.rate}% 対象 ¥{group.subtotal.toLocaleString()}
                </span>
                <div className="flex items-center gap-1.5">
                  <span className="text-xs text-black/55 dark:text-white/55">消費税</span>
                  <div className="relative w-24">
                    <span className="pointer-events-none absolute inset-y-0 left-2.5 flex items-center text-sm text-black/40 dark:text-white/40">
                      ¥
                    </span>
                    <input
                      type="number"
                      min="0"
                      aria-label={`${group.rate}% の消費税`}
                      value={taxOverrides[String(group.rate)] ?? String(group.defaultTax)}
                      onChange={(e) => setTaxOverride(group.rate, e.target.value, group.defaultTax)}
                      className={`${lineInputClass} w-full pl-6 text-right`}
                    />
                  </div>
                </div>
              </div>
            ))}
            <p className="text-xs text-black/50 dark:text-white/50">
              消費税は税率ごとの合計から計算しています（端数は切り捨て）。レシートと違うときは直してください。
            </p>
          </div>
        )}

        {/* 複数人分をまとめて払ったときの、ほかの人・会社の分。立替金の口座に入り、返してもらったら精算の画面で登録する */}
        <div className="flex flex-col gap-2 pt-1 lg:max-w-2xl">
          <div className="flex items-center justify-between">
            <span className="text-sm font-medium text-foreground">立て替え（任意）</span>
            <button
              type="button"
              onClick={() => setAdvanceLines((lines) => [...lines, emptyAdvanceLine()])}
              className="text-sm font-medium text-blue-600 hover:text-blue-700"
            >
              + 立て替えを追加
            </button>
          </div>
          {advanceLines.length === 0 && receivableAccounts.length === 0 && (
            <p className="text-xs text-black/50 dark:text-white/50">
              立て替えるには、「口座・カード・科目・タグの管理」で、種別「立替金」の口座を相手ごとに作ってください。
            </p>
          )}
          {advanceLines.map((line) => (
            <div
              key={line.key}
              className="flex items-center gap-2 rounded-lg border border-dashed border-black/15 p-3 dark:border-white/15"
            >
              <select
                aria-label="立て替えた相手"
                value={line.receivableId}
                onChange={(e) => updateAdvanceLine(line.key, { receivableId: e.target.value })}
                required
                className={`${lineInputClass} min-w-0 flex-1`}
              >
                <option value="">立替金の口座を選択</option>
                {receivableAccounts.map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.name}
                  </option>
                ))}
              </select>
              <div className="relative w-28 shrink-0">
                <span className="pointer-events-none absolute inset-y-0 left-2.5 flex items-center text-sm text-black/40 dark:text-white/40">
                  ¥
                </span>
                <input
                  type="number"
                  min="1"
                  aria-label="立て替えた金額（税込）"
                  value={line.amount}
                  onChange={(e) => updateAdvanceLine(line.key, { amount: e.target.value })}
                  required
                  className={`${lineInputClass} w-full pl-6 text-right`}
                />
              </div>
              <button
                type="button"
                onClick={() => removeAdvanceLine(line.key)}
                aria-label="この立て替えを削除"
                className="flex h-7 w-7 shrink-0 items-center justify-center rounded-md text-black/35 hover:text-red-600 dark:text-white/35"
              >
                <svg width="16" height="16" viewBox="0 0 16 16" fill="none">
                  <path
                    d="M3.5 4.5h9M6.5 4.5V3a1 1 0 0 1 1-1h1a1 1 0 0 1 1 1v1.5M4.5 4.5l.6 8a1 1 0 0 0 1 .9h3.8a1 1 0 0 0 1-.9l.6-8"
                    stroke="currentColor"
                    strokeWidth="1.3"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  />
                </svg>
              </button>
            </div>
          ))}
          {advanceLines.length > 0 && (
            <p className="text-xs text-black/50 dark:text-white/50">
              立て替えた分は税込の金額で入れます。支出には入らず、立替金の残りになります（自分の分の明細は消して 0 件にもできます）。
            </p>
          )}
        </div>

        {/* レシートでもらったポイント。ポイントの口座に入り、同じ額が収入（収益科目）になる。支払いの合計には入らない */}
        <div className="flex flex-col gap-2 pt-1 lg:max-w-2xl">
          <div className="flex items-center justify-between">
            <span className="text-sm font-medium text-foreground">もらったポイント（任意）</span>
            <button
              type="button"
              onClick={() => setEarnedPointLines((lines) => [...lines, emptyEarnedPointLine()])}
              className="text-sm font-medium text-blue-600 hover:text-blue-700"
            >
              + ポイントを追加
            </button>
          </div>
          {earnedPointLines.length === 0 && pointAccounts.length === 0 && (
            <p className="text-xs text-black/50 dark:text-white/50">
              ポイントを入れるには、「口座・カード・科目・タグの管理」で、種別「ポイント」の口座をポイントごとに作ってください。
            </p>
          )}
          {earnedPointLines.map((line) => (
            <div
              key={line.key}
              className="flex items-center gap-2 rounded-lg border border-dashed border-black/15 p-3 dark:border-white/15"
            >
              <select
                aria-label="ポイントの口座"
                value={line.pointId}
                onChange={(e) => updateEarnedPointLine(line.key, { pointId: e.target.value })}
                required
                className={`${lineInputClass} min-w-0 flex-1`}
              >
                <option value="">ポイントの口座を選択</option>
                {pointAccounts.map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.name}
                  </option>
                ))}
              </select>
              <div className="relative w-28 shrink-0">
                <input
                  type="number"
                  min="1"
                  aria-label="もらったポイント"
                  value={line.amount}
                  onChange={(e) => updateEarnedPointLine(line.key, { amount: e.target.value })}
                  required
                  className={`${lineInputClass} w-full pr-7 text-right`}
                />
                <span className="pointer-events-none absolute inset-y-0 right-2.5 flex items-center text-sm text-black/40 dark:text-white/40">
                  pt
                </span>
              </div>
              <button
                type="button"
                onClick={() => removeEarnedPointLine(line.key)}
                aria-label="このポイントを削除"
                className="flex h-7 w-7 shrink-0 items-center justify-center rounded-md text-black/35 hover:text-red-600 dark:text-white/35"
              >
                <svg width="16" height="16" viewBox="0 0 16 16" fill="none">
                  <path
                    d="M3.5 4.5h9M6.5 4.5V3a1 1 0 0 1 1-1h1a1 1 0 0 1 1 1v1.5M4.5 4.5l.6 8a1 1 0 0 0 1 .9h3.8a1 1 0 0 0 1-.9l.6-8"
                    stroke="currentColor"
                    strokeWidth="1.3"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  />
                </svg>
              </button>
            </div>
          ))}
          {earnedPointLines.length > 0 && (
            <>
              <div className="flex items-center gap-2">
                <label htmlFor="point-revenue" className="shrink-0 text-xs text-black/55 dark:text-white/55">
                  収入の科目
                </label>
                <select
                  id="point-revenue"
                  value={pointRevenueId}
                  onChange={(e) => setPointRevenueId(e.target.value)}
                  required
                  className={`${lineInputClass} min-w-0 flex-1`}
                >
                  <option value="">収益科目を選択</option>
                  {revenueAccounts.map((a) => (
                    <option key={a.id} value={a.id}>
                      {a.name}
                    </option>
                  ))}
                </select>
              </div>
              <p className="text-xs text-black/50 dark:text-white/50">
                1 ポイント = 1 円で、ポイントの残高と収入（合計 {earnedPointTotal.toLocaleString()} pt）になります。支払いの合計には入りません。
              </p>
            </>
          )}
        </div>

        <div className="flex items-baseline justify-between pt-0.5">
          <span className="text-sm text-black/55 dark:text-white/55">{isExcluded ? "税込合計" : "借方合計"}</span>
          <span className="text-base font-semibold tabular-nums text-foreground">
            ¥{debitTotal.toLocaleString()}
          </span>
        </div>
      </div>

      <div className="h-px bg-black/10 dark:bg-white/10" />

      <div className="flex flex-col gap-2.5 lg:max-w-2xl">
        <div className="flex items-center justify-between">
          <span className="text-sm font-medium text-foreground">支払い方法</span>
          <button
            type="button"
            onClick={addCreditLine}
            className="text-sm font-medium text-blue-600 hover:text-blue-700"
          >
            + 支払い方法を追加
          </button>
        </div>

        <div className="flex flex-col gap-2">
          {creditLines.map((line) => (
            <div key={line.key} className="flex flex-col gap-2 rounded-lg border border-black/10 p-3 dark:border-white/10">
              <div className="flex items-center gap-2">
                <select
                  value={line.paymentKey}
                  onChange={(e) =>
                    updateCreditLine(line.key, { paymentKey: e.target.value, revolving: false, dueDate: "" })
                  }
                  required
                  className={`${lineInputClass} min-w-0 flex-1`}
                >
                  <option value="">支払い方法を選択</option>
                  <optgroup label="現金・電子マネー・ポイント">
                    {paymentAccounts
                      .filter((a) => a.category === "asset")
                      .map((a) => (
                        <option key={paymentKey(a)} value={paymentKey(a)}>
                          {a.name}
                        </option>
                      ))}
                  </optgroup>
                  <optgroup label="クレジットカード等">
                    {paymentAccounts
                      .filter((a) => a.category === "liability")
                      .map((a) => (
                        <option key={paymentKey(a)} value={paymentKey(a)}>
                          {a.name}
                        </option>
                      ))}
                  </optgroup>
                </select>
                <div className="relative w-28 shrink-0">
                  <span className="pointer-events-none absolute inset-y-0 left-2.5 flex items-center text-sm text-black/40 dark:text-white/40">
                    ¥
                  </span>
                  <input
                    type="number"
                    min="1"
                    value={autoCreditAmount ? (debitTotal > 0 ? String(debitTotal) : "") : line.amount}
                    onChange={(e) => updateCreditLine(line.key, { amount: e.target.value })}
                    readOnly={autoCreditAmount}
                    required
                    className={`${lineInputClass} w-full pl-6 text-right ${autoCreditAmount ? "bg-black/5 dark:bg-white/5" : ""}`}
                  />
                </div>
                <button
                  type="button"
                  onClick={() => removeCreditLine(line.key)}
                  disabled={creditLines.length === 1}
                  aria-label="この支払い方法を削除"
                  className="flex h-7 w-7 shrink-0 items-center justify-center rounded-md text-black/35 hover:text-red-600 disabled:cursor-not-allowed disabled:opacity-30 dark:text-white/35"
                >
                  <svg width="16" height="16" viewBox="0 0 16 16" fill="none">
                    <path
                      d="M3.5 4.5h9M6.5 4.5V3a1 1 0 0 1 1-1h1a1 1 0 0 1 1 1v1.5M4.5 4.5l.6 8a1 1 0 0 0 1 .9h3.8a1 1 0 0 0 1-.9l.6-8"
                      stroke="currentColor"
                      strokeWidth="1.3"
                      strokeLinecap="round"
                      strokeLinejoin="round"
                    />
                  </svg>
                </button>
              </div>
              {/* カード払いのときだけ、支払い回数と手数料の合計（M49）。手数料はカード会社のアプリ・明細に出る合計 */}
              {/* リボ払い（M50）にしたカード払いは、分割にしない。1 回払いに戻すのは仕訳の一覧から */}
              {line.revolving ? (
                <p className="text-xs text-purple-800 dark:text-purple-300">
                  リボ払い（引き落としは「カードの使いみち」の「リボの残り」から登録します）
                </p>
              ) : isCardAccount(paymentAccounts.find((a) => paymentKey(a) === line.paymentKey)) && (
                <InstallmentFields
                  line={line}
                  amount={creditAmountOf(line)}
                  inputClass={lineInputClass}
                  onChange={(patch) => updateCreditLine(line.key, patch)}
                />
              )}
              <PayLaterDueDate
                account={paymentAccounts.find((a) => paymentKey(a) === line.paymentKey)}
                journalDate={date}
                dueDate={line.dueDate}
                onChange={(dueDate) => updateCreditLine(line.key, { dueDate })}
              />
            </div>
          ))}
        </div>

        <div className="flex items-baseline justify-between pt-0.5">
          <span className="text-sm text-black/55 dark:text-white/55">貸方合計</span>
          <span className="text-base font-semibold tabular-nums text-foreground">
            ¥{creditTotal.toLocaleString()}
          </span>
        </div>
      </div>

      {/* 合計・貸借と登録のボタンは画面の下に固定する。明細が多くても、スクロールせずに確かめて登録できる */}
      <div className="sticky bottom-0 -mx-6 -mb-6 flex items-center gap-3 rounded-b-xl border-t border-black/10 bg-background/95 px-6 pt-3 pb-[calc(0.75rem+env(safe-area-inset-bottom))] backdrop-blur dark:border-white/10">
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <div className="flex items-baseline gap-1.5">
            <span className="text-xs text-black/55 dark:text-white/55">{isExcluded ? "税込合計" : "合計"}</span>
            <span className="text-base font-semibold tabular-nums text-foreground">
              ¥{debitTotal.toLocaleString()}
            </span>
          </div>
          {(debitTotal > 0 || creditTotal > 0) && (
            <div
              className={
                isBalanced
                  ? "inline-flex w-fit items-center gap-1.5 rounded-full bg-green-50 px-2.5 py-0.5 text-xs font-medium text-green-700 dark:bg-green-900/30 dark:text-green-300"
                  : "inline-flex w-fit items-center gap-1.5 rounded-full bg-amber-50 px-2.5 py-0.5 text-xs font-medium text-amber-700 dark:bg-amber-900/30 dark:text-amber-300"
              }
            >
              {isBalanced && (
                <svg width="12" height="12" viewBox="0 0 16 16" fill="none">
                  <path
                    d="M3 8.5l3 3 7-7"
                    stroke="currentColor"
                    strokeWidth="1.8"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  />
                </svg>
              )}
              {isBalanced
                ? "貸借一致"
                : `貸借差額 ¥${Math.abs(debitTotal - creditTotal).toLocaleString()}`}
            </div>
          )}
        </div>
        <button
          type="submit"
          disabled={isSubmitting || !isBalanced}
          className={`inline-flex shrink-0 items-center justify-center rounded-md px-6 py-2 text-sm font-medium text-white transition-colors disabled:cursor-not-allowed disabled:opacity-60 ${submitButton.color}`}
        >
          {submitButton.label}
        </button>
      </div>
    </form>
  );
}

// カード払いの支払い回数と手数料の合計（M49）。2 回以上のときは、1 回目と 2 回目以降の引き落とし額の目安を出す
function InstallmentFields({
  line,
  amount,
  inputClass,
  onChange
}: {
  line: CreditLine;
  amount: number;
  inputClass: string;
  onChange: (patch: Partial<CreditLine>) => void;
}) {
  const count = Number(line.installmentCount) || 1;
  const feeValid = installmentFeeValid(line);
  const fee = feeValid ? Number(line.installmentFee.trim() || 0) : 0;
  // 元金と手数料は回数で等分し、端数は 1 回目（DB のトリガーと同じ）
  const first = Math.floor(amount / count) + (amount % count) + Math.floor(fee / count) + (fee % count);
  const rest = Math.floor(amount / count) + Math.floor(fee / count);

  return (
    <div className="flex flex-col gap-1.5">
      <div className="flex flex-wrap items-center gap-2">
        <select
          value={line.installmentCount}
          onChange={(e) =>
            onChange({ installmentCount: e.target.value, ...(e.target.value === "1" ? { installmentFee: "" } : {}) })
          }
          aria-label="支払い回数"
          className={`${inputClass} w-32`}
        >
          {INSTALLMENT_COUNTS.map((n) => (
            <option key={n} value={String(n)}>
              {n === 1 ? "1 回払い" : `分割 ${n} 回`}
            </option>
          ))}
        </select>
        {count > 1 && (
          <label className="flex items-center gap-1.5 text-sm text-black/60 dark:text-white/60">
            手数料の合計
            <span className="relative w-28">
              <span className="pointer-events-none absolute inset-y-0 left-2.5 flex items-center text-sm text-black/40 dark:text-white/40">
                ¥
              </span>
              <input
                type="number"
                min="0"
                inputMode="numeric"
                value={line.installmentFee}
                onChange={(e) => onChange({ installmentFee: e.target.value })}
                placeholder="0"
                className={`${inputClass} w-full pl-6 text-right`}
              />
            </span>
          </label>
        )}
      </div>
      {count > 1 && (
        <p className={`text-xs ${feeValid ? "text-black/55 dark:text-white/55" : "text-red-600"}`}>
          {feeValid
            ? `毎月の引き落とし: 1 回目 ¥${first.toLocaleString()}、2 回目から ¥${rest.toLocaleString()}（支払いの合計 ¥${(amount + fee).toLocaleString()}、手数料は引き落としの日の費用「手数料」）`
            : "手数料は 0 以上の整数で入れてください。"}
        </p>
      )}
    </div>
  );
}
