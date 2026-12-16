# app/controllers/revolvings/payments_controller.rb

module Revolvings
  # リボ払い（M50）の毎月の引き落としを、明細の通りの元金と利息で登録する
  class PaymentsController < ApplicationController
    include Authenticatable
    include RevolvingErrors

    MAX_AMOUNT = 2_147_483_647

    # POST /revolving-payments  本文: { "liability_account_id", "payment_date", "principal", "interest" }
    def create
      payment_date = parse_date(params[:payment_date])
      card_id = params[:liability_account_id]
      principal = params[:principal]
      interest = params[:interest]

      errors = []
      errors << "Payment date must be a date (YYYY-MM-DD)" unless payment_date
      errors << "Liability account must be a positive integer" unless card_id.is_a?(Integer) && card_id.between?(1, MAX_AMOUNT)
      { "Principal" => principal, "Interest" => interest }.each do |name, value|
        errors << "#{name} must be an integer between 0 and #{MAX_AMOUNT}" unless value.is_a?(Integer) && value.between?(0, MAX_AMOUNT)
      end
      errors << "Principal and interest must not both be 0" if errors.empty? && (principal + interest).zero?
      return render_invalid(errors) if errors.any?

      journal_id = ActiveRecord::Base.transaction do
        Repository.new.create_payment!(
          liability_account_id: card_id, payment_date: payment_date, principal: principal, interest: interest,
          user_id: current_user.id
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
  end
end
