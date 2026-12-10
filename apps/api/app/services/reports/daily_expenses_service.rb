# frozen_string_literal: true

module Reports
  # 月の日ごとの支出（M46）。カレンダーに出すため、支出の無い日も 0 で返す
  class DailyExpensesService
    def initialize(repository: DailyExpenses.new)
      @repository = repository
    end

    # @param month [Date] 月の 1 日
    def call(user:, month:, today: Date.current)
      month_end = month.end_of_month
      rows = @repository.list(user_id: user.id, from: month, to: month_end).index_by(&:date)
      days = (month..month_end).map do |date|
        row = rows[date]
        { date: date, spent: row&.spent.to_i, recurring: row&.recurring.to_i }
      end

      total_spent = days.sum { |day| day[:spent] }
      {
        month: month.strftime("%Y-%m"),
        today: today,
        total_spent: total_spent,
        total_recurring: days.sum { |day| day[:recurring] },
        # ふだんの支出の 1 日の平均（円未満は切り捨て）。今月は今日までの日数、過ぎた月はその月の日数で割る。先の月は nil
        average_spent: average(total_spent, month, month_end, today),
        days: days
      }
    end

    private

    def average(total_spent, month, month_end, today)
      return nil if month > today

      total_spent / (([ today, month_end ].min - month).to_i + 1)
    end
  end
end
