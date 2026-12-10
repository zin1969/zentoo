# app/forms/asset_account_form.rb

# 口座の追加・変更（POST /asset-accounts、PUT /asset-accounts/:id）のリクエストを検証する。
# asset_type は、口座の一覧の payment_method_type と同じ数値
# （1: 現金、2: 預金、3: 電子マネー、4: 証券口座、5: 投資、6: 立替金、7: ポイント）で受け取る。
# 種別「投資」の口座は、区分 investment_kind（1: 株式、2: 投資信託・年金）も受け取る。それ以外の種別では無視する。
# 取り置き額 reserved_amount（M47。0 以上の円）は、現金・預金・電子マネーだけが持つ。それ以外の種別では 0 にする。
# 省略すると、追加では 0、変更では今の額のまま。
class AssetAccountForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  MAX_NAME_LENGTH = 50
  # 取り置き額の上限（DB の integer に収まる範囲）
  MAX_RESERVED_AMOUNT = 2_000_000_000

  attribute :name, :string
  attribute :asset_type
  attribute :investment_kind
  attribute :reserved_amount

  validates :name, presence: true, length: { maximum: MAX_NAME_LENGTH }
  validate :validate_asset_type
  validate :validate_investment_kind
  validate :validate_reserved_amount

  def name=(value)
    super(value.is_a?(String) ? value.strip : value)
  end

  # @return [String] AssetAccount.asset_types のキー
  def asset_type_key
    AssetAccount.asset_types.key(asset_type)
  end

  # @return [String, nil] AssetAccount.investment_kinds のキー。種別「投資」以外は nil
  def investment_kind_key
    investment? ? AssetAccount.investment_kinds.key(investment_kind) : nil
  end

  # @return [Integer, nil] 保存する取り置き額。省略したときは nil（変更では今の額のまま）
  def reserved_amount_value
    return 0 unless AssetAccount::RESERVABLE_TYPES.include?(asset_type_key)

    reserved_amount
  end

  private

  def validate_reserved_amount
    return if reserved_amount.nil?
    return if reserved_amount.is_a?(Integer) && reserved_amount.between?(0, MAX_RESERVED_AMOUNT)

    errors.add(:reserved_amount, "must be an integer between 0 and #{MAX_RESERVED_AMOUNT}")
  end

  def investment?
    asset_type_key == "investment"
  end

  def validate_investment_kind
    return unless investment?
    return if investment_kind.is_a?(Integer) && AssetAccount.investment_kinds.key(investment_kind)

    errors.add(:investment_kind, "must be 1 (stock) or 2 (fund) for an investment account")
  end

  def validate_asset_type
    return if asset_type.is_a?(Integer) && asset_type_key

    errors.add(:asset_type, "must be 1 (cash), 2 (deposit), 3 (e_money), 4 (securities), 5 (investment), 6 (receivable) or 7 (point)")
  end
end
