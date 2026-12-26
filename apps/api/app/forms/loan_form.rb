# app/forms/loan_form.rb

# ローン（M54）の追加・変更（POST /loans、PUT /loans/:id）のリクエストを検証する。
class LoanForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  MAX_NAME_LENGTH = 50
  # DB の INT に収まる上限
  MAX_AMOUNT = 2_147_483_647
  MAX_PAYMENT_COUNT = 600
  MAX_TERMS = 100
  REPAYMENT_TYPES = %w[level_payment interest_only].freeze
  MONTH_FORMAT = /\A\d{4}-(0[1-9]|1[0-2])\z/
  DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

  attribute :name, :string
  attribute :bank_account_id
  attribute :interest_expense_account_id
  # 返済日（1〜31。月に無い日は月末、休日は翌営業日）
  attribute :payment_day
  # 次の返済の月（YYYY-MM）と、そこから完済までの残りの回数（固定金利の期間の回数ではない）。
  # 空なら、毎月の額で払い終わるまでの回数を計算して入れる
  attribute :first_payment_month
  attribute :payment_count
  # 今の残りの元金と、その日付（YYYY-MM-DD）
  attribute :principal
  attribute :opening_date
  # 返済条件: [{ start_month, annual_rate, repayment_type, monthly_amount, bonus_months, bonus_amount,
  #             rate_fixed_until }]
  attribute :terms

  validates :name, presence: true, length: { maximum: MAX_NAME_LENGTH }
  validate :validate_settings
  validate :validate_terms
  validate :fill_payment_count, if: -> { payment_count.nil? }

  def name=(value)
    super(value.is_a?(String) ? value.strip : value)
  end

  def first_month
    parse_month(first_payment_month)
  end

  def opening_on
    opening_date.is_a?(String) && opening_date.match?(DATE_FORMAT) ? Date.iso8601(opening_date) : nil
  rescue Date::Error
    nil
  end

  # 返済条件の行（適用開始の月の順）。利息だけの条件では、毎月の額とボーナスを使わない
  def term_attributes
    rows = terms.map do |term|
      level = term["repayment_type"] == "level_payment"
      bonus_amount = level ? term["bonus_amount"].to_i : 0

      {
        start_month: parse_month(term["start_month"]),
        annual_rate: BigDecimal(term["annual_rate"].to_s),
        rate_fixed_until: parse_month(term["rate_fixed_until"]),
        repayment_type: term["repayment_type"],
        monthly_amount: level ? term["monthly_amount"] : nil,
        bonus_months: bonus_amount.positive? ? term["bonus_months"].sort : [],
        bonus_amount: bonus_amount
      }
    end

    rows.sort_by { |row| row[:start_month] }
  end

  private

  def parse_month(value)
    value.is_a?(String) && value.match?(MONTH_FORMAT) ? Date.iso8601("#{value}-01") : nil
  end

  def integer_in?(value, range)
    value.is_a?(Integer) && range.cover?(value)
  end

  def validate_settings
    {
      bank_account_id: 1..MAX_AMOUNT, interest_expense_account_id: 1..MAX_AMOUNT, payment_day: 1..31,
      payment_count: 1..MAX_PAYMENT_COUNT, principal: 1..MAX_AMOUNT
    }.each do |attribute, range|
      next if attribute == :payment_count && payment_count.nil?
      next if integer_in?(public_send(attribute), range)

      errors.add(attribute, "must be an integer between #{range.begin} and #{range.end}")
    end

    errors.add(:first_payment_month, "must be a month (YYYY-MM)") unless first_month
    errors.add(:opening_date, "must be a date (YYYY-MM-DD)") unless opening_on
  end

  # 毎月の額が空の条件は、回数が無いと額を計算できない。払い終わらない条件（利息だけ・額が足りない）でも回数は決まらない
  def fill_payment_count
    return if errors.any?

    count = payoff_count
    return self.payment_count = count if count

    errors.add(:payment_count, "is required because it cannot be calculated from the terms")
  end

  def payoff_count
    schedule_terms = term_attributes.map do |term|
      Loans::Schedule::Term.new(**term.except(:repayment_type), interest_only: term[:repayment_type] == "interest_only")
    end
    return nil if schedule_terms.any? { |term| !term.interest_only && term.monthly_amount.nil? }

    months = (0...MAX_PAYMENT_COUNT).map { |i| first_month >> i }
    result = Loans::Schedule.new(balance: principal, months: months, terms: schedule_terms).call
    return nil if result.large_final_payment

    months.index(result.rows.last.payment_month) + 1
  end

  def validate_terms
    unless terms.is_a?(Array) && terms.size.between?(1, MAX_TERMS) && terms.all?(Hash)
      return errors.add(:terms, "must be a list of 1 to #{MAX_TERMS} terms")
    end

    before = errors.count
    terms.each { |term| validate_term(term) }
    return if errors.count > before

    months = terms.map { |term| parse_month(term["start_month"]) }
    errors.add(:terms, "must not have the same start month") if months.uniq.size != months.size
    errors.add(:terms, "must cover the first payment month") if first_month && months.min > first_month
  end

  def validate_term(term)
    errors.add(:terms, "start month must be a month (YYYY-MM)") unless parse_month(term["start_month"])
    rate = term["annual_rate"]
    errors.add(:terms, "annual rate must be a number between 0 and 100") unless rate.is_a?(Numeric) && rate.between?(0, 100)
    validate_rate_fixed_until(term)
    unless REPAYMENT_TYPES.include?(term["repayment_type"])
      return errors.add(:terms, "repayment type must be one of #{REPAYMENT_TYPES.join(', ')}")
    end
    return if term["repayment_type"] == "interest_only"

    amount = term["monthly_amount"]
    errors.add(:terms, "monthly amount must be null or a positive integer") unless amount.nil? || integer_in?(amount, 1..MAX_AMOUNT)
    validate_bonus(term)
  end

  # 固定金利の期間の終わり。空なら決まっていない
  def validate_rate_fixed_until(term)
    value = term["rate_fixed_until"]
    return if value.nil?

    until_month = parse_month(value)
    return errors.add(:terms, "rate fixed until must be null or a month (YYYY-MM)") unless until_month

    start_month = parse_month(term["start_month"])
    errors.add(:terms, "rate fixed until must be on or after the start month") if start_month && until_month < start_month
  end

  # 加算額が 0（か省略）ならボーナス払いなし
  def validate_bonus(term)
    amount = term["bonus_amount"]
    return errors.add(:terms, "bonus amount must be an integer of 0 or more") unless amount.nil? || integer_in?(amount, 0..MAX_AMOUNT)
    return if amount.to_i.zero?

    months = term["bonus_months"]
    return if months.is_a?(Array) && months.any? && months.uniq.size == months.size && months.all? { |m| integer_in?(m, 1..12) }

    errors.add(:terms, "bonus months must be a list of different months (1 to 12)")
  end
end
