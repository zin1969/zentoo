# frozen_string_literal: true

module Reports
  class BudgetReports
    Row = Struct.new(:budget_id, :period_start, :period_end, :budget_amount, :used_amount, keyword_init: true)
    CumulativeRow = Struct.new(:budget_id, :from_date, :to_date, :period_count, :budget_amount, :used_amount,
                               keyword_init: true)

    def initialize(base: ActiveRecord::Base)
      @base = base
      @connection = base.connection
    end

    # 予算ごとに、指定日を含む期間（週・月・年）の予算額と使った額を取得する
    #
    # @param as_of [Date]
    # @return [Array<Row>]
    def list(user_id:, as_of:)
      rows("SELECT * FROM get_budget_report(?, ?::DATE)", user_id, as_of)
    end

    # 週・月の予算ごとに、指定日を含む期間の年の初めから、その期間までの終わった期間の累計を取得する（M26）
    #
    # @param as_of [Date]
    # @param today [Date] これより前に終わった期間だけを数える
    # @return [Array<CumulativeRow>]
    def cumulative(user_id:, as_of:, today:)
      sql = @base.sanitize_sql_array([ "SELECT * FROM get_budget_cumulative(?, ?::DATE, ?::DATE)", user_id, as_of, today ])

      @connection.select_all(sql).to_a.map do |row|
        CumulativeRow.new(**row.symbolize_keys.merge(from_date: row["from_date"]&.to_date, to_date: row["to_date"]&.to_date))
      end
    end

    # 1 つの予算の、初日が from〜to に入る期間ごとの予算額と使った額を取得する（M26）
    #
    # @return [Array<Row>]
    def periods(user_id:, budget_id:, from:, to:)
      rows("SELECT * FROM get_budget_periods(?, ?::DATE, ?::DATE, ?)", user_id, from, to, budget_id)
    end

    # 期間の初日（週は月曜、月は 1 日、年は 1 月 1 日）
    #
    # @return [Date]
    def period_start(period_type:, date:)
      sql = @base.sanitize_sql_array([ "SELECT get_budget_period_start(?, ?::DATE)", period_type, date ])

      @connection.select_value(sql).to_date
    end

    private

    def rows(query, *binds)
      sql = @base.sanitize_sql_array([ query, *binds ])

      @connection.select_all(sql).to_a.map do |row|
        Row.new(**row.symbolize_keys.merge(period_start: row["period_start"].to_date, period_end: row["period_end"].to_date))
      end
    end
  end
end
