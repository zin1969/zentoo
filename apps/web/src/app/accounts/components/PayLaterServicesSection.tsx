"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import {
  createPayLaterService,
  deletePayLaterService,
  getPayLaterServices,
  updatePayLaterService,
  PAY_LATER_BILLING_LABELS,
  type PayLaterBillingType,
  type PayLaterService,
  type PayLaterServiceInput
} from "@/lib/masters/payLaterServices";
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
const MAX_DUE_DAYS = 365;
const DAYS = Array.from({ length: 31 }, (_, i) => i + 1);

function errorMessage(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "duplicate_account_name":
        return "同じ名前のサービス（またはカード・借入）があります。";
      case "pay_later_service_in_use":
        return "仕訳で使っているため、削除できません。";
      case "pay_later_service_not_found":
        return "サービスが見つかりません。画面を再読み込みしてください。";
    }

    if (error.data?.errors?.length) {
      return `名前（${MAX_NAME_LENGTH} 文字まで）と請求の仕方を入力してください。買うごとに請求するサービスは、期日までの日数（0〜${MAX_DUE_DAYS}）を入れてください。`;
    }
  }

  return "保存に失敗しました。時間をおいて再度お試しください。";
}

function settingSummary(service: PayLaterService) {
  if (service.billing_type === "monthly") {
    return `${PAY_LATER_BILLING_LABELS.monthly}・${service.cutoff_day} 日締め・翌月 ${service.due_day} 日までに払う`;
  }

  if (service.billing_type === "per_purchase") {
    return `${PAY_LATER_BILLING_LABELS.per_purchase}・期日は買った日から ${service.due_days} 日（目安）`;
  }

  return null;
}

type ServiceFormProps = {
  initial?: PayLaterService;
  submitLabel: string;
  busy: boolean;
  onSubmit: (input: PayLaterServiceInput) => void;
  onCancel?: () => void;
};

function ServiceForm({ initial, submitLabel, busy, onSubmit, onCancel }: ServiceFormProps) {
  const [name, setName] = useState(initial?.name ?? "");
  const [billingType, setBillingType] = useState<PayLaterBillingType>(initial?.billing_type ?? "monthly");
  const [cutoffDay, setCutoffDay] = useState(String(initial?.cutoff_day ?? ""));
  const [dueDay, setDueDay] = useState(String(initial?.due_day ?? ""));
  const [dueDays, setDueDays] = useState(String(initial?.due_days ?? "14"));

  const dueDaysValid = /^\d+$/.test(dueDays) && Number(dueDays) <= MAX_DUE_DAYS;
  const isComplete =
    name.trim() && (billingType === "monthly" ? cutoffDay && dueDay : dueDaysValid);

  return (
    <form
      className="flex flex-col gap-2"
      onSubmit={(e) => {
        e.preventDefault();
        onSubmit(
          billingType === "monthly"
            ? { name: name.trim(), billing_type: "monthly", cutoff_day: Number(cutoffDay), due_day: Number(dueDay) }
            : { name: name.trim(), billing_type: "per_purchase", due_days: Number(dueDays) }
        );
      }}
    >
      <input
        type="text"
        aria-label="サービスの名前"
        placeholder="サービスの名前（Paidy・NP後払い など）"
        value={name}
        maxLength={MAX_NAME_LENGTH}
        onChange={(e) => setName(e.target.value)}
        required
        className={inputClass}
      />
      <select
        aria-label="請求の仕方"
        value={billingType}
        onChange={(e) => setBillingType(e.target.value as PayLaterBillingType)}
        className={inputClass}
      >
        <option value="monthly">月ごとにまとめて請求（締め日と期日が決まっている）</option>
        <option value="per_purchase">買うごとに請求（請求書が届く）</option>
      </select>
      {billingType === "monthly" ? (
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
                {day === 31 ? "月末締め" : `${day} 日締め`}
              </option>
            ))}
          </select>
          <select
            aria-label="払う期日"
            value={dueDay}
            onChange={(e) => setDueDay(e.target.value)}
            required
            className={`${inputClass} flex-1`}
          >
            <option value="">払う期日</option>
            {DAYS.map((day) => (
              <option key={day} value={day}>
                翌月 {day === 31 ? "末" : `${day} 日`}
              </option>
            ))}
          </select>
        </div>
      ) : (
        <label className="flex items-center gap-1 text-sm">
          <span className="shrink-0">期日は買った日から</span>
          <input
            type="text"
            inputMode="numeric"
            aria-label="期日までの日数"
            value={dueDays}
            onChange={(e) => setDueDays(e.target.value.trim())}
            className={`${inputClass} w-20`}
          />
          <span className="shrink-0">日（目安。お買い物ごとに直せます）</span>
        </label>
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

// 請求書で払う後払いのサービス（M52）の一覧と、追加・変更・削除
export default function PayLaterServicesSection() {
  const router = useRouter();
  const [services, setServices] = useState<PayLaterService[] | null>(null);
  const [reloadCount, setReloadCount] = useState(0);
  const [editingId, setEditingId] = useState<number | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [addFormKey, setAddFormKey] = useState(0);

  useEffect(() => {
    let cancelled = false;

    getPayLaterServices()
      .then((data) => {
        if (!cancelled) setServices(data);
      })
      .catch((e) => {
        if (cancelled) return;

        if (e instanceof ApiError && e.status === 401) {
          router.replace("/login");
          return;
        }

        setError("後払いのサービスの取得に失敗しました。時間をおいて再度お試しください。");
      });

    return () => {
      cancelled = true;
    };
  }, [reloadCount, router]);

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

  const remove = (service: PayLaterService) => {
    if (!window.confirm(`後払いのサービス「${service.name}」を削除しますか？`)) return;

    run(() => deletePayLaterService(service.id));
  };

  return (
    <section className={sectionClass}>
      <h2 className="text-base font-semibold text-foreground">後払い（請求書で払う）</h2>

      {error && <p className={errorClass}>{error}</p>}

      {services === null ? (
        !error && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>
      ) : services.length === 0 ? (
        <p className={noteClass}>まだありません。</p>
      ) : (
        <ul className="flex flex-col divide-y divide-black/10 dark:divide-white/10">
          {services.map((service) => (
            <li key={service.id} className="py-2.5">
              {editingId === service.id ? (
                <ServiceForm
                  initial={service}
                  submitLabel="保存"
                  busy={busy}
                  onSubmit={(input) => run(() => updatePayLaterService(service.id, input), () => setEditingId(null))}
                  onCancel={() => setEditingId(null)}
                />
              ) : (
                <div className="flex items-center gap-2">
                  <div className="flex min-w-0 flex-1 flex-col">
                    <span className="truncate text-sm text-foreground">{service.name}</span>
                    {settingSummary(service) ? (
                      <span className={noteClass}>
                        {settingSummary(service)}
                        {service.in_use && "・使用中"}
                      </span>
                    ) : (
                      <span className="text-xs text-amber-700 dark:text-amber-300">
                        請求の仕方がありません。「変更」から登録してください。
                      </span>
                    )}
                  </div>
                  <button
                    type="button"
                    onClick={() => {
                      setError(null);
                      setEditingId(service.id);
                    }}
                    disabled={busy}
                    className={buttonClass}
                  >
                    変更
                  </button>
                  <button
                    type="button"
                    onClick={() => remove(service)}
                    disabled={busy || service.in_use}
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
        <span className="text-sm font-medium text-foreground">後払いのサービスを追加</span>
        <ServiceForm
          key={addFormKey}
          submitLabel="追加"
          busy={busy}
          onSubmit={(input) => run(() => createPayLaterService(input), () => setAddFormKey((n) => n + 1))}
        />
        <p className={noteClass}>
          コンビニや振込で自分で払う後払い（Paidy・NP 後払いなど）を登録します。お買い物登録の支払い方法に出て、払う期日と額は「後払いの請求」で確かめられます。請求の仕方を変えても、登録済みのお買い物の期日は変わりません。スマホ決済のあと払いなど、決まった日に口座から引き落とされるものは、上の「クレジットカード」として登録してください。
        </p>
      </div>
    </section>
  );
}
