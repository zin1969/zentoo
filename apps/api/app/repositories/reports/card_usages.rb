# frozen_string_literal: true

module Reports
  class CardUsages
    Row = Struct.new(:account_id, :account_name, :amount, keyword_init: true)

    def initialize(base: ActiveRecord::Base)
      @base = base
      @connection = base.connection
    end

    # カードごとの、期間（from が nil なら始めから、to まで）の使用額
    #
    # @return [Array<Row>]
    def list(user_id:, from:, to:)
      sql = @base.sanitize_sql_array([ "SELECT * FROM get_card_usage(?, ?::DATE, ?::DATE)", user_id, from, to ])

      @connection.select_all(sql).to_a.map { |row| Row.new(**row.symbolize_keys) }
    end
  end
end
