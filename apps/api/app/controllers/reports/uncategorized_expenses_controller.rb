# app/controllers/reports/uncategorized_expenses_controller.rb

module Reports
  class UncategorizedExpensesController < ApplicationController
    include Authenticatable

    # かんたん入力（M56）で科目を選ばなかった支出の件数と合計。
    # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
    def show
      render json: Reports::UncategorizedExpensesService.new.call(user: current_user)
    end
  end
end
