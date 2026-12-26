import { ApiError } from "@/lib/api/apiFetch";

export function loanErrorMessage(error: unknown) {
  if (error instanceof ApiError) {
    switch (error.data?.error) {
      case "duplicate_account_name":
        return "同じ名前のローン（またはカード・後払い）があります。";
      case "bank_account_not_found":
        return "引き落とし口座が見つかりません。預金口座を選んでください。";
      case "expense_account_not_found":
        return "利息の科目が見つかりません。選び直してください。";
      case "loan_not_found":
        return "ローンが見つかりません。画面を再読み込みしてください。";
      case "loan_in_use":
        return "返済を登録してあるため、削除できません。先に仕訳一覧で「ローンの返済」の仕訳を削除してください。";
      case "loan_conflicts_with_payments":
        return "登録した返済と合いません。元金は登録した返済の元金の合計以上に、期間は登録した回が入るようにしてください。";
      case "loan_payment_already_registered":
        return "この回はすでに登録されています。画面を再読み込みしてください。";
      case "loan_payment_exceeds_balance":
        return "元金が、残りの元金を超えています。";
      case "loan_payment_month_out_of_range":
        return "この回は返済の期間の外です。画面を再読み込みしてください。";
    }

    if (error.data?.errors?.some((message) => message.startsWith("Payment count is required"))) {
      return "毎月の額では払い終わらないため、完済の月を計算できません。支払終了の月を入れるか、毎月の額・返済条件を確かめてください。";
    }

    if (error.data?.errors?.length) {
      return "入力を確かめてください。返済条件は、適用開始の月が重ならないように入れます。";
    }
  }

  return "保存に失敗しました。時間をおいて再度お試しください。";
}
