# app/controllers/passwords_controller.rb

# 本人のパスワードの変更（M28）
class PasswordsController < ApplicationController
  include Authenticatable

  # 今のパスワードを総当たりで試されないよう、ログインと同じ回数に抑える
  rate_limit to: 10, within: 3.minutes, only: :update

  # エラーも本文に新しいトークンを載せる（BFF が Cookie を更新する）
  rescue_from Users::UsersService::WrongPassword do
    render json: { error: "invalid_current_password", next_token: next_token }, status: :unprocessable_content
  end

  def update
    form = PasswordForm.new(params.permit(:current_password, :password).to_h)
    unless form.valid?
      return render json: { errors: form.errors.full_messages, next_token: next_token }, status: :unprocessable_content
    end

    Users::UsersService.new.change_password!(
      user: current_user, current_password: form.current_password, password: form.password
    )

    render json: { next_token: next_token }, status: :ok
  end

  private

  def next_token
    response.headers[Authenticatable::NEXT_TOKEN_HEADER]
  end
end
