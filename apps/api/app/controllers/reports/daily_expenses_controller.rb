# app/controllers/reports/daily_expenses_controller.rb

module Reports
  class DailyExpensesController < ApplicationController
    include Authenticatable

    # 月の日ごとの支出（M46）。month（YYYY-MM）を省略すると今月
    # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
    def index
      form = MonthlyExpensesForm.new(params.permit(:month).to_h)

      unless form.valid?
        return render json: { errors: form.errors.full_messages }, status: :unprocessable_content
      end

      render json: Reports::DailyExpensesService.new.call(user: current_user, month: form.month_start)
    end
  end
end
