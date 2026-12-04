class Budget < ApplicationRecord
  # 予算（M20）。費用科目かタグごとに、週・月・年の額を決める。ユーザーごと
  TARGET_EXPENSE_ACCOUNT = 1
  TARGET_TAG = 2

  PERIOD_WEEK = 1
  PERIOD_MONTH = 2
  PERIOD_YEAR = 3

  belongs_to :user
  belongs_to :expense_account, optional: true
  belongs_to :tag, optional: true
  # 科目の予算から外すタグ（DB の ON DELETE CASCADE で一緒に消える）
  has_many :budget_excluded_tags
  has_many :excluded_tags, through: :budget_excluded_tags, source: :tag
  # 額の履歴（M26。DB の ON DELETE CASCADE で一緒に消える）
  has_many :budget_amounts

  # その日に効いている額の履歴。その日より前の履歴が無ければ、いちばん古いもの（DB 関数 get_budget_periods と同じ決め方）
  def amount_on(date)
    amounts = budget_amounts.sort_by(&:effective_from)
    amounts.reverse.find { |amount| amount.effective_from <= date } || amounts.first
  end
end
