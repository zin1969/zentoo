# app/controllers/reports/available_money_controller.rb

module Reports
  class AvailableMoneyController < ApplicationController
    include Authenticatable

    # 次の給料日まで、本当に使えるお金（M41）
    # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
    def show
      render json: Reports::AvailableMoneyService.new.call(user: current_user)
    end
  end
end
