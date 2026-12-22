# app/controllers/pay_laters/payments_controller.rb

module PayLaters
  # 請求書で払う後払い（M52）の、1 つの請求を払った登録
  class PaymentsController < ApplicationController
    include Authenticatable

    MAX_ID = 2_147_483_647
    MAX_AMOUNT = 2_147_483_647
    MAX_CREDITS = 500

    rescue_from Repository::BillNotFound do
      # 請求が無い・他ユーザーの・払った・サービスの違うものが混じっている
      render_error("pay_later_bill_not_found", :not_found)
    end

    rescue_from Repository::AssetAccountNotFound do
      # 現金・預金・電子マネーの本人の口座ではない
      render_error("asset_account_not_found", :not_found)
    end

    rescue_from Repository::FeeAccountNotFound do
      render_error("fee_account_not_found", :unprocessable_content)
    end

    # POST /pay-later-payments
    # 本文: { "credit_ids": [..], "payment_date", "asset_account_id", "fee", "late_fee" }
    def create
      credit_ids = params[:credit_ids]
      payment_date = parse_date(params[:payment_date])
      asset_account_id = params[:asset_account_id]
      fee = params.key?(:fee) ? params[:fee] : 0
      late_fee = params.key?(:late_fee) ? params[:late_fee] : 0

      errors = []
      unless credit_ids.is_a?(Array) && credit_ids.size.between?(1, MAX_CREDITS) &&
             credit_ids.all? { |id| id.is_a?(Integer) && id.between?(1, MAX_ID) }
        errors << "Credit ids must be a list of positive integers"
      end
      errors << "Payment date must be a date (YYYY-MM-DD)" unless payment_date
      errors << "Asset account must be a positive integer" unless asset_account_id.is_a?(Integer) && asset_account_id.between?(1, MAX_ID)
      { "Fee" => fee, "Late fee" => late_fee }.each do |name, value|
        errors << "#{name} must be an integer between 0 and #{MAX_AMOUNT}" unless value.is_a?(Integer) && value.between?(0, MAX_AMOUNT)
      end
      return render json: { errors: errors, next_token: next_token }, status: :unprocessable_content if errors.any?

      journal_id = ActiveRecord::Base.transaction do
        Repository.new.create_payment!(
          credit_ids: credit_ids, payment_date: payment_date, asset_account_id: asset_account_id,
          fee: fee, late_fee: late_fee, user_id: current_user.id
        )
      end

      render json: { journal_id: journal_id, next_token: next_token }, status: :created
    end

    private

    def parse_date(value)
      value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/) ? Date.iso8601(value) : nil
    rescue Date::Error
      nil
    end

    def next_token
      response.headers[Authenticatable::NEXT_TOKEN_HEADER]
    end

    def render_error(code, status)
      render json: { error: code, next_token: next_token }, status: status
    end
  end
end
