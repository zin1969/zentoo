# app/forms/credit_card_form.rb

# クレジットカードの追加・変更（POST /credit-cards、PUT /credit-cards/:id）のリクエストを検証する。
class CreditCardForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  MAX_NAME_LENGTH = 50

  attribute :name, :string
  attribute :cutoff_day
  attribute :payment_day
  attribute :bank_account_id
  # 引き落とし先のカード（M53。キャリア決済など）。bank_account_id とどちらか 1 つ
  attribute :payment_card_id
  # リボ払い（M50）の設定。revolving_method は "principal_fixed"（元金定額）か "total_fixed"（元利定額）か null（設定なし）。
  # 本文に revolving_method が無ければ、リボの設定は変えない（revolving_given? が false）
  attribute :revolving_method
  attribute :revolving_monthly_amount
  attribute :revolving_annual_rate
  attribute :revolving_given, :boolean, default: false

  REVOLVING_METHODS = %w[principal_fixed total_fixed].freeze
  MAX_REVOLVING_AMOUNT = 2_147_483_647
  MAX_REVOLVING_RATE = 100

  validates :name, presence: true, length: { maximum: MAX_NAME_LENGTH }
  validate :validate_days
  validate :validate_bank_account_id
  validate :validate_revolving

  def revolving_given?
    revolving_given
  end

  # リボの設定。設定なしは nil。年率は小数 2 桁までの BigDecimal
  def revolving
    return nil if revolving_method.nil?

    {
      revolving_method: revolving_method,
      revolving_monthly_amount: revolving_monthly_amount,
      revolving_annual_rate: BigDecimal(revolving_annual_rate.to_s)
    }
  end

  def name=(value)
    super(value.is_a?(String) ? value.strip : value)
  end

  private

  # 月に無い日（31 日締めの 2 月など）は、DB 関数が月末に丸める
  def validate_days
    { cutoff_day: cutoff_day, payment_day: payment_day }.each do |attribute, value|
      next if value.is_a?(Integer) && value.between?(1, 31)

      errors.add(attribute, "must be an integer between 1 and 31")
    end
  end

  def validate_revolving
    return if revolving_method.nil?

    unless REVOLVING_METHODS.include?(revolving_method)
      errors.add(:revolving_method, "must be one of #{REVOLVING_METHODS.join(', ')} or null")
      return
    end

    unless revolving_monthly_amount.is_a?(Integer) && revolving_monthly_amount.between?(1, MAX_REVOLVING_AMOUNT)
      errors.add(:revolving_monthly_amount, "must be an integer between 1 and #{MAX_REVOLVING_AMOUNT}")
    end

    rate = revolving_annual_rate
    return if rate.is_a?(Numeric) && rate.between?(0, MAX_REVOLVING_RATE) &&
              (BigDecimal(rate.to_s) * 100).frac.zero?

    errors.add(:revolving_annual_rate, "must be a number between 0 and #{MAX_REVOLVING_RATE} with up to 2 decimal places")
  end

  # 引き落とし先は、預金口座かカードのどちらか 1 つ。カードが引き落とし先なら、リボの設定は持たない
  def validate_bank_account_id
    ids = { bank_account_id: bank_account_id, payment_card_id: payment_card_id }.compact
    unless ids.size == 1
      errors.add(:base, "Either bank account id or payment card id must be given")
      return
    end

    attribute, value = ids.first
    errors.add(attribute, "must be a positive integer") unless value.is_a?(Integer) && value.positive?
    errors.add(:revolving_method, "must be null for a card paid by card") if payment_card_id && revolving_method
  end
end
