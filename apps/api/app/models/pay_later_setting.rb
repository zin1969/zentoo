# 請求書で払う後払い（M52）のサービスごとの請求の仕方
class PayLaterSetting < ApplicationRecord
  belongs_to :user
  belongs_to :liability_account

  enum :billing_type, {
    monthly: 1,      # 月ごとにまとめて請求（締め日・期日。Paidy など）
    per_purchase: 2  # 買うごとに請求（期日までの日数の目安。NP 後払いなど）
  }
end
