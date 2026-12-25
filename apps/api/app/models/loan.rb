# ローン（M54）の設定。名前は負債科目（liability_type = 借入金）が持つ
class Loan < ApplicationRecord
  belongs_to :user
  belongs_to :liability_account
  belongs_to :bank_account, class_name: "AssetAccount"
  belongs_to :interest_expense_account, class_name: "ExpenseAccount"
  belongs_to :opening_journal, class_name: "Journal"
  # DB の外部キー（ON DELETE CASCADE）で一緒に消える
  has_many :loan_terms, -> { order(:start_month) }, inverse_of: :loan
  has_many :loan_payments
end
