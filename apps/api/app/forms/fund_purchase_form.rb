# app/forms/fund_purchase_form.rb

# 積立の登録（POST /fund-purchases）のリクエストを検証する。
# 出す元の口座から、投資信託・年金の口座（ファンド）ごとの購入金額を、まとめて振替にする。
class FundPurchaseForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  # DB 関数の金額・ID（INT）に収まる上限
  MAX_INT = 2_147_483_647
  MAX_PURCHASES = 30

  attribute :journal_date, :date
  attribute :from_account_id
  # [{ account_id:, amount: }]。金額が 0 のファンドは画面で外して送る
  attribute :purchases, default: -> { [] }

  validates :journal_date, presence: true
  validate :validate_from_account_id
  validate :validate_purchases

  # @return [Array<Hash>] [{ account_id:, amount: }]
  def purchase_list
    purchases.map { |purchase| { account_id: purchase[:account_id], amount: purchase[:amount] } }
  end

  private

  def positive_int?(value)
    value.is_a?(Integer) && value.between?(1, MAX_INT)
  end

  def validate_from_account_id
    errors.add(:from_account_id, "must be a positive integer") unless positive_int?(from_account_id)
  end

  def validate_purchases
    list = purchases
    valid = list.is_a?(Array) && list.size.between?(1, MAX_PURCHASES) &&
            list.all? { |p| p.is_a?(Hash) && positive_int?(p[:account_id]) && positive_int?(p[:amount]) }
    return errors.add(:purchases, "must be 1 to #{MAX_PURCHASES} items of a fund account id and an amount (1 or more)") unless valid

    errors.add(:purchases, "must not repeat the same fund account") if list.map { |p| p[:account_id] }.uniq.size != list.size
  end
end
