class AddRateFixedUntilToLoanTerms < ActiveRecord::Migration[8.1]
  # ローン（M54）の返済条件に、この金利で払う最後の月（固定金利の期間の終わり。1 日の日付で持つ）を足す。
  # NULL は決まっていない（変動金利・全期間固定）。この月より後の回は、金利が未定の見込みとして出す
  def change
    add_column :loan_terms, :rate_fixed_until, :date
    add_check_constraint :loan_terms,
                         "rate_fixed_until IS NULL OR (EXTRACT(DAY FROM rate_fixed_until) = 1 AND rate_fixed_until >= start_month)",
                         name: "loan_term_rate_fixed_until"
  end
end
