# app/controllers/revolvings/schedules_controller.rb

module Revolvings
  # リボの設定のあるカードごとの、リボ払い（M50）の残高と払い終わるまでの予定。
  # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
  class SchedulesController < ApplicationController
    include Authenticatable

    def index
      render json: Revolvings::ScheduleService.new.call(user: current_user)
    end
  end
end
