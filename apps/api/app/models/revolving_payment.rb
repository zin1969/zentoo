# リボ払い（M50）の毎月の引き落としとして登録した仕訳
class RevolvingPayment < ApplicationRecord
  belongs_to :user
  belongs_to :liability_account
  belongs_to :journal
end
