# app/forms/card_set_aside_form.rb

# カードの取り分けの登録（POST /card-set-asides）のリクエストを検証する。
class CardSetAsideForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  # DB 関数の金額・ID（INT）に収まる上限
  MAX_INT = 2_147_483_647

  # どの週の分か（週の中の日付。月曜に直す）
  attribute :week_date, :date
  # 預入の日付
  attribute :journal_date, :date
  attribute :from_account_id
  attribute :to_account_id
  attribute :amount

  validates :week_date, :journal_date, presence: true
  validate :validate_integers

  def week_start
    week_date.beginning_of_week(:monday)
  end

  private

  def validate_integers
    { from_account_id: from_account_id, to_account_id: to_account_id, amount: amount }.each do |attribute, value|
      next if value.is_a?(Integer) && value.between?(1, MAX_INT)

      errors.add(attribute, "must be an integer between 1 and #{MAX_INT}")
    end
  end
end
