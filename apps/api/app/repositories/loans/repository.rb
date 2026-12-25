# frozen_string_literal: true

module Loans
  # ローン（M54）の DB 関数と、予定の計算に使うデータ
  class Repository
    class LoanNotFound < StandardError; end
    class LiabilityAccountNotFound < StandardError; end
    class InvalidPayment < StandardError; end
    class PaymentExceedsBalance < StandardError; end
    class PaymentAlreadyRegistered < StandardError; end
    class PaymentMonthOutOfRange < StandardError; end

    ELEMENT_LIABILITIES = 2
    ELEMENT_EXPENSES = 5

    # 登録した返済
    Payment = Struct.new(:journal_id, :payment_month, :payment_date, :principal, :interest, keyword_init: true)

    def initialize(base: ActiveRecord::Base)
      @base = base
      @connection = base.connection
    end

    # @return [Integer] 開始残高の仕訳の ID
    def create_opening_journal!(journal_date:, liability_account_id:, amount:, user_id:)
      call_function(
        "SELECT create_loan_opening_journal(?::DATE, ?, ?, ?)", journal_date, liability_account_id, amount, user_id
      )
    end

    # @return [Integer] 返済の仕訳の ID
    def create_payment!(loan_id:, payment_month:, payment_date:, principal:, interest:, user_id:)
      call_function(
        "SELECT create_loan_payment_journal(?, ?::DATE, ?::DATE, ?, ?, ?)",
        loan_id, payment_month, payment_date, principal, interest, user_id
      )
    end

    # @return [Array<Payment>] 回の順
    def payments(loan:)
      sql = @base.sanitize_sql_array([ <<~SQL, ELEMENT_LIABILITIES, loan.liability_account_id, ELEMENT_EXPENSES, loan.id ])
        SELECT lp.journal_id,
               lp.payment_month,
               j.journal_dt AS payment_date,
               COALESCE(SUM(d.amount) FILTER (WHERE d.element_type = ? AND d.account_id = ?), 0) AS principal,
               COALESCE(SUM(d.amount) FILTER (WHERE d.element_type = ?), 0) AS interest
          FROM loan_payments lp
          JOIN journals j ON j.id = lp.journal_id
          LEFT JOIN debits d ON d.journal_id = j.id
         WHERE lp.loan_id = ?
         GROUP BY lp.id, j.journal_dt
         ORDER BY lp.payment_month
      SQL

      @connection.select_all(sql).to_a.map do |row|
        Payment.new(journal_id: row["journal_id"].to_i, payment_month: to_date(row["payment_month"]),
                    payment_date: to_date(row["payment_date"]), principal: row["principal"].to_i, interest: row["interest"].to_i)
      end
    end

    private

    def call_function(sql, *args)
      @connection.select_value(@base.sanitize_sql_array([ sql, *args ]))
    rescue ActiveRecord::StatementInvalid => e
      raise map_exception(e)
    end

    def to_date(value)
      value.is_a?(Date) ? value : Date.parse(value.to_s)
    end

    def map_exception(error)
      case error.cause&.message
      when /loan not found/ then LoanNotFound.new
      when /liability_account not found/ then LiabilityAccountNotFound.new
      when /invalid loan payment/ then InvalidPayment.new
      when /loan payment exceeds balance/ then PaymentExceedsBalance.new
      when /loan payment already registered/ then PaymentAlreadyRegistered.new
      when /loan payment month out of range/ then PaymentMonthOutOfRange.new
      else error
      end
    end
  end
end
