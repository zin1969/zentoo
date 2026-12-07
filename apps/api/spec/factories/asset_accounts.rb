FactoryBot.define do
  factory :asset_account do
    asset_type { :cash }
    name { "default_asset" }
    association :user

    trait :cash do
      asset_type { :cash }
      name { "現金" }
    end

    trait :mufg_yoga do
      asset_type { :deposit }
      name { "三菱UFJ銀行 用賀出張所" }
    end

    trait :mizuho_tamagawa do
      asset_type { :deposit }
      name { "みずほ銀行 玉川支店" }
    end

    trait :suica do
      asset_type { :e_money }
      name { "Suica" }
    end

    trait :securities do
      asset_type { :securities }
      name { "証券口座" }
    end

    # 投資信託・年金（購入金額だけで管理する）
    trait :nisa do
      asset_type { :investment }
      investment_kind { :fund }
      name { "積立 NISA" }
    end

    trait :ideco do
      asset_type { :investment }
      investment_kind { :fund }
      name { "iDeCo" }
    end

    # 現物株の銘柄（種別「投資」）
    trait :toyota do
      asset_type { :investment }
      investment_kind { :stock }
      name { "トヨタ 7203" }
    end

    trait :sony do
      asset_type { :investment }
      investment_kind { :stock }
      name { "ソニー 6758" }
    end

    trait :pasmo do
      asset_type { :e_money }
      name { "PASMO" }
    end

    trait :nanaco do
      asset_type { :e_money }
      name { "nanaco" }
    end

    # ポイント（M33）
    trait :nanaco_point do
      asset_type { :point }
      name { "nanaco ポイント" }
    end

    # 立替金（相手ごと）
    trait :advance_tanaka do
      asset_type { :receivable }
      name { "立替金 田中" }
    end

    trait :advance_suzuki do
      asset_type { :receivable }
      name { "立替金 鈴木" }
    end

    trait :advance_company do
      asset_type { :receivable }
      name { "立替金 会社" }
    end
  end
end
