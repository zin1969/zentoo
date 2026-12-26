FactoryBot.define do
  factory :expense_account do
    name { "default" }
    association :user

    # 全ユーザーが使える共通科目
    trait :common do
      user { nil }
    end

    trait :food do
      name { "食費" }
    end

    trait :entertainment do
      name { "娯楽費" }
    end

    trait :transportation do
      name { "交通費" }
    end

    trait :education do
      name { "教育費" }
    end

    trait :eating_out do
      name { "外食費" }
    end

    trait :movie do
      name { "映画" }
    end

    trait :streaming do
      name { "配信サービス" }
    end

    trait :manga do
      name { "漫画" }
    end

    # 株の売りで、取得額より安く売ったときに使う
    trait :stock_loss do
      name { "株式売却損" }
    end

    # かんたん入力（M56）で科目を選ばなかった支出
    trait :uncategorized do
      name { "未分類" }
    end

    # 分割払いの手数料（M49）。credits_after_insert トリガーが名前で探す
    trait :fee do
      name { "手数料" }
    end
  end
end
