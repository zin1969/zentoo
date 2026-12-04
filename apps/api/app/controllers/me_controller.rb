# app/controllers/me_controller.rb

# ログインしているユーザー（M27）。画面で、管理者だけの操作を出し分けるのに使う
class MeController < ApplicationController
  include Authenticatable

  # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
  def show
    render json: { name: current_user.name, admin: current_user.admin? }
  end
end
