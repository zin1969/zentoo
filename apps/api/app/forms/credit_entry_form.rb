# --- 貸方（credits）の1行分を管理するクラス ---
class CreditEntryForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  # 作成いただいたカスタム型をここで指定！
  attribute :element_type
  attribute :payment_method_type, :integer
  attribute :account_id, :integer
  attribute :amount
  # 分割払い（M49）の回数と手数料の合計（円）。省略したら 1 回払い・手数料 0。
  # 分割（2 回以上）にできるのはカード払い（負債・クレジットカード）だけ
  attribute :installment_count
  attribute :installment_fee

  MAX_INSTALLMENT_COUNT = 60
  PAYMENT_METHOD_CREDIT_CARD = 3

  validates :element_type, :account_id, :amount, presence: true
  validate :validate_types
  validate :validate_installment

  private

  def validate_installment
    count = installment_count.nil? ? 1 : installment_count
    fee = installment_fee.nil? ? 0 : installment_fee

    unless count.is_a?(Integer) && count.between?(1, MAX_INSTALLMENT_COUNT)
      errors.add(:installment_count, "must be an integer between 1 and #{MAX_INSTALLMENT_COUNT}")
      return
    end

    unless fee.is_a?(Integer) && fee >= 0
      errors.add(:installment_fee, "must be a non-negative integer")
      return
    end

    return if count == 1 && fee.zero?

    if count == 1
      errors.add(:installment_fee, "must be 0 for a single payment")
    elsif !(element_type.is_a?(ElementType) && element_type.to_i == ElementType::LIABILITIES &&
            payment_method_type == PAYMENT_METHOD_CREDIT_CARD)
      errors.add(:installment_count, "is only for credit card credits")
    end
  end

  def validate_types
    errors.add(:element_type, "must be an ElementType") unless element_type.is_a?(ElementType)
    errors.add(:amount, "must be an Amount") unless amount.is_a?(Amount)
  end
end
