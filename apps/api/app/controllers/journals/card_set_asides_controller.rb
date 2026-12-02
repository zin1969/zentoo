# app/controllers/journals/card_set_asides_controller.rb

module Journals
  class CardSetAsidesController < ApplicationController
    # 存在しない口座と他ユーザーの口座は区別しない
    rescue_from Journals::TransferJournals::FromAccountNotFound do
      render_error("from_account_not_found", :not_found)
    end

    rescue_from Journals::TransferJournals::ToAccountNotFound, Journals::CardSetAsideService::ToAccountNotFound do
      render_error("to_account_not_found", :not_found)
    end

    rescue_from Journals::TransferJournals::SameAccount do
      render_error("same_account", :unprocessable_content)
    end

    rescue_from Journals::TransferJournals::ReceivableRequiresSettlement do
      render_error("receivable_requires_settlement", :unprocessable_content)
    end

    # カードの取り分けの預入（出す元 → 預金口座の振替）を登録し、どの週の分かを記録する
    def create
      authenticate

      form = CardSetAsideForm.new(
        params.permit(:week_date, :journal_date, :from_account_id, :to_account_id, :amount).to_h
      )

      unless form.valid?
        return render json: { errors: form.errors.full_messages, next_token: @next_token }, status: :unprocessable_content
      end

      journal_id = Journals::CardSetAsideService.new.create(
        user: @user, week_start: form.week_start, journal_date: form.journal_date,
        from_account_id: form.from_account_id, to_account_id: form.to_account_id, amount: form.amount
      )

      render json: { journal_id: journal_id, next_token: @next_token }, status: :created
    end

    private

    # 書き込み API なので、新しいトークンは本文の next_token で返す（401 を除く）
    def authenticate
      token = request.headers["Authorization"]&.split(" ")&.last
      @user = TokenAuthenticator.new.authenticate!(token)
      @next_token = TokenManager.new.issue_next_token(@user)
    end

    def render_error(code, status)
      render json: { error: code, next_token: @next_token }, status: status
    end
  end
end
