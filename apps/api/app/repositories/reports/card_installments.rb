# frozen_string_literal: true

module Reports
  # カードの分割払い（M49）の集計。分割払いの引き落とし仕訳は direct_debit_journals に何回目か・何回払いかを持つ
  class CardInstallments
    ELEMENT_LIABILITIES = 2
    ELEMENT_EXPENSES = 5

    Row = Struct.new(
      :original_journal_id, :journal_date, :store_name, :item_names, :card_id, :card_name,
      :installment_count, :principal, :fee, :paid_count, :remaining_principal, :remaining_fee,
      :next_payment_date, :last_payment_date,
      keyword_init: true
    )

    def initialize(base: ActiveRecord::Base)
      @base = base
      @connection = base.connection
    end

    # 引き落としが残っている（today より後の回がある）分割払いの、お買い物ごとの元金・手数料と残り。
    # today までの日付の回は払い済みとする。次の引き落とし日の順
    #
    # @return [Array<Row>]
    def unfinished(user_id:, today:)
      sql = @base.sanitize_sql_array([ <<~SQL, today, today, today, today, ELEMENT_EXPENSES, ELEMENT_LIABILITIES, user_id, today ])
        SELECT ddj.original_id AS original_journal_id,
               oj.journal_dt AS journal_date,
               oj.store_name,
               MIN(dd.item_name) AS item_names,
               dd.account_id AS card_id,
               la.name AS card_name,
               MAX(ddj.installment_count) AS installment_count,
               SUM(dd.amount) AS principal,
               SUM(COALESCE(fee.amount, 0)) AS fee,
               COUNT(*) FILTER (WHERE dj.journal_dt <= ?::DATE) AS paid_count,
               COALESCE(SUM(dd.amount) FILTER (WHERE dj.journal_dt > ?::DATE), 0) AS remaining_principal,
               COALESCE(SUM(COALESCE(fee.amount, 0)) FILTER (WHERE dj.journal_dt > ?::DATE), 0) AS remaining_fee,
               MIN(dj.journal_dt) FILTER (WHERE dj.journal_dt > ?::DATE) AS next_payment_date,
               MAX(dj.journal_dt) AS last_payment_date
          FROM direct_debit_journals ddj
          JOIN journals dj ON dj.id = ddj.direct_debit_id
          JOIN journals oj ON oj.id = ddj.original_id
          JOIN debits dd ON dd.journal_id = dj.id
          JOIN liability_accounts la ON la.id = dd.account_id
          LEFT JOIN LATERAL (
            SELECT SUM(f.amount) AS amount
              FROM debits f
             WHERE f.journal_id = dj.id
               AND f.element_type = ?
          ) fee ON TRUE
         WHERE dd.element_type = ?
           AND ddj.user_id = ?
           AND ddj.installment_count IS NOT NULL
         GROUP BY ddj.original_id, oj.journal_dt, oj.store_name, dd.account_id, la.name
        HAVING COUNT(*) FILTER (WHERE dj.journal_dt > ?::DATE) > 0
         ORDER BY next_payment_date, ddj.original_id, dd.account_id
      SQL

      @connection.select_all(sql).to_a.map do |row|
        Row.new(**row.symbolize_keys).tap do |r|
          %i[installment_count principal fee paid_count remaining_principal remaining_fee].each do |key|
            r[key] = r[key].to_i
          end
        end
      end
    end

    # カードごとの、after より後の日付の分割払いの引き落としの元金の合計（使えるお金で引かない分）
    #
    # @return [Hash{Integer => Integer}] カード（負債科目）の ID => 元金の合計
    def later_principal_by_card(user_id:, after:)
      sql = @base.sanitize_sql_array([ <<~SQL, ELEMENT_LIABILITIES, user_id, after ])
        SELECT dd.account_id, SUM(dd.amount) AS amount
          FROM direct_debit_journals ddj
          JOIN journals dj ON dj.id = ddj.direct_debit_id
          JOIN debits dd ON dd.journal_id = dj.id
         WHERE dd.element_type = ?
           AND ddj.user_id = ?
           AND ddj.installment_count IS NOT NULL
           AND dj.journal_dt > ?::DATE
         GROUP BY dd.account_id
      SQL

      @connection.select_rows(sql).to_h { |account_id, amount| [ account_id.to_i, amount.to_i ] }
    end
  end
end
