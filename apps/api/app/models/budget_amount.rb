class BudgetAmount < ApplicationRecord
  # 予算の額の履歴（M26）。effective_from（期間の初日）の期間から、この額になる。
  # 月の予算は、1〜12 月で月ごとに決めた額（monthly_amounts。12 個）を持てる。そのときの amount は 0
  belongs_to :budget
end
