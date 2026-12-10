"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import {
  ASSET_TYPES,
  INVESTMENT_ASSET_TYPE,
  INVESTMENT_KINDS,
  INVESTMENT_KIND_FUND,
  POINT_ASSET_TYPE,
  createAssetAccount,
  isReservableType,
  deleteAssetAccount,
  getAssetAccounts,
  updateAssetAccount,
  type AssetAccount,
  type AssetAccountInput
} from "@/lib/masters/assetAccounts";
import { getAccountBalances } from "@/lib/reports/accountBalances";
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

function formatYen(amount: number) {
  return `${amount < 0 ? "−" : ""}¥${Math.abs(amount).toLocaleString("ja-JP")}`;
}

// 絞り込みのボタン用の短い名前（「投資（iDeCo・NISA・株式など）」→「投資」）
function shortTypeLabel(label: string) {
  return label.split("（")[0];
}

function assetTypeLabel(account: AssetAccount) {
  const label = ASSET_TYPES.find((type) => type.value === account.payment_method_type)?.label ?? "不明";
  const kind = INVESTMENT_KINDS.find((k) => k.value === account.investment_kind)?.label;

  return kind ? `${label}・${kind}` : label;
}

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "duplicate_account_name":
        return "同じ名前の口座があります。";
      case "cash_account_already_exists":
        return "現金の口座は 1 つだけ登録できます。";
      case "asset_account_in_use":
        return "仕訳かカードの引き落とし口座で使っているため、削除や種別の変更はできません。";
      case "asset_account_not_found":
        return "口座が見つかりません。画面を再読み込みしてください。";
      case "asset_account_has_shares":
        return "株数を登録している口座は、投資信託・年金にできません。";
    }

    if (error.data?.errors?.length) {
      return `名前を入力してください（${MAX_NAME_LENGTH} 文字まで）。`;
    }
  }

  return "保存に失敗しました。時間をおいて再度お試しください。";
}

type AccountFormProps = {
  initial: AssetAccountInput;
  // 使われている口座は、種別を変えられない
  typeLocked?: boolean;
  submitLabel: string;
  busy: boolean;
  onSubmit: (input: AssetAccountInput) => void;
  onCancel?: () => void;
};

function AccountForm({ initial, typeLocked = false, submitLabel, busy, onSubmit, onCancel }: AccountFormProps) {
  const [name, setName] = useState(initial.name);
  const [assetType, setAssetType] = useState(initial.asset_type);
  // 投資の区分。新しく投資の口座を作るときは、投資信託・年金（ファンド）を初期値にする
  const [investmentKind, setInvestmentKind] = useState<number>(initial.investment_kind ?? INVESTMENT_KIND_FUND);
  const isInvestment = assetType === INVESTMENT_ASSET_TYPE;
  // 取り置き額（M47）。空は 0
  const [reserved, setReserved] = useState(initial.reserved_amount ? String(initial.reserved_amount) : "");
  const reservable = isReservableType(assetType);
  const reservedValid = !reservable || /^\d{0,9}$/.test(reserved);

  return (
    <form
      className="flex flex-col gap-2"
      onSubmit={(e) => {
        e.preventDefault();
        onSubmit({
          name: name.trim(),
          asset_type: assetType,
          investment_kind: isInvestment ? investmentKind : null,
          reserved_amount: reservable && reserved ? Number(reserved) : 0
        });
      }}
    >
      <div className="flex items-center gap-2">
        <input
          type="text"
          aria-label="口座の名前"
          placeholder="口座の名前"
          value={name}
          maxLength={MAX_NAME_LENGTH}
          onChange={(e) => setName(e.target.value)}
          required
          className={`${inputClass} flex-1`}
        />
        <select
          aria-label="口座の種別"
          value={assetType}
          onChange={(e) => setAssetType(Number(e.target.value))}
          disabled={typeLocked}
          className={`${inputClass} w-28 shrink-0`}
        >
          {ASSET_TYPES.map((type) => (
            <option key={type.value} value={type.value}>
              {type.label}
            </option>
          ))}
        </select>
      </div>
      {assetType === POINT_ASSET_TYPE && (
        <span className={noteClass}>
          お店・サービスのポイントは、ポイントごとに口座を作ります（1 ポイント = 1 円）。もらったポイントはお買い物登録の「もらったポイント」で、ポイントで払った分は支払い方法で入れます。
        </span>
      )}
      {reservable && (
        <label className="flex flex-col gap-1">
          <span className="flex items-center gap-2 text-sm text-foreground">
            取り置き額
            <input
              type="text"
              inputMode="numeric"
              placeholder="0"
              value={reserved}
              onChange={(e) => setReserved(e.target.value.replace(/[,，\s]/g, ""))}
              className={`${inputClass} w-36 text-right tabular-nums`}
            />
            円
          </span>
          <span className={noteClass}>
            使わずにとっておきたい額です。ホームの「使えるお金」から除きます（通帳や残高はそのまま）。
          </span>
          {!reservedValid && <span className="text-xs text-red-700 dark:text-red-300">0 以上の数字（9 桁まで）で入れてください。</span>}
        </label>
      )}
      {isInvestment && (
        <div className="flex flex-col gap-1">
          <select
            aria-label="投資の区分"
            value={investmentKind}
            onChange={(e) => setInvestmentKind(Number(e.target.value))}
            className={inputClass}
          >
            {INVESTMENT_KINDS.map((kind) => (
              <option key={kind.value} value={kind.value}>
                {kind.label}
              </option>
            ))}
          </select>
          <span className={noteClass}>
            株式は銘柄ごとに株数で管理します（株の売買・保有株）。投資信託・年金は、ファンドごとに購入金額だけで管理します（積立）。
          </span>
        </div>
      )}
      <div className="flex justify-end gap-2">
        {onCancel && (
          <button type="button" onClick={onCancel} disabled={busy} className={buttonClass}>
            やめる
          </button>
        )}
        <button type="submit" disabled={busy || !name.trim() || !reservedValid} className={primaryButtonClass}>
          {busy ? "保存中..." : submitLabel}
        </button>
      </div>
    </form>
  );
}

// 口座（現金・預金・電子マネー）の一覧と、追加・変更・削除
export default function AssetAccountsSection() {
  const router = useRouter();
  const [accounts, setAccounts] = useState<AssetAccount[] | null>(null);
  const [reloadCount, setReloadCount] = useState(0);
  const [editingId, setEditingId] = useState<number | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // 追加フォームを、追加のたびに空に戻すための番号
  const [addFormKey, setAddFormKey] = useState(0);
  // 口座ごとの今日の残高（M44）。取得できなければ null のまま（残高だけ出さない）
  const [balances, setBalances] = useState<Map<number, number> | null>(null);
  // 絞り込む種別（M44）。null は「すべて」
  const [typeFilter, setTypeFilter] = useState<number | null>(null);

  useEffect(() => {
    let cancelled = false;

    getAssetAccounts()
      .then((data) => {
        if (!cancelled) setAccounts(data);
      })
      .catch((e) => {
        if (cancelled) return;

        if (e instanceof ApiError && e.status === 401) {
          router.replace("/login");
          return;
        }

        setError("口座の取得に失敗しました。時間をおいて再度お試しください。");
      });

    // 残高は補助なので、失敗しても口座の管理はできるようにする
    getAccountBalances()
      .then((data) => {
        if (!cancelled) setBalances(new Map(data.assets.map((b) => [b.account_id, b.balance])));
      })
      .catch(() => {
        if (!cancelled) setBalances(null);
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

  const remove = (account: AssetAccount) => {
    if (!window.confirm(`口座「${account.name}」を削除しますか？`)) return;

    run(() => deleteAssetAccount(account.id));
  };

  // 口座のある種別（選択肢と同じ順）
  const presentTypes = ASSET_TYPES.filter((type) => accounts?.some((a) => a.payment_method_type === type.value));
  // 絞り込んだ種別の口座が無くなったら（削除など）、「すべて」で見る
  const activeFilter = presentTypes.some((type) => type.value === typeFilter) ? typeFilter : null;
  const groups = presentTypes
    .filter((type) => activeFilter === null || type.value === activeFilter)
    .map((type) => {
      const list = (accounts ?? []).filter((a) => a.payment_method_type === type.value);
      return {
        value: type.value,
        label: type.label,
        accounts: list,
        total: list.reduce((sum, a) => sum + (balances?.get(a.id) ?? 0), 0)
      };
    });

  const renderAccount = (account: AssetAccount) => (
    <li key={account.id} className="py-2.5">
      {editingId === account.id ? (
        <AccountForm
          initial={{
            name: account.name,
            asset_type: account.payment_method_type,
            investment_kind: account.investment_kind,
            reserved_amount: account.reserved_amount
          }}
          typeLocked={account.in_use}
          submitLabel="保存"
          busy={busy}
          onSubmit={(input) =>
            run(() => updateAssetAccount(account.id, input), () => setEditingId(null))
          }
          onCancel={() => setEditingId(null)}
        />
      ) : (
        <div className="flex items-center gap-2">
          <div className="flex min-w-0 flex-1 flex-col">
            <span className="flex items-baseline gap-2">
              <span className="min-w-0 flex-1 truncate text-sm text-foreground">{account.name}</span>
              {balances && (
                <span className="shrink-0 text-sm tabular-nums text-foreground">
                  {formatYen(balances.get(account.id) ?? 0)}
                </span>
              )}
            </span>
            <span className={noteClass}>
              {assetTypeLabel(account)}
              {account.in_use && "・使用中"}
              {account.reserved_amount > 0 && `・取り置き ${formatYen(account.reserved_amount)}`}
            </span>
          </div>
          <button
            type="button"
            onClick={() => {
              setError(null);
              setEditingId(account.id);
            }}
            disabled={busy}
            className={buttonClass}
          >
            変更
          </button>
          {/* 使っている口座は、仕訳の一覧に「不明な科目」が出ないよう削除させない */}
          <button
            type="button"
            onClick={() => remove(account)}
            disabled={busy || account.in_use}
            className={dangerButtonClass}
          >
            削除
          </button>
        </div>
      )}
    </li>
  );

  return (
    <section className={sectionClass}>
      <h2 className="text-base font-semibold text-foreground">口座（現金・預金・電子マネー・ポイントなど）</h2>

      {error && (
        <p className={errorClass}>
          {error}
        </p>
      )}

      {accounts === null ? (
        !error && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>
      ) : (
        <>
          {/* 種別で絞り込む（M44）。口座のある種別だけ出す */}
          {presentTypes.length > 1 && (
            <div role="group" aria-label="種別で絞り込む" className="-mx-1 flex gap-1.5 overflow-x-auto px-1 pb-1">
              {[{ value: null, label: "すべて" }, ...presentTypes].map((type) => {
                const selected = activeFilter === type.value;

                return (
                  <button
                    key={type.value ?? "all"}
                    type="button"
                    aria-pressed={selected}
                    onClick={() => setTypeFilter(type.value)}
                    className={`shrink-0 whitespace-nowrap rounded-full border px-3 py-1 text-xs ${
                      selected
                        ? "border-blue-600 bg-blue-600 text-white"
                        : "border-black/15 text-foreground dark:border-white/15"
                    }`}
                  >
                    {shortTypeLabel(type.label)}
                  </button>
                );
              })}
            </div>
          )}

          {/* 種別ごとの見出しの下に、口座を登録順で並べる（M44） */}
          <div className="flex flex-col gap-4">
            {groups.map((group) => (
              <div key={group.value} className="flex flex-col">
                <h3 className="flex items-baseline justify-between gap-2 border-b border-black/10 pb-1 text-sm font-medium text-foreground dark:border-white/10">
                  <span>
                    {group.label}
                    <span className={`ml-1 ${noteClass}`}>（{group.accounts.length} 口座）</span>
                  </span>
                  {balances && <span className="tabular-nums">{formatYen(group.total)}</span>}
                </h3>
                <ul className="flex flex-col divide-y divide-black/10 dark:divide-white/10">
                  {group.accounts.map((account) => renderAccount(account))}
                </ul>
              </div>
            ))}
          </div>
        </>
      )}

      <div className="flex flex-col gap-2 border-t border-black/10 pt-3 dark:border-white/10">
        <span className="text-sm font-medium text-foreground">口座を追加</span>
        <AccountForm
          key={addFormKey}
          initial={{ name: "", asset_type: 2 }}
          submitLabel="追加"
          busy={busy}
          onSubmit={(input) => run(() => createAssetAccount(input), () => setAddFormKey((n) => n + 1))}
        />
        <p className={noteClass}>
          開始残高は「開始資産登録」で登録します。使っている口座は、名前だけ変えられます。
        </p>
      </div>
    </section>
  );
}
