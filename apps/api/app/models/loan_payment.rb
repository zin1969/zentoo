# ローン（M54）の毎月の返済として登録した仕訳
class LoanPayment < ApplicationRecord
  belongs_to :user
  belongs_to :loan
  belongs_to :journal
end
