# app/controllers/reports/balance_shortfalls_controller.rb

module Reports
  class BalanceShortfallsController < ApplicationController
    include Authenticatable

    # 本人の預金口座で、残高が足りなくなる日（M38）。足りていれば shortfalls は空配列
    # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
    def index
      render json: Reports::BalanceShortfallsService.new.call(user: current_user)
    end
  end
end
