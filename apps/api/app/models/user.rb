class User < ApplicationRecord
  # password_digest が NULL のユーザー（system 等）を作れるよう、presence 検証は行わない
  has_secure_password validations: false

  has_many :expense_accounts
  has_many :revenue_accounts
  has_many :liability_accounts
  has_many :asset_accounts
  has_many :equity_accounts
  has_many :credit_cards
  has_many :pay_later_settings
  has_many :loans
  has_many :tags
  has_many :recurring_entries
  has_many :budgets
end
