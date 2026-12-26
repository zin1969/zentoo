# app/controllers/uncategorized_reminders_controller.rb

# ホームの「未分類の支出」の案内を出すかどうか。本人の設定だけを変える
class UncategorizedRemindersController < ApplicationController
  include Authenticatable

  def update
    hidden = params[:hidden]
    unless [ true, false ].include?(hidden)
      return render json: { errors: [ "hidden must be true or false" ], next_token: next_token },
                    status: :unprocessable_content
    end

    current_user.update!(uncategorized_reminder_hidden: hidden)

    render json: { reminder_hidden: hidden, next_token: next_token }, status: :ok
  end

  private

  def next_token
    response.headers[Authenticatable::NEXT_TOKEN_HEADER]
  end
end
