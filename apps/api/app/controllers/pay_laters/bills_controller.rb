# app/controllers/pay_laters/bills_controller.rb

module PayLaters
  # 請求書で払う後払い（M52）の、まだ払っていない請求と、最近払った請求。
  # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
  class BillsController < ApplicationController
    include Authenticatable

    def index
      render json: PayLaters::BillsService.new.call(user: current_user)
    end
  end
end
