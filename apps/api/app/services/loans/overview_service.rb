# frozen_string_literal: true

module Loans
  # ローン（M54）ごとの、設定・残りの元金・登録した返済・これからの予定
  class OverviewService
    def initialize(repository: Repository.new, dates: Revolvings::Repository.new)
      @repository = repository
      # 毎月の支払日（月に無い日は月末、休日は翌営業日）の計算は、リボ（M50）と同じものを使う
      @dates = dates
    end

    def call(user:, today: Date.current)
      loans = user.loans.includes(:liability_account, :bank_account, :interest_expense_account, :loan_terms, opening_journal: :credits)
                  .order(:id)

      { today: today, loans: loans.map { |loan| overview(loan, today) } }
    end

    # まだ登録していない返済の予定（M55。通帳・残高不足の警告・使えるお金に入れる）
    #
    # @param bank_account_id [Integer, nil] 指定すると、その口座から返すローンだけ
    # @return [Array<Hash>] ローンの順、その中は回の順。schedule の行に loan_id と name を足したもの
    def planned_payments(user:, today:, bank_account_id: nil)
      loans = user.loans.includes(:liability_account, :loan_terms, opening_journal: :credits).order(:id)
      loans = loans.where(bank_account_id: bank_account_id) if bank_account_id

      loans.flat_map do |loan|
        result = schedule_of(loan, @repository.payments(loan: loan))
        schedule_rows(loan, result.rows, today).map { |row| row.merge(loan_id: loan.id, name: loan.liability_account.name) }
      end
    end

    private

    def schedule_of(loan, payments)
      balance = principal_of(loan) - payments.sum(&:principal)
      Schedule.new(balance: balance, months: unregistered_months(loan, payments), terms: terms(loan)).call
    end

    # 登録したときの残りの元金
    def principal_of(loan)
      loan.opening_journal.credits.sum { |credit| credit.amount.to_i }
    end

    def overview(loan, today)
      payments = @repository.payments(loan: loan)
      principal = principal_of(loan)
      balance = principal - payments.sum(&:principal)
      result = schedule_of(loan, payments)
      rows = schedule_rows(loan, result.rows, today)

      {
        id: loan.id,
        account_id: loan.liability_account_id,
        name: loan.liability_account.name,
        bank_account: { id: loan.bank_account_id, name: loan.bank_account.name },
        interest_expense_account: { id: loan.interest_expense_account_id, name: loan.interest_expense_account.name },
        payment_day: loan.payment_day,
        first_payment_month: month_text(loan.first_payment_month),
        payment_count: loan.payment_count,
        # 登録したときの残りの元金と、その日付
        principal: principal,
        opening_date: loan.opening_journal.journal_dt,
        terms: loan.loan_terms.map { |term| term_json(term, result.monthly_amounts) },
        balance: balance,
        paid_principal_total: payments.sum(&:principal),
        paid_interest_total: payments.sum(&:interest),
        payments: payments.reverse.map { |payment| payment.to_h.merge(payment_month: month_text(payment.payment_month)) },
        next: rows.first,
        # 今日までの日付で、まだ登録していない回の数
        overdue_count: rows.count { |row| row[:overdue] },
        remaining_count: rows.size,
        remaining_interest_total: rows.sum { |row| row[:interest] },
        remaining_payment_total: rows.sum { |row| row[:payment] },
        payoff_date: balance.zero? || rows.empty? ? nil : rows.last[:payment_date],
        # 固定金利の期間の終わりと、その時点の残り。その後の回は、今の条件のままの見込み（schedule の estimated）
        fixed_rate_end: fixed_rate_end_json(result.fixed_rate_end),
        # 払う額が利息以下で、元金が減らない回がある
        interest_exceeds_payment: result.interest_exceeds_payment,
        # 最後の回の額が、ふだんより大きい
        large_final_payment: result.large_final_payment,
        schedule: rows
      }
    end

    def unregistered_months(loan, payments)
      registered = payments.map(&:payment_month).to_set
      (0...loan.payment_count).map { |i| loan.first_payment_month >> i }.reject { |month| registered.include?(month) }
    end

    def terms(loan)
      loan.loan_terms.map do |term|
        Schedule::Term.new(start_month: term.start_month, annual_rate: term.annual_rate, interest_only: term.interest_only?,
                           monthly_amount: term.monthly_amount, bonus_months: term.bonus_months, bonus_amount: term.bonus_amount,
                           rate_fixed_until: term.rate_fixed_until)
      end
    end

    def schedule_rows(loan, rows, today)
      return [] if rows.empty?

      dates = @dates.payment_dates(payment_day: loan.payment_day, from_month: loan.first_payment_month, months: loan.payment_count)

      rows.map do |row|
        index = ((row.payment_month.year - loan.first_payment_month.year) * 12) +
                row.payment_month.month - loan.first_payment_month.month
        date = dates[index]
        row.to_h.merge(payment_month: month_text(row.payment_month), payment_date: date, overdue: date <= today)
      end
    end

    def term_json(term, monthly_amounts)
      {
        start_month: month_text(term.start_month),
        annual_rate: term.annual_rate.to_f,
        # この金利で払う最後の月。null は決まっていない
        rate_fixed_until: term.rate_fixed_until && month_text(term.rate_fixed_until),
        repayment_type: term.repayment_type,
        # 入れた毎月の額。null は計算する
        monthly_amount: term.monthly_amount,
        # 予定に使う毎月の額。利息だけの条件と、もう使わない条件は null
        used_monthly_amount: monthly_amounts[term.start_month],
        bonus_months: term.bonus_months.sort,
        bonus_amount: term.bonus_amount
      }
    end

    def fixed_rate_end_json(fixed_rate_end)
      fixed_rate_end && fixed_rate_end.to_h.merge(month: month_text(fixed_rate_end.month))
    end

    def month_text(date)
      date.strftime("%Y-%m")
    end
  end
end
