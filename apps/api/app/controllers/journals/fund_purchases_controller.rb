# app/controllers/journals/fund_purchases_controller.rb

module Journals
  class FundPurchasesController < ApplicationController
    # 存在しない口座・他ユーザーの口座・種別や区分の違う口座は区別しない
    rescue_from Journals::FundPurchaseService::FromAccountNotFound do
      render_error("from_account_not_found", :not_found)
    end

    rescue_from Journals::FundPurchaseService::FundAccountNotFound do
      render_error("fund_account_not_found", :not_found)
    end

    # 積立（出す元 → ファンドごとの振替）をまとめて登録する
    def create
      authenticate

      form = FundPurchaseForm.new(
        params.permit(:journal_date, :from_account_id, purchases: [ :account_id, :amount ]).to_h.deep_symbolize_keys
      )

      unless form.valid?
        return render json: { errors: form.errors.full_messages, next_token: @next_token }, status: :unprocessable_content
      end

      journal_ids = Journals::FundPurchaseService.new.create(
        user: @user, journal_date: form.journal_date, from_account_id: form.from_account_id, purchases: form.purchase_list
      )

      render json: { journal_ids: journal_ids, next_token: @next_token }, status: :created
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
