"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { getAssetAccounts, type AssetAccount } from "@/lib/masters/assetAccounts";
import {
  createCreditCard,
  deleteCreditCard,
  getCreditCards,
  updateCreditCard,
  REVOLVING_METHOD_LABELS,
  type CreditCard,
  type CreditCardInput,
  type RevolvingMethod
} from "@/lib/masters/creditCards";
import {
  buttonClass,
  dangerButtonClass,
  errorClass,
  inputClass,
  noteClass,
  primaryButtonClass,
  sectionClass
} from "./styles";

const MAX_NAME_LENGTH = 50;
const DEPOSIT_ASSET_TYPE = 2;
const DAYS = Array.from({ length: 31 }, (_, i) => i + 1);

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "duplicate_account_name":
        return "同じ名前のカード（または借入）があります。";
      case "credit_card_in_use":
        return "仕訳で使っているため、削除できません。";
      case "bank_account_not_found":
        return "引き落とし口座が見つかりません。預金口座を選んでください。";
      case "credit_card_not_found":
        return "カードが見つかりません。画面を再読み込みしてください。";
      case "revolving_in_use":
        return "リボ払いにした支払いがあるため、リボの設定を外せません。";
      case "payment_card_not_found":
        return "引き落とし先のカードが使えません。引き落とし口座が預金口座のカードを選んでください。";
      case "payment_card_in_use":
        return "ほかのカードの引き落とし先になっているため、このカードの引き落とし先をカードにはできません。";
    }

    if (error.data?.errors?.length) {
      return `名前（${MAX_NAME_LENGTH} 文字まで）、締め日、支払日、引き落とし先を入力してください。リボ払いは、毎月の額（1 円以上）と年率（0〜100%、小数 2 桁まで）を入れてください。`;
    }
  }

  return "保存に失敗しました。時間をおいて再度お試しください。";
}

function settingSummary(card: CreditCard) {
  if (card.cutoff_day === null || card.payment_day === null) return null;

  // 引き落とし先がカード（M53。キャリア決済など）なら、そのカードに請求される日
  if (card.payment_card_id !== null) {
    return `${card.cutoff_day} 日締め・${card.payment_day} 日に「${card.payment_card_name ?? "(不明なカード)"}」に請求`;
  }

  const setting = `${card.cutoff_day} 日締め・${card.payment_day} 日払い・${card.bank_account_name ?? "(不明な口座)"}`;
  if (!card.revolving_method) return setting;

  return `${setting}・リボ（${REVOLVING_METHOD_LABELS[card.revolving_method]} 毎月 ${(card.revolving_monthly_amount ?? 0).toLocaleString()} 円・年率 ${card.revolving_annual_rate}%）`;
}

const RATE_PATTERN = /^\d{1,3}(\.\d{1,2})?$/;

type CardFormProps = {
  initial?: CreditCard;
  bankAccounts: AssetAccount[];
  // 引き落とし先に選べるカード（M53。引き落とし先が預金口座のカード）
  paymentCards: CreditCard[];
  submitLabel: string;
  busy: boolean;
  onSubmit: (input: CreditCardInput) => void;
  onCancel?: () => void;
};

// 引き落とし先の選択肢の値。"bank-<ID>" は預金口座、"card-<ID>" はカード（M53）
function destinationOf(card: CreditCard | undefined) {
  if (card?.payment_card_id) return `card-${card.payment_card_id}`;
  if (card?.bank_account_id) return `bank-${card.bank_account_id}`;

  return "";
}

function CardForm({ initial, bankAccounts, paymentCards, submitLabel, busy, onSubmit, onCancel }: CardFormProps) {
  const [name, setName] = useState(initial?.name ?? "");
  const [cutoffDay, setCutoffDay] = useState(String(initial?.cutoff_day ?? ""));
  const [paymentDay, setPaymentDay] = useState(String(initial?.payment_day ?? ""));
  const [destination, setDestination] = useState(destinationOf(initial));
  const paidByCard = destination.startsWith("card-");
  const destinationId = Number(destination.split("-")[1]);
  const [revolvingMethod, setRevolvingMethod] = useState<RevolvingMethod | "">(initial?.revolving_method ?? "");
  const [monthlyAmount, setMonthlyAmount] = useState(String(initial?.revolving_monthly_amount ?? ""));
  const [annualRate, setAnnualRate] = useState(String(initial?.revolving_annual_rate ?? ""));

  const revolvingComplete =
    !revolvingMethod ||
    (/^\d+$/.test(monthlyAmount) && Number(monthlyAmount) > 0 && RATE_PATTERN.test(annualRate) && Number(annualRate) <= 100);
  const isComplete = name.trim() && cutoffDay && paymentDay && destination && (paidByCard || revolvingComplete);

  return (
    <form
      className="flex flex-col gap-2"
      onSubmit={(e) => {
        e.preventDefault();
        onSubmit({
          name: name.trim(),
          cutoff_day: Number(cutoffDay),
          payment_day: Number(paymentDay),
          ...(paidByCard ? { payment_card_id: destinationId } : { bank_account_id: destinationId }),
          // 引き落とし先がカードのカードは、リボの設定を持たない
          ...(revolvingMethod && !paidByCard
            ? {
                revolving_method: revolvingMethod,
                revolving_monthly_amount: Number(monthlyAmount),
                revolving_annual_rate: Number(annualRate)
              }
            : { revolving_method: null })
        });
      }}
    >
      <input
        type="text"
        aria-label="カードの名前"
        placeholder="カードの名前"
        value={name}
        maxLength={MAX_NAME_LENGTH}
        onChange={(e) => setName(e.target.value)}
        required
        className={inputClass}
      />
      <div className="flex items-center gap-2">
        <select
          aria-label="締め日"
          value={cutoffDay}
          onChange={(e) => setCutoffDay(e.target.value)}
          required
          className={`${inputClass} flex-1`}
        >
          <option value="">締め日</option>
          {DAYS.map((day) => (
            <option key={day} value={day}>
              {day} 日締め
            </option>
          ))}
        </select>
        <select
          aria-label="支払日"
          value={paymentDay}
          onChange={(e) => setPaymentDay(e.target.value)}
          required
          className={`${inputClass} flex-1`}
        >
          <option value="">{paidByCard ? "請求される日" : "支払日"}</option>
          {DAYS.map((day) => (
            <option key={day} value={day}>
              {paidByCard ? `${day} 日に請求` : `${day} 日払い`}
            </option>
          ))}
        </select>
      </div>
      <select
        aria-label="引き落とし先"
        value={destination}
        onChange={(e) => setDestination(e.target.value)}
        required
        className={inputClass}
      >
        <option value="">引き落とし先を選択</option>
        <optgroup label="預金口座">
          {bankAccounts.map((account) => (
            <option key={account.id} value={`bank-${account.id}`}>
              {account.name}
            </option>
          ))}
        </optgroup>
        {/* キャリア決済など、ほかのカードに請求されるもの（M53） */}
        <optgroup label="カード（キャリア決済など）">
          {paymentCards
            .filter((card) => card.id !== initial?.id)
            .map((card) => (
              <option key={card.id} value={`card-${card.id}`}>
                {card.name}
              </option>
            ))}
        </optgroup>
      </select>
      {paidByCard ? (
        <p className="text-xs text-black/55 dark:text-white/55">
          請求される日に選んだカードの払いになり、そのカードの締め日・支払日で口座から引き落とされます。分割払い・リボ払いにはできません。
        </p>
      ) : (
        <select
          aria-label="リボ払い"
          value={revolvingMethod}
          onChange={(e) => setRevolvingMethod(e.target.value as RevolvingMethod | "")}
          className={inputClass}
        >
          <option value="">リボ払いは使わない</option>
          <option value="principal_fixed">リボ払い：元金定額（決まった元金 + 利息）</option>
          <option value="total_fixed">リボ払い：元利定額（利息込みで決まった額）</option>
        </select>
      )}
      {revolvingMethod && !paidByCard && (
        <div className="flex items-center gap-2">
          <label className="flex flex-1 items-center gap-1 text-sm">
            <span className="shrink-0">毎月</span>
            <input
              type="text"
              inputMode="numeric"
              aria-label="リボの毎月の額"
              placeholder="10000"
              value={monthlyAmount}
              onChange={(e) => setMonthlyAmount(e.target.value.trim())}
              className={`${inputClass} w-full`}
            />
            <span className="shrink-0">円</span>
          </label>
          <label className="flex flex-1 items-center gap-1 text-sm">
            <span className="shrink-0">年率</span>
            <input
              type="text"
              inputMode="decimal"
              aria-label="リボの年率"
              placeholder="15.0"
              value={annualRate}
              onChange={(e) => setAnnualRate(e.target.value.trim())}
              className={`${inputClass} w-full`}
            />
            <span className="shrink-0">%</span>
          </label>
        </div>
      )}
      <div className="flex justify-end gap-2">
        {onCancel && (
          <button type="button" onClick={onCancel} disabled={busy} className={buttonClass}>
            やめる
          </button>
        )}
        <button type="submit" disabled={busy || !isComplete} className={primaryButtonClass}>
          {busy ? "保存中..." : submitLabel}
        </button>
      </div>
    </form>
  );
}

// クレジットカードと、その引き落とし設定（締め日・支払日・引き落とし口座）の一覧と、追加・変更・削除
export default function CreditCardsSection() {
  const router = useRouter();
  const [cards, setCards] = useState<CreditCard[] | null>(null);
  const [bankAccounts, setBankAccounts] = useState<AssetAccount[]>([]);
  const [reloadCount, setReloadCount] = useState(0);
  const [editingId, setEditingId] = useState<number | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // 追加フォームを、追加のたびに空に戻すための番号
  const [addFormKey, setAddFormKey] = useState(0);

  useEffect(() => {
    let cancelled = false;

    Promise.all([getCreditCards(), getAssetAccounts()])
      .then(([cardData, assetAccounts]) => {
        if (cancelled) return;

        setCards(cardData);
        // 引き落とし口座に選べるのは預金口座だけ
        setBankAccounts(assetAccounts.filter((account) => account.payment_method_type === DEPOSIT_ASSET_TYPE));
      })
      .catch((e) => {
        if (cancelled) return;

        if (e instanceof ApiError && e.status === 401) {
          router.replace("/login");
          return;
        }

        setError("カードの取得に失敗しました。時間をおいて再度お試しください。");
      });

    return () => {
      cancelled = true;
    };
  }, [reloadCount, router]);

  // 保存・削除をして、成功したら一覧を読み直す
  const run = async (action: () => Promise<unknown>, onSuccess?: () => void) => {
    setBusy(true);
    setError(null);

    try {
      await action();
      onSuccess?.();
      setReloadCount((n) => n + 1);
    } catch (e) {
      if (e instanceof ApiError && e.status === 401) {
        router.replace("/login");
        return;
      }

      setError(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  // 引き落とし先に選べるカード（M53）: 引き落とし先が預金口座のカード
  const paymentCards = (cards ?? []).filter((card) => card.bank_account_id !== null);

  const remove = (card: CreditCard) => {
    if (!window.confirm(`カード「${card.name}」を削除しますか？`)) return;

    run(() => deleteCreditCard(card.id));
  };

  return (
    <section className={sectionClass}>
      <h2 className="text-base font-semibold text-foreground">クレジットカード</h2>

      {error && <p className={errorClass}>{error}</p>}

      {cards === null ? (
        !error && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>
      ) : (
        <ul className="flex flex-col divide-y divide-black/10 dark:divide-white/10">
          {cards.map((card) => (
            <li key={card.id} className="py-2.5">
              {editingId === card.id ? (
                <CardForm
                  initial={card}
                  bankAccounts={bankAccounts}
                  paymentCards={paymentCards}
                  submitLabel="保存"
                  busy={busy}
                  onSubmit={(input) => run(() => updateCreditCard(card.id, input), () => setEditingId(null))}
                  onCancel={() => setEditingId(null)}
                />
              ) : (
                <div className="flex items-center gap-2">
                  <div className="flex min-w-0 flex-1 flex-col">
                    <span className="truncate text-sm text-foreground">{card.name}</span>
                    {settingSummary(card) ? (
                      <span className={noteClass}>
                        {settingSummary(card)}
                        {card.in_use && "・使用中"}
                      </span>
                    ) : (
                      <span className="text-xs text-amber-700 dark:text-amber-300">
                        引き落とし設定がありません。「変更」から登録してください。
                      </span>
                    )}
                  </div>
                  <button
                    type="button"
                    onClick={() => {
                      setError(null);
                      setEditingId(card.id);
                    }}
                    disabled={busy}
                    className={buttonClass}
                  >
                    変更
                  </button>
                  {/* 使っているカードは、仕訳の一覧に「不明な科目」が出ないよう削除させない */}
                  <button
                    type="button"
                    onClick={() => remove(card)}
                    disabled={busy || card.in_use}
                    className={dangerButtonClass}
                  >
                    削除
                  </button>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}

      <div className="flex flex-col gap-2 border-t border-black/10 pt-3 dark:border-white/10">
        <span className="text-sm font-medium text-foreground">カードを追加</span>
        <CardForm
          key={addFormKey}
          bankAccounts={bankAccounts}
          paymentCards={paymentCards}
          submitLabel="追加"
          busy={busy}
          onSubmit={(input) => run(() => createCreditCard(input), () => setAddFormKey((n) => n + 1))}
        />
        <p className={noteClass}>
          締め日・支払日を変えても、登録済みの引き落としの日付は変わりません（これから登録する分から使います）。月に無い日（31 日など）は月末として扱います。未払いの残高は「開始負債登録」で登録します。リボ払いを使うカードは、リボの方式・毎月の額・年率を入れてください（カード会社のアプリや明細に書いてあります）。キャリア決済（携帯料金とまとめて払う買い物）は、引き落とし先に携帯料金を払うカードを選び、締め日と、そのカードに請求される日を入れます。
        </p>
      </div>
    </section>
  );
}
