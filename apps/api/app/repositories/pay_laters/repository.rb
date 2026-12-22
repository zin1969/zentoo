# frozen_string_literal: true

module PayLaters
  # 請求書で払う後払い（M52）の、後払いの貸方（お買い物ごと）と、払った登録
  class Repository
    class BillNotFound < StandardError; end
    class AssetAccountNotFound < StandardError; end
    class FeeAccountNotFound < StandardError; end
    class InvalidFee < StandardError; end

    ELEMENT_LIABILITIES = 2
    ELEMENT_EXPENSES = 5
    PAYMENT_METHOD_PAY_LATER = 4
    FEE_ITEM_NAME = "後払いの手数料"
    LATE_FEE_ITEM_NAME = "後払いの延滞金"

    # 後払いの貸方 1 つ（お買い物 1 つの、そのサービスで払った額）
    Credit = Struct.new(
      :credit_id, :service_id, :service_name, :billing_type, :due_date, :amount, :paid_journal_id,
      :journal_id, :journal_date, :store_name,
      keyword_init: true
    )
    # 払った登録の仕訳
    Payment = Struct.new(:journal_id, :payment_date, :asset_account_name, :fee, :late_fee, keyword_init: true)

    def initialize(base: ActiveRecord::Base)
      @base = base
      @connection = base.connection
    end

    # @param paid [Boolean] false はまだ払っていないもの、true は払ったもの（payment_journal_ids の払った登録のもの）
    # @return [Array<Credit>] 期日・サービス・買った日の順
    def credits(user_id:, paid: false, payment_journal_ids: nil)
      return [] if paid && Array(payment_journal_ids).empty?

      query = <<~SQL
        SELECT c.id AS credit_id, la.id AS service_id, la.name AS service_name, s.billing_type,
               c.due_date, c.amount, c.pay_later_paid_journal_id AS paid_journal_id,
               j.id AS journal_id, j.journal_dt AS journal_date, j.store_name
          FROM credits c
          JOIN journals j ON j.id = c.journal_id
          JOIN liability_accounts la ON la.id = c.account_id
          LEFT JOIN pay_later_settings s ON s.liability_account_id = la.id
         WHERE c.user_id = ?
           AND c.element_type = ?
           AND c.payment_method_type = ?
           AND ((NOT ? AND c.pay_later_paid_journal_id IS NULL)
                OR (? AND c.pay_later_paid_journal_id = ANY(ARRAY[?]::BIGINT[])))
         ORDER BY c.due_date, la.id, j.journal_dt, c.id
      SQL
      sql = @base.sanitize_sql_array([
        query, user_id, ELEMENT_LIABILITIES, PAYMENT_METHOD_PAY_LATER, paid, paid, Array(payment_journal_ids)
      ])

      @connection.select_all(sql).to_a.map do |row|
        Credit.new(
          credit_id: row["credit_id"].to_i, service_id: row["service_id"].to_i, service_name: row["service_name"],
          billing_type: PayLaterSetting.billing_types.key(row["billing_type"]&.to_i),
          due_date: to_date(row["due_date"]), amount: row["amount"].to_i, paid_journal_id: row["paid_journal_id"]&.to_i,
          journal_id: row["journal_id"].to_i, journal_date: to_date(row["journal_date"]), store_name: row["store_name"]
        )
      end
    end

    # 払った登録の仕訳の新しいものから limit 件
    #
    # @return [Array<Payment>]
    def payments(user_id:, limit:)
      sql = @base.sanitize_sql_array([ <<~SQL, FEE_ITEM_NAME, LATE_FEE_ITEM_NAME, ELEMENT_EXPENSES, user_id, limit ])
        SELECT j.id AS journal_id, j.journal_dt AS payment_date,
               (SELECT aa.name FROM credits pc JOIN asset_accounts aa ON aa.id = pc.account_id
                 WHERE pc.journal_id = j.id AND pc.element_type = 1 LIMIT 1) AS asset_account_name,
               COALESCE(SUM(d.amount) FILTER (WHERE d.item_name = ?), 0) AS fee,
               COALESCE(SUM(d.amount) FILTER (WHERE d.item_name = ?), 0) AS late_fee
          FROM journals j
          LEFT JOIN debits d ON d.journal_id = j.id AND d.element_type = ?
         WHERE j.user_id = ?
           AND EXISTS (SELECT 1 FROM credits c WHERE c.pay_later_paid_journal_id = j.id)
         GROUP BY j.id
         ORDER BY j.journal_dt DESC, j.id DESC
         LIMIT ?
      SQL

      @connection.select_all(sql).to_a.map do |row|
        Payment.new(journal_id: row["journal_id"].to_i, payment_date: to_date(row["payment_date"]),
                    asset_account_name: row["asset_account_name"], fee: row["fee"].to_i, late_fee: row["late_fee"].to_i)
      end
    end

    def create_payment!(credit_ids:, payment_date:, asset_account_id:, fee:, late_fee:, user_id:)
      sql = @base.sanitize_sql_array([
        "SELECT create_pay_later_payment_journal(ARRAY[?]::BIGINT[], ?::DATE, ?, ?, ?, ?)",
        credit_ids, payment_date, asset_account_id, fee, late_fee, user_id
      ])
      @connection.select_value(sql)
    rescue ActiveRecord::StatementInvalid => e
      raise map_exception(e)
    end

    private

    def to_date(value)
      value.is_a?(Date) ? value : Date.parse(value.to_s)
    end

    def map_exception(error)
      case error.cause&.message
      when /pay later bill not found/ then BillNotFound.new
      when /pay later fee expense account not found/ then FeeAccountNotFound.new
      when /asset_account not found/ then AssetAccountNotFound.new
      when /invalid pay later fee/ then InvalidFee.new
      else error
      end
    end
  end
end
