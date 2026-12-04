# app/controllers/reports/budget_periods_controller.rb

module Reports
  # 予算の期間ごとの推移（M26）
  class BudgetPeriodsController < ApplicationController
    include Authenticatable

    rescue_from Budgets::BudgetsService::NotFound do
      # 存在しない予算と他ユーザーの予算は区別しない
      render json: { error: "budget_not_found" }, status: :not_found
    end

    # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
    def index
      # 年（YYYY。省略すると今年）の検証はタグの集計と同じ
      form = TagReportForm.new(params.permit(:year).to_h)

      unless form.valid?
        return render json: { errors: form.errors.full_messages }, status: :unprocessable_content
      end

      render json: Reports::BudgetPeriodsService.new.call(user: current_user, id: params[:id], year: form.target_year)
    end
  end
end
