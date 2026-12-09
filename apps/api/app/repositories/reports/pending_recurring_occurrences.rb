# frozen_string_literal: true

module Reports
  # 決まった収支で、まだ登録も「今回はなし」もしていない回（get_pending_recurring_dates）
  class PendingRecurringOccurrences
    Occurrence = Struct.new(:recurring_entry_id, :scheduled_date, keyword_init: true)

    def initialize(base: ActiveRecord::Base)
      @base = base
      @connection = base.connection
    end

    # from から to までの回（予定日の順）。from より前の取り残しは入れない
    #
    # @return [Array<Occurrence>]
    def list(user_id:, from:, to:)
      sql = @base.sanitize_sql_array([
        "SELECT recurring_entry_id, scheduled_date FROM get_pending_recurring_dates(?, ?::DATE) WHERE scheduled_date >= ?::DATE",
        user_id, to, from
      ])

      @connection.select_rows(sql).map do |entry_id, scheduled_date|
        Occurrence.new(recurring_entry_id: entry_id.to_i, scheduled_date: scheduled_date.to_date)
      end
    end
  end
end
