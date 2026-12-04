# frozen_string_literal: true

module Reports
  # 1 つの予算の、期間ごとの予算額・使った額・差異と、差異の累計の推移（M26）。
  # 週・月の予算はその年の期間、年の予算は開始の年から今年までの年を並べる。
  # 開始日より前と、今日より後に始まる期間は出さない。まだ終わっていない期間は「途中」で、累計に入れない
  class BudgetPeriodsService
    def initialize(repository: BudgetReports.new, budgets: Budgets::BudgetsService.new)
      @repository = repository
      @budgets = budgets
    end

    def call(user:, id:, year:, today: Date.current)
      budget = @budgets.find!(user: user, id: id)
      yearly = budget.period_type == Budget::PERIOD_YEAR
      from = yearly ? budget.start_date : [ Date.new(year, 1, 1), budget.start_date ].max
      to = yearly ? today : [ Date.new(year, 12, 31), today ].min

      cumulative = 0
      periods = @repository.periods(user_id: user.id, budget_id: budget.id, from: from, to: to).map do |row|
        difference = row.budget_amount - row.used_amount
        finished = row.period_end < today
        cumulative += difference if finished

        {
          period_start: row.period_start,
          period_end: row.period_end,
          budget_amount: row.budget_amount,
          used_amount: row.used_amount,
          difference: difference,
          finished: finished,
          # 終わった期間までの累計（年の予算は年ごとなので出さない）。途中の期間は null
          cumulative_difference: finished && !yearly ? cumulative : nil
        }
      end

      { budget: Budgets::BudgetPresenter.present(budget, today: today), year: yearly ? nil : year, periods: periods }
    end
  end
end
