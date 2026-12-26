# app/controllers/loans/loans_controller.rb

module Loans
  # ローン（M54）の、残りと返済の予定の一覧・追加・変更・削除
  class LoansController < ApplicationController
    include Authenticatable
    include LoanErrors

    TERM_PARAMS = [
      :start_month, :annual_rate, :rate_fixed_until, :repayment_type, :monthly_amount, :bonus_amount, { bonus_months: [] }
    ].freeze

    # 参照 API なので本文に next_token は載せない（新しいトークンは X-Next-Token ヘッダで返る）
    def index
      render json: Loans::OverviewService.new.call(user: current_user)
    end

    def create
      form = LoanForm.new(permitted_params)
      return render_invalid(form.errors.full_messages) unless form.valid?

      loan = Loans::LoansService.new.create!(user: current_user, form: form)

      render json: { id: loan.id, next_token: next_token }, status: :created
    end

    def update
      form = LoanForm.new(permitted_params)
      return render_invalid(form.errors.full_messages) unless form.valid?

      loan = Loans::LoansService.new.update!(user: current_user, id: params[:id], form: form)

      render json: { id: loan.id, next_token: next_token }, status: :ok
    end

    # 削除は本文を返さない（新しいトークンは X-Next-Token ヘッダで返る）
    def destroy
      Loans::LoansService.new.destroy!(user: current_user, id: params[:id])

      head :no_content
    end

    private

    def permitted_params
      params.permit(
        :name, :bank_account_id, :interest_expense_account_id, :payment_day, :first_payment_month, :payment_count,
        :principal, :opening_date, terms: TERM_PARAMS
      ).to_h
    end
  end
end
