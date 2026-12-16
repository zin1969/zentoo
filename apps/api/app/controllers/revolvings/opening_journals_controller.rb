# app/controllers/revolvings/opening_journals_controller.rb

module Revolvings
  # 今のリボ払いの残高（M50）。借方 元入金 / 貸方 カード（リボ）。カードごとに 1 つ
  class OpeningJournalsController < ApplicationController
    include Authenticatable
    include RevolvingErrors

    MAX_AMOUNT = 2_147_483_647

    # POST /revolving-opening-journals  本文: { "journal_date", "liability_account_id", "amount" }
    def create
      journal_date = parse_date(params[:journal_date])
      card_id = params[:liability_account_id]
      amount = params[:amount]

      errors = []
      errors << "Journal date must be a date (YYYY-MM-DD)" unless journal_date
      errors << "Liability account must be a positive integer" unless card_id.is_a?(Integer) && card_id.between?(1, MAX_AMOUNT)
      errors << "Amount must be an integer between 1 and #{MAX_AMOUNT}" unless amount.is_a?(Integer) && amount.between?(1, MAX_AMOUNT)
      return render_invalid(errors) if errors.any?

      journal_id = ActiveRecord::Base.transaction do
        Repository.new.create_opening_balance!(
          journal_date: journal_date, liability_account_id: card_id, amount: amount, user_id: current_user.id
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
