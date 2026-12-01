# app/controllers/reports/fund_purchase_defaults_controller.rb

module Reports
  # 積立の画面の初期値（ファンドごとの前回の購入金額、前回の出す元）
  class FundPurchaseDefaultsController < ApplicationController
    include Authenticatable

    # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
    def show
      render json: Journals::FundPurchaseService.new.latest(user: current_user)
    end
  end
end
