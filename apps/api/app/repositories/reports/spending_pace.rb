# frozen_string_literal: true

module Reports
  # 使うペース（M42）を出すための集計
  class SpendingPace
    ELEMENT_EXPENSES = 5

    def initialize(base: ActiveRecord::Base)
      @base = base
      @connection = base.connection
    end

    # from から to まで（両端を含む）の、本人の費用の明細の合計。
    # 決まった収支から登録した仕訳（家賃・サブスクなど）と、ローンの返済（M54）の利息は入れない
    #
    # @return [Integer]
    def expenses_total(user_id:, from:, to:)
      sql = @base.sanitize_sql_array([ <<~SQL, ELEMENT_EXPENSES, user_id, from, to ])
        SELECT COALESCE(SUM(d.amount), 0)
          FROM debits d
          JOIN journals j ON j.id = d.journal_id
         WHERE d.element_type = ?
           AND j.user_id = ?
           AND j.journal_dt BETWEEN ?::DATE AND ?::DATE
           AND NOT EXISTS (
             SELECT 1 FROM recurring_entry_occurrences o WHERE o.journal_id = j.id
           )
           AND NOT EXISTS (
             SELECT 1 FROM loan_payments lp WHERE lp.journal_id = j.id
           )
      SQL

      @connection.select_value(sql).to_i
    end

    # 決まった収支の、from から to までで最後の予定日（登録したかどうかは問わない）。無ければ nil
    #
    # @return [Date, nil]
    def last_scheduled_date(recurring_entry_ids:, from:, to:)
      return nil if recurring_entry_ids.empty?

      sql = @base.sanitize_sql_array([ <<~SQL, from, to, recurring_entry_ids ])
        SELECT MAX(d.d_date)
          FROM recurring_entries re
         CROSS JOIN LATERAL get_recurring_dates(
           re.interval_unit, re.interval_count, re.day_of_month, re.weekday,
           re.start_date, re.end_date, ?::DATE, ?::DATE
         ) AS d(d_date)
         WHERE re.id IN (?)
      SQL

      @connection.select_value(sql)&.to_date
    end
  end
end
