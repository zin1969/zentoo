FactoryBot.define do
  factory :user do
    sequence(:name) { |n| "user_#{n}" }
    password { "password" }
    admin { false }

    trait :system do
      name { "system" }
      password { nil }
    end

    # 管理者（共通の科目を変えられる）
    trait :masa do
      name { "masa" }
      admin { true }
    end

    trait :admin do
      admin { true }
    end
  end
end
