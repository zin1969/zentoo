"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { expenseAccountsApi } from "@/lib/masters/expenseAccounts";
import { revenueAccountsApi } from "@/lib/masters/revenueAccounts";
import type { TwoLevelAccount, TwoLevelAccountInput } from "@/lib/masters/twoLevelAccounts";
import { getMe } from "@/lib/users/me";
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

// errorPrefix はエラーコードの頭（"expense_account" など）
function errorMessage(error: unknown, errorPrefix: string) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "duplicate_account_name":
        return "同じ親の中に、同じ名前の科目があります。";
      case `${errorPrefix}_in_use`:
        return "仕訳で使っているため、削除や親の変更はできません。";
      case `${errorPrefix}_used_by_others`:
        return "ほかの人が使っているか、ほかの人の子科目・共通の子科目があるため、自分だけの科目にはできません。";
      case `${errorPrefix}_has_children`:
        return "子科目があるため、削除や親の設定はできません。";
      case "invalid_parent":
        return "親にできるのは、親の無い科目だけです（共通の科目の親は、共通の科目だけです）。";
      case "common_account_forbidden":
        return "共通の科目を変えられるのは、管理者だけです。";
      case `${errorPrefix}_not_found`:
        return "科目が見つかりません。画面を再読み込みしてください。";
    }

    if (error.data?.errors?.length) {
      return `名前を入力してください（${MAX_NAME_LENGTH} 文字まで）。`;
    }
  }

  return "保存に失敗しました。時間をおいて再度お試しください。";
}

// 親の科目の直後に、その子科目を並べる
function inTreeOrder(accounts: TwoLevelAccount[]) {
  const ids = new Set(accounts.map((account) => account.id));
  const tops = accounts.filter((account) => account.parent_id === null || !ids.has(account.parent_id));

  return tops.flatMap((top) => [
    { account: top, depth: 0 },
    ...accounts.filter((account) => account.parent_id === top.id).map((account) => ({ account, depth: 1 }))
  ]);
}

type AccountFormProps = {
  initial: TwoLevelAccountInput;
  // 親にできる科目（親の無い科目。変更のときは自分自身を除く）。共通の科目の親は、このうち共通の科目だけ
  parents: TwoLevelAccount[];
  // 「共通の科目にする」を選べる（管理者だけ。変更では共通と自分だけを切り替える）
  commonChoice?: boolean;
  // 使われている科目や子科目のある科目は、親を変えられない
  parentLocked?: boolean;
  submitLabel: string;
  busy: boolean;
  onSubmit: (input: TwoLevelAccountInput) => void;
  onCancel?: () => void;
};

function AccountForm({
  initial,
  parents,
  commonChoice = false,
  parentLocked = false,
  submitLabel,
  busy,
  onSubmit,
  onCancel
}: AccountFormProps) {
  const [name, setName] = useState(initial.name);
  const [parentId, setParentId] = useState(initial.parent_id === null ? "" : String(initial.parent_id));
  const [common, setCommon] = useState(initial.common ?? false);
  const parentChoices = common ? parents.filter((parent) => parent.common) : parents;
  // 共通に切り替えて、選んでいた親が選べなくなったら「親なし」に戻す
  const selectedParentId = parentChoices.some((parent) => String(parent.id) === parentId) ? parentId : "";

  return (
    <form
      className="flex flex-col gap-2"
      onSubmit={(e) => {
        e.preventDefault();
        onSubmit({ name: name.trim(), parent_id: selectedParentId === "" ? null : Number(selectedParentId), common });
      }}
    >
      <div className="flex items-center gap-2">
        <input
          type="text"
          aria-label="科目の名前"
          placeholder="科目の名前"
          value={name}
          maxLength={MAX_NAME_LENGTH}
          onChange={(e) => setName(e.target.value)}
          required
          className={`${inputClass} flex-1`}
        />
        <select
          aria-label="親の科目"
          value={selectedParentId}
          onChange={(e) => setParentId(e.target.value)}
          disabled={parentLocked}
          className={`${inputClass} w-32 shrink-0`}
        >
          <option value="">親なし</option>
          {parentChoices.map((parent) => (
            <option key={parent.id} value={parent.id}>
              {parent.name} の下
            </option>
          ))}
        </select>
      </div>
      {commonChoice && (
        <label className="flex items-center gap-2 text-sm text-foreground">
          <input type="checkbox" checked={common} onChange={(e) => setCommon(e.target.checked)} />
          全員の共通の科目にする（外すと自分だけの科目）
        </label>
      )}
      <div className="flex justify-end gap-2">
        {onCancel && (
          <button type="button" onClick={onCancel} disabled={busy} className={buttonClass}>
            やめる
          </button>
        )}
        <button type="submit" disabled={busy || !name.trim()} className={primaryButtonClass}>
          {busy ? "保存中..." : submitLabel}
        </button>
      </div>
    </form>
  );
}

// サーバーコンポーネントのページから関数は渡せないので、種類の名前で設定を選ぶ
const KINDS = {
  expense: { noun: "費用科目", errorPrefix: "expense_account", api: expenseAccountsApi },
  revenue: { noun: "収益科目", errorPrefix: "revenue_account", api: revenueAccountsApi }
} as const;

// 親子 2 階層の科目（費用科目・収益科目）の一覧と、追加・変更・削除。
// 共通の科目を変えられるのは管理者だけ。誰でも自分だけの科目を作れる（共通の親の下にも）
export default function TwoLevelAccountsSection({ kind }: { kind: keyof typeof KINDS }) {
  const { noun, errorPrefix, api } = KINDS[kind];
  const router = useRouter();
  const [accounts, setAccounts] = useState<TwoLevelAccount[] | null>(null);
  // 管理者かどうか（共通の科目の変更・削除のボタンと、「共通」の選択を出し分ける）
  const [admin, setAdmin] = useState(false);
  const [reloadCount, setReloadCount] = useState(0);
  const [editingId, setEditingId] = useState<number | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // 追加フォームを、追加のたびに空に戻すための番号
  const [addFormKey, setAddFormKey] = useState(0);

  useEffect(() => {
    let cancelled = false;

    Promise.all([api.list(), getMe()])
      .then(([data, me]) => {
        if (cancelled) return;

        setAccounts(data);
        setAdmin(me.admin);
      })
      .catch((e) => {
        if (cancelled) return;

        if (e instanceof ApiError && e.status === 401) {
          router.replace("/login");
          return;
        }

        setError(`${noun}の取得に失敗しました。時間をおいて再度お試しください。`);
      });

    return () => {
      cancelled = true;
    };
  }, [api, noun, reloadCount, router]);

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

      setError(errorMessage(e, errorPrefix));
    } finally {
      setBusy(false);
    }
  };

  const remove = (account: TwoLevelAccount) => {
    if (!window.confirm(`${noun}「${account.name}」を削除しますか？`)) return;

    run(() => api.remove(account.id));
  };

  const topLevel = (accounts ?? []).filter((account) => account.parent_id === null);

  return (
    <section className={sectionClass}>
      <h2 className="text-base font-semibold text-foreground">{noun}</h2>

      {error && <p className={errorClass}>{error}</p>}

      {accounts === null ? (
        !error && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>
      ) : (
        <ul className="flex flex-col divide-y divide-black/10 dark:divide-white/10">
          {inTreeOrder(accounts).map(({ account, depth }) => (
            <li key={account.id} className={depth === 1 ? "py-2.5 pl-5" : "py-2.5"}>
              {editingId === account.id ? (
                <AccountForm
                  initial={{ name: account.name, parent_id: account.parent_id, common: account.common }}
                  parents={topLevel.filter((parent) => parent.id !== account.id)}
                  commonChoice={admin}
                  parentLocked={account.in_use || account.has_children}
                  submitLabel="保存"
                  busy={busy}
                  onSubmit={(input) =>
                    run(() => api.update(account.id, input), () => setEditingId(null))
                  }
                  onCancel={() => setEditingId(null)}
                />
              ) : (
                <div className="flex items-center gap-2">
                  <div className="flex min-w-0 flex-1 flex-col">
                    <span className="truncate text-sm text-foreground">
                      {depth === 1 && <span className="text-black/40 dark:text-white/40">└ </span>}
                      {account.name}
                    </span>
                    <span className={noteClass}>
                      {account.common ? "共通" : "自分だけ"}
                      {account.in_use && "・使用中"}
                    </span>
                  </div>
                  {/* 共通の科目を変えられるのは管理者だけ */}
                  {(admin || !account.common) && (
                    <>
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
                      {/* 使っている科目は、仕訳の一覧と月次の支出から抜けないよう削除させない */}
                      <button
                        type="button"
                        onClick={() => remove(account)}
                        disabled={busy || account.in_use || account.has_children}
                        className={dangerButtonClass}
                      >
                        削除
                      </button>
                    </>
                  )}
                </div>
              )}
            </li>
          ))}
        </ul>
      )}

      <div className="flex flex-col gap-2 border-t border-black/10 pt-3 dark:border-white/10">
        <span className="text-sm font-medium text-foreground">{noun}を追加</span>
        <AccountForm
          key={addFormKey}
          initial={{ name: "", parent_id: null, common: false }}
          parents={topLevel}
          commonChoice={admin}
          submitLabel="追加"
          busy={busy}
          onSubmit={(input) => run(() => api.create(input), () => setAddFormKey((n) => n + 1))}
        />
        <p className={noteClass}>
          「共通」の{noun}は全員で使い、変えられるのは管理者だけです。管理者は「変更」で共通と自分だけを切り替えられます（ほかの人が使っている共通の科目は、自分だけにできません）。「自分だけ」の{noun}は、ほかの人には見えません（共通の科目の下にも作れます）。使っている科目は名前だけ変えられます。子科目のある科目は削除できません。
        </p>
      </div>
    </section>
  );
}
