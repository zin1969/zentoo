# frozen_string_literal: true

module Reports
  # 「未分類」の費用の明細の集計（M56）
  class UncategorizedExpenses
    ELEMENT_EXPENSES = 5

    Summary = Struct.new(:count, :total, keyword_init: true)

    def initialize(base: ActiveRecord::Base)
      @base = base
      @connection = base.connection
    end

    # 本人の、その費用科目の明細がある仕訳の数と、明細の合計（全部の期間）
    #
    # @return [Summary]
    def summary(user_id:, account_id:)
      sql = @base.sanitize_sql_array([ <<~SQL, ELEMENT_EXPENSES, account_id, user_id ])
        SELECT COUNT(DISTINCT j.id) AS journal_count,
               COALESCE(SUM(d.amount), 0) AS total
          FROM debits d
          JOIN journals j ON j.id = d.journal_id
         WHERE d.element_type = ?
           AND d.account_id = ?
           AND j.user_id = ?
      SQL

      row = @connection.select_one(sql)
      Summary.new(count: row["journal_count"].to_i, total: row["total"].to_i)
    end
  end
end
