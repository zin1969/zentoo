# frozen_string_literal: true

module Reports
  # 予算ごとの、指定日を含む期間の予算額・使った額・残りと、その年の終わった期間の累計（M26）
  class BudgetReportService
    def initialize(repository: BudgetReports.new, budgets: Budgets::BudgetsService.new)
      @repository = repository
      @budgets = budgets
    end

    def call(user:, as_of:, today: Date.current)
      rows = @repository.list(user_id: user.id, as_of: as_of).index_by(&:budget_id)
      cumulative = @repository.cumulative(user_id: user.id, as_of: as_of, today: today).index_by(&:budget_id)

      items = @budgets.list(user: user).filter_map do |budget|
        row = rows[budget.id]
        next unless row

        Budgets::BudgetPresenter.present(budget, today: today).merge(
          period_start: row.period_start,
          period_end: row.period_end,
          # その期間の予算額（月ごとに決めた額なら、その月の額）
          budget_amount: row.budget_amount,
          used_amount: row.used_amount,
          remaining_amount: row.budget_amount - row.used_amount,
          # 年の予算は累計を出さない（null）
          cumulative: present_cumulative(cumulative[budget.id])
        )
      end

      { date: as_of, budgets: items }
    end

    private

    def present_cumulative(row)
      return unless row

      {
        from: row.from_date,
        to: row.to_date,
        period_count: row.period_count,
        budget_amount: row.budget_amount,
        used_amount: row.used_amount,
        # 予算 − 使った額（プラスは余り、マイナスは使いすぎ）
        difference: row.budget_amount - row.used_amount
      }
    end
  end
end
