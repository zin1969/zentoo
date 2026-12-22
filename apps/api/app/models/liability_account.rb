class LiabilityAccount < ApplicationRecord
  enum :liability_type, {
    loan: 1,          # 借入金
    cashing: 2,       # キャッシング
    credit_card: 3,   # クレジットカード払い
    pay_later: 4      # 請求書で払う後払い（M52。Paidy・NP 後払いなど。自分でコンビニ・振込で払う）
  }

  has_many :credit_cards
  has_one :pay_later_setting
  belongs_to :user
end
