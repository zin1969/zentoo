# app/controllers/reports/card_installments_controller.rb

module Reports
  class CardInstallmentsController < ApplicationController
    include Authenticatable

    # 引き落としが残っているカードの分割払い（M49）。今日までの日付の回は払い済みとする。
    # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
    def index
      render json: Reports::CardInstallmentService.new.call(user: current_user)
    end
  end
end
