# app/controllers/reports/card_usages_controller.rb

module Reports
  class CardUsagesController < ApplicationController
    include Authenticatable

    # 週の中の日付（date）を含む週（月曜〜日曜）の、引き落とし口座ごと・カードごとの使用額。date を省略すると今日の週。
    # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
    def index
      # 日付の検証は残高 API と同じ
      form = AccountBalancesForm.new(params.permit(:date).to_h)

      unless form.valid?
        return render json: { errors: form.errors.full_messages }, status: :unprocessable_content
      end

      render json: Reports::CardUsageService.new.call(user: current_user, date: form.as_of_date)
    end
  end
end
