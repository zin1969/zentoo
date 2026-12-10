class AssetAccount < ApplicationRecord
  enum :asset_type, {
    cash: 1,        # 現金
    deposit: 2,     # 預貯金（銀行・信用金庫・郵貯など）
    e_money: 3,     # 電子マネー
    securities: 4,  # 証券口座の預り金（値動きしない）
    investment: 5,  # 投資（iDeCo・積立 NISA・株式など。値動きする）
    receivable: 6,  # 立替金（立て替えた分。相手ごとに作り、返してもらったら精算する）
    point: 7        # ポイント（お店・サービスのポイント。1 ポイント = 1 円で持つ）
  }

  # 種別「投資」の口座の区分。株式は株数で管理し（M18）、投資信託・年金は購入金額だけで管理する（M22）。
  # 種別「投資」以外の口座は nil
  enum :investment_kind, { stock: 1, fund: 2 }, prefix: true

  # 取り置き額（M47）を持てる種別。次の給料日まで使えるお金（M41）に入る種別と同じ
  RESERVABLE_TYPES = %w[cash deposit e_money].freeze

  has_many :credit_cards
  belongs_to :user
end
