# ローン（M54）の返済条件。start_month の回から、次の条件の月の前の回まで使う
class LoanTerm < ApplicationRecord
  belongs_to :loan

  enum :repayment_type, {
    level_payment: 1, # 元利均等（毎月の額が同じ。ボーナス月は加算する）
    interest_only: 2  # 利息だけ（在学中など。元金は減らない）
  }
end
