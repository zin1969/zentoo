"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { revolvableCredit, setJournalRevolving, type Journal } from "@/lib/journals/journals";

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "revolving_not_set":
        return "このカードにはリボ払いの設定がありません。「設定」の「クレジットカード」で、リボの方式・毎月の額・年率を入れてください。";
      case "direct_debit_already_paid":
        return "引き落とし日を過ぎているため、リボにできません。";
      case "revolving_payment_already_registered":
        return "買った日より後のリボの引き落としを登録しているため、1 回払いに戻せません。";
      case "card_payment_required":
        return "1 回払いのカード払いの仕訳だけ、リボにできます。";
    }

    if (error.status === 404) {
      return "この仕訳は見つかりませんでした。すでに削除されている可能性があります。";
    }
  }

  return "リボ払いの変更に失敗しました。時間をおいて再度お試しください。";
}

type Props = {
  journal: Journal;
  onChanged: () => void;
};

// あとからリボ（M50）。1 回払いのカード払いをリボにする・1 回払いに戻す。
// リボにすると引き落とし仕訳を消し、カードのリボの残高に積む
export default function RevolvingToggle({ journal, onChanged }: Props) {
  const router = useRouter();
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const credit = revolvableCredit(journal);
  if (!credit) return null;

  const toRevolving = !credit.revolving;

  const run = async () => {
    const message = toRevolving
      ? `この ${credit.amount.toLocaleString()} 円のカード払いをリボにしますか？\n引き落とし仕訳を消して、「${credit.account_name ?? "カード"}」のリボの残高に入れます。`
      : "1 回払いに戻しますか？\n締め日・支払日から、引き落とし仕訳を作り直します。";
    if (!window.confirm(message)) return;

    setSaving(true);
    setError(null);

    try {
      await setJournalRevolving(journal.id, toRevolving);
      onChanged();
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
    <>
      <button
        type="button"
        disabled={saving}
        onClick={run}
        className="rounded-md border border-black/15 px-3 py-1.5 text-sm text-foreground disabled:cursor-not-allowed disabled:opacity-40 dark:border-white/15"
      >
        {saving ? "変更中..." : toRevolving ? "リボにする" : "1 回払いに戻す"}
      </button>
      {error && <p className="basis-full text-right text-xs text-red-700 dark:text-red-300">{error}</p>}
    </>
  );
}
