# frozen_string_literal: true

module Reports
  # 日ごとの支出（M46）。数え方は使うペース（M42、SpendingPace）と同じ
  class DailyExpenses
    ELEMENT_EXPENSES = 5

    Row = Struct.new(:date, :spent, :recurring, keyword_init: true)

    def initialize(base: ActiveRecord::Base)
      @base = base
      @connection = base.connection
    end

    # from から to まで（両端を含む）の、本人の費用の明細の仕訳日ごとの合計。支出の無い日は返さない。
    # spent: ふだんの支出（決まった収支から登録していない仕訳）、recurring: 決まった収支から登録した仕訳と、
    # ローンの返済（M54）の利息
    #
    # @return [Array<Row>] 日付の順
    def list(user_id:, from:, to:)
      sql = @base.sanitize_sql_array([ <<~SQL, ELEMENT_EXPENSES, user_id, from, to ])
        SELECT j.journal_dt AS date,
               COALESCE(SUM(d.amount) FILTER (WHERE o.journal_id IS NULL), 0) AS spent,
               COALESCE(SUM(d.amount) FILTER (WHERE o.journal_id IS NOT NULL), 0) AS recurring
          FROM debits d
          JOIN journals j ON j.id = d.journal_id
          LEFT JOIN (
                 SELECT journal_id FROM recurring_entry_occurrences WHERE journal_id IS NOT NULL
                  UNION
                 SELECT journal_id FROM loan_payments
               ) o
            ON o.journal_id = j.id
         WHERE d.element_type = ?
           AND j.user_id = ?
           AND j.journal_dt BETWEEN ?::DATE AND ?::DATE
         GROUP BY j.journal_dt
         ORDER BY j.journal_dt
      SQL

      @connection.select_all(sql).to_a.map do |row|
        Row.new(date: row["date"].to_date, spent: row["spent"].to_i, recurring: row["recurring"].to_i)
      end
    end
  end
end
