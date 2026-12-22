class CreditCard < ApplicationRecord
  belongs_to :liability_account
  # 引き落とし先は預金口座（bank_account）か、カード（payment_card。M53。キャリア決済など）のどちらか
  belongs_to :bank_account, class_name: "AssetAccount", optional: true
  belongs_to :payment_card, class_name: "LiabilityAccount", optional: true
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
