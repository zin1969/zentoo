class CreditCard < ApplicationRecord
  belongs_to :liability_account
  belongs_to :bank_account, class_name: "AssetAccount"
  belongs_to :user

  # リボ払い（M50）の方式。設定の無いカードは nil
  enum :revolving_method, {
    principal_fixed: 1, # 元金定額（毎月決まった元金 + 利息）
    total_fixed: 2      # 元利定額（利息込みで毎月決まった額）
  }, validate: { allow_nil: true }

  def revolving?
    revolving_method.present?
  end
end
