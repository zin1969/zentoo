# app/forms/pay_later_service_form.rb

# 請求書で払う後払いのサービス（M52）の追加・変更（POST /pay-later-services、PUT /pay-later-services/:id）のリクエストを検証する。
class PayLaterServiceForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  MAX_NAME_LENGTH = 50
  BILLING_TYPES = %w[monthly per_purchase].freeze
  MAX_DUE_DAYS = 365

  attribute :name, :string
  # "monthly"（月ごとにまとめて請求）か "per_purchase"（買うごとに請求）
  attribute :billing_type
  # monthly: 締め日と期日（1〜31。月に無い日は月末）
  attribute :cutoff_day
  attribute :due_day
  # per_purchase: 買った日から期日までの日数の目安（0〜365）
  attribute :due_days

  validates :name, presence: true, length: { maximum: MAX_NAME_LENGTH }
  validate :validate_billing

  def name=(value)
    super(value.is_a?(String) ? value.strip : value)
  end

  # 設定の列。使わない列は nil
  def setting_attributes
    if billing_type == "monthly"
      { billing_type: billing_type, cutoff_day: cutoff_day, due_day: due_day, due_days: nil }
    else
      { billing_type: billing_type, cutoff_day: nil, due_day: nil, due_days: due_days }
    end
  end

  private

  def validate_billing
    unless BILLING_TYPES.include?(billing_type)
      errors.add(:billing_type, "must be one of #{BILLING_TYPES.join(', ')}")
      return
    end

    if billing_type == "monthly"
      { cutoff_day: cutoff_day, due_day: due_day }.each do |attribute, value|
        errors.add(attribute, "must be an integer between 1 and 31") unless value.is_a?(Integer) && value.between?(1, 31)
      end
    elsif !(due_days.is_a?(Integer) && due_days.between?(0, MAX_DUE_DAYS))
      errors.add(:due_days, "must be an integer between 0 and #{MAX_DUE_DAYS}")
    end
  end
end
