# frozen_string_literal: true

FactoryBot.define do
  # 請求書で払う後払い（M52）の請求の仕方。既定は月末締め・翌月 27 日が期日
  factory :pay_later_setting do
    user
    liability_account
    billing_type { :monthly }
    cutoff_day { 31 }
    due_day { 27 }
    due_days { nil }

    # 買うごとに請求。期日は買った日から 14 日（目安）
    trait :per_purchase do
      billing_type { :per_purchase }
      cutoff_day { nil }
      due_day { nil }
      due_days { 14 }
    end
  end
end
