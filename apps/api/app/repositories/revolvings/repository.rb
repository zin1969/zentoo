# frozen_string_literal: true

module Revolvings
  # カードのリボ払い（M50）の DB 関数と、予定の計算に使うデータ
  class Repository
    class JournalNotFound < StandardError; end
    class CardPaymentRequired < StandardError; end
    class RevolvingNotSet < StandardError; end
    class DirectDebitAlreadyPaid < StandardError; end
    class RevolvingPaymentAlreadyRegistered < StandardError; end
    class LiabilityAccountNotFound < StandardError; end
    class OpeningRevolvingAlreadyExists < StandardError; end
    class InvalidPayment < StandardError; end
    class PaymentExceedsBalance < StandardError; end
    class FeeAccountNotFound < StandardError; end
    class CreditCardSettingNotFound < StandardError; end

    ELEMENT_LIABILITIES = 2
    ELEMENT_EXPENSES = 5

    # リボにした分（開始残高も）。eligible_date はその分が初めて引き落としに入る日（締め日・支払日から）
    Piece = Struct.new(:journal_date, :amount, :eligible_date, keyword_init: true)
    # 登録した毎月の引き落とし
    Payment = Struct.new(:payment_date, :principal, :interest, keyword_init: true)

    def initialize(base: ActiveRecord::Base)
      @base = base
      @connection = base.connection
    end

    # あとからリボにする（revolving = true）か、1 回払いに戻す（false）
    def set_journal_revolving!(journal_id:, revolving:, today:, user_id:)
      call_function("SELECT set_journal_revolving(?, ?, ?::DATE, ?)", journal_id, revolving, today, user_id)
    end

    def create_opening_balance!(journal_date:, liability_account_id:, amount:, user_id:)
      call_function(
        "SELECT create_opening_revolving_balance_journal(?::DATE, ?, ?, ?)",
        journal_date, liability_account_id, amount, user_id
      )
    end

    def create_payment!(liability_account_id:, payment_date:, principal:, interest:, user_id:)
      call_function(
        "SELECT create_revolving_payment_journal(?, ?::DATE, ?, ?, ?)",
        liability_account_id, payment_date, principal, interest, user_id
      )
    end

    # @return [Array<Piece>] 買った日の順
    def pieces(user_id:, card:)
      sql = @base.sanitize_sql_array([ <<~SQL, card.cutoff_day, card.payment_day, user_id, card.liability_account_id, ELEMENT_LIABILITIES ])
        SELECT j.journal_dt AS journal_date,
               c.amount,
               get_payment_date(?, ?, j.journal_dt) AS eligible_date
          FROM credits c
          JOIN journals j ON j.id = c.journal_id
         WHERE c.user_id = ?
           AND c.account_id = ?
           AND c.element_type = ?
           AND c.revolving
         ORDER BY j.journal_dt, c.id
      SQL

      @connection.select_all(sql).to_a.map do |row|
        Piece.new(journal_date: to_date(row["journal_date"]), amount: row["amount"].to_i,
                  eligible_date: to_date(row["eligible_date"]))
      end
    end

    # @return [Array<Payment>] 引き落とし日の順
    def payments(user_id:, card_id:)
      sql = @base.sanitize_sql_array([ <<~SQL, ELEMENT_LIABILITIES, card_id, ELEMENT_EXPENSES, user_id, card_id ])
        SELECT j.journal_dt AS payment_date,
               COALESCE(SUM(d.amount) FILTER (WHERE d.element_type = ? AND d.account_id = ?), 0) AS principal,
               COALESCE(SUM(d.amount) FILTER (WHERE d.element_type = ?), 0) AS interest
          FROM revolving_payments rp
          JOIN journals j ON j.id = rp.journal_id
          LEFT JOIN debits d ON d.journal_id = j.id
         WHERE rp.user_id = ?
           AND rp.liability_account_id = ?
         GROUP BY rp.id, j.journal_dt
         ORDER BY j.journal_dt, rp.id
      SQL

      @connection.select_all(sql).to_a.map do |row|
        Payment.new(payment_date: to_date(row["payment_date"]), principal: row["principal"].to_i,
                    interest: row["interest"].to_i)
      end
    end

    # from_month の月から months か月分の、毎月の支払日（月に無い日は末日、休日は次の営業日）
    #
    # @return [Array<Date>]
    def payment_dates(payment_day:, from_month:, months:)
      sql = @base.sanitize_sql_array([ <<~SQL, payment_day, from_month.beginning_of_month, from_month.beginning_of_month, months - 1 ])
        SELECT get_next_business_day(
                 LEAST(
                   m.month::DATE + (?::INT - 1),
                   (m.month::DATE + INTERVAL '1 month' - INTERVAL '1 day')::DATE
                 )
               ) AS payment_date
          FROM generate_series(?::DATE, ?::DATE + (? * INTERVAL '1 month'), INTERVAL '1 month') AS m(month)
         ORDER BY m.month
      SQL

      @connection.select_values(sql).map { |value| to_date(value) }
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
      when /journal not found/ then JournalNotFound.new
      when /journal must have one card payment|opening balance cannot change revolving|installments cannot be revolving/
        CardPaymentRequired.new
      when /revolving not set for card/ then RevolvingNotSet.new
      when /direct debit already paid/ then DirectDebitAlreadyPaid.new
      when /revolving payment already registered/ then RevolvingPaymentAlreadyRegistered.new
      when /opening revolving balance already exists/ then OpeningRevolvingAlreadyExists.new
      when /liability_account not found/ then LiabilityAccountNotFound.new
      when /invalid revolving payment/ then InvalidPayment.new
      when /revolving payment exceeds balance/ then PaymentExceedsBalance.new
      when /revolving fee expense account not found/ then FeeAccountNotFound.new
      when /credit_card setting not found/ then CreditCardSettingNotFound.new
      else error
      end
    end
  end
end
