"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api/apiFetch";
import { getAssetAccounts, type AssetAccount } from "@/lib/masters/assetAccounts";
import { getExpenseAccounts, type ExpenseAccount } from "@/lib/masters/expenseAccounts";
import { createLoan, createLoanPayment, deleteLoan, getLoans, updateLoan, type Loan, type Loans } from "@/lib/reports/loans";
import { errorClass, noteClass, primaryButtonClass, sectionClass } from "../../accounts/components/styles";
import LoanForm from "./LoanForm";
import LoanPanel from "./LoanPanel";
import { formatMonth } from "./format";
import { loanErrorMessage } from "./loanErrorMessage";

const DEPOSIT_ASSET_TYPE = 2;

// ローンの返済（M54）。ローンごとの残りと予定、返済の登録、ローンの追加・変更・削除
export default function LoansView() {
  const router = useRouter();
  const [data, setData] = useState<Loans | null>(null);
  const [bankAccounts, setBankAccounts] = useState<AssetAccount[]>([]);
  const [expenseAccounts, setExpenseAccounts] = useState<ExpenseAccount[]>([]);
  const [reloadCount, setReloadCount] = useState(0);
  // 開いているフォーム: 追加（"new"）か、変更するローンの ID
  const [editing, setEditing] = useState<number | "new" | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  // 通帳から「#loan-<ローンの ID>」で開いたローン（M55）
  const [targetLoanId] = useState<number | null>(() => {
    if (typeof window === "undefined") return null;

    const match = window.location.hash.match(/^#loan-(\d+)$/);
    return match ? Number(match[1]) : null;
  });
  const loaded = data !== null;

  // 読み込んだあと、通帳から開いたローンまでスクロールする（登録し直したあとは動かさない）
  useEffect(() => {
    if (!loaded || targetLoanId === null) return;

    document.getElementById(`loan-${targetLoanId}`)?.scrollIntoView({ block: "start" });
  }, [loaded, targetLoanId]);

  useEffect(() => {
    let cancelled = false;

    Promise.all([getLoans(), getAssetAccounts(), getExpenseAccounts()])
      .then(([loans, assets, expenses]) => {
        if (cancelled) return;

        setData(loans);
        setBankAccounts(assets.filter((account) => account.payment_method_type === DEPOSIT_ASSET_TYPE));
        setExpenseAccounts(expenses);
      })
      .catch((e) => {
        if (cancelled) return;

        if (e instanceof ApiError && e.status === 401) {
          router.replace("/login");
          return;
        }

        setError("ローンの取得に失敗しました。時間をおいて再度お試しください。");
      });

    return () => {
      cancelled = true;
    };
  }, [reloadCount, router]);

  const run = async (action: () => Promise<unknown>, success: string, onSuccess?: () => void) => {
    setBusy(true);
    setError(null);
    setMessage(null);

    try {
      await action();
      onSuccess?.();
      setMessage(success);
      setReloadCount((n) => n + 1);
    } catch (e) {
      if (e instanceof ApiError && e.status === 401) {
        router.replace("/login");
        return;
      }

      setError(loanErrorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  const openForm = (target: number | "new") => {
    setError(null);
    setMessage(null);
    setEditing(target);
  };

  const remove = (loan: Loan) => {
    if (!window.confirm(`ローン「${loan.name}」を削除しますか？ 開始残高の仕訳も消えます。`)) return;

    run(() => deleteLoan(loan.id), `「${loan.name}」を削除しました。`);
  };

  return (
    <div className="flex flex-col gap-4">
      {error && <p className={errorClass}>{error}</p>}
      {message && <p className="text-sm text-green-700 dark:text-green-300">{message}</p>}
      {!data && !error && <p className="text-sm text-black/50 dark:text-white/50">読み込み中...</p>}

      {data && data.loans.length === 0 && editing !== "new" && (
        <p className="rounded-xl border border-dashed border-black/15 px-4 py-6 text-center text-sm text-black/50 dark:border-white/15 dark:text-white/50">
          ローンはまだありません。返済中のローンは、銀行の返済予定表を見ながら、今の残りの元金と、次の返済の月から始めます。
        </p>
      )}

      {data && data.loans.length > 0 && (
        <ul className="flex flex-col gap-3 lg:grid lg:grid-cols-2 lg:items-start">
          {data.loans.map((loan) =>
            editing === loan.id ? (
              <li key={loan.id} className={sectionClass}>
                <h2 className="text-base font-semibold text-foreground">{loan.name}の変更</h2>
                <LoanForm
                  initial={loan}
                  bankAccounts={bankAccounts}
                  expenseAccounts={expenseAccounts}
                  busy={busy}
                  onSubmit={(input) =>
                    run(() => updateLoan(loan.id, input), `「${input.name}」を変更しました。`, () => setEditing(null))
                  }
                  onCancel={() => setEditing(null)}
                />
              </li>
            ) : (
              <LoanPanel
                key={loan.id}
                loan={loan}
                busy={busy}
                openPayment={loan.id === targetLoanId}
                onPay={(input, onSaved) =>
                  run(
                    () => createLoanPayment(input),
                    `${loan.name}の${formatMonth(input.payment_month)}の返済を登録しました。`,
                    onSaved
                  )
                }
                onEdit={() => openForm(loan.id)}
                onDelete={() => remove(loan)}
              />
            )
          )}
        </ul>
      )}

      {data &&
        (editing === "new" ? (
          <section className={sectionClass}>
            <h2 className="text-base font-semibold text-foreground">ローンを追加</h2>
            <LoanForm
              bankAccounts={bankAccounts}
              expenseAccounts={expenseAccounts}
              busy={busy}
              onSubmit={(input) => run(() => createLoan(input), `「${input.name}」を追加しました。`, () => setEditing(null))}
              onCancel={() => setEditing(null)}
            />
          </section>
        ) : (
          <div>
            <button type="button" onClick={() => openForm("new")} disabled={busy} className={primaryButtonClass}>
              ローンを追加
            </button>
          </div>
        ))}

      <p className={noteClass}>
        予定は見込みです。利息は 残りの元金 × 年率 ÷ 12 で計算し、ボーナス分の残高は分けないので、銀行の返済予定表と元金・利息の内訳が少しずれます。毎月の返済は明細の通りに直して登録してください。
      </p>
      <p className={noteClass}>
        まだ登録していない返済は、引き落とし口座の通帳・残高が足りなくなるときの警告・使えるお金に、予定として入ります。返済を「決まった収支」にも入れていると予定が二重に引かれるので、決まった収支の設定は削除してください（登録した仕訳は残ります）。
      </p>
    </div>
  );
}
