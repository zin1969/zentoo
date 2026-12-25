# app/controllers/loans/payments_controller.rb

module Loans
  # ローン（M54）の毎月の返済を、明細の通りの元金と利息で登録する
  class PaymentsController < ApplicationController
    include Authenticatable
    include LoanErrors

    MAX_AMOUNT = 2_147_483_647

    # POST /loan-payments  本文: { "loan_id", "payment_month", "payment_date", "principal", "interest" }
    def create
      loan_id = params[:loan_id]
      payment_month = parse_date("#{params[:payment_month]}-01")
      payment_date = parse_date(params[:payment_date])
      principal = params[:principal]
      interest = params[:interest]

      errors = []
      errors << "Loan must be a positive integer" unless loan_id.is_a?(Integer) && loan_id.between?(1, MAX_AMOUNT)
      errors << "Payment month must be a month (YYYY-MM)" unless payment_month
      errors << "Payment date must be a date (YYYY-MM-DD)" unless payment_date
      { "Principal" => principal, "Interest" => interest }.each do |name, value|
        errors << "#{name} must be an integer between 0 and #{MAX_AMOUNT}" unless value.is_a?(Integer) && value.between?(0, MAX_AMOUNT)
      end
      if errors.empty? && !(principal + interest).between?(1, MAX_AMOUNT)
        errors << "Principal and interest must be between 1 and #{MAX_AMOUNT} in total"
      end
      return render_invalid(errors) if errors.any?

      journal_id = ActiveRecord::Base.transaction do
        Repository.new.create_payment!(
          loan_id: loan_id, payment_month: payment_month, payment_date: payment_date,
          principal: principal, interest: interest, user_id: current_user.id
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
