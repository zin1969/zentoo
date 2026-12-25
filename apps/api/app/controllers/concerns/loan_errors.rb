# ローン（M54）の API のエラーを JSON にする。本文に新しいトークンを載せる（BFF が Cookie を更新する）
module LoanErrors
  extend ActiveSupport::Concern

  # 存在しないローンと他ユーザーのローンは区別しない
  ERRORS = {
    Loans::LoansService::NotFound => [ "loan_not_found", :not_found ],
    Loans::LoansService::InUse => [ "loan_in_use", :unprocessable_content ],
    Loans::LoansService::DuplicateName => [ "duplicate_account_name", :unprocessable_content ],
    Loans::LoansService::BankAccountNotFound => [ "bank_account_not_found", :unprocessable_content ],
    Loans::LoansService::ExpenseAccountNotFound => [ "expense_account_not_found", :unprocessable_content ],
    Loans::LoansService::ConflictsWithPayments => [ "loan_conflicts_with_payments", :unprocessable_content ],
    Loans::Repository::LoanNotFound => [ "loan_not_found", :not_found ],
    Loans::Repository::InvalidPayment => [ "invalid_loan_payment", :unprocessable_content ],
    Loans::Repository::PaymentExceedsBalance => [ "loan_payment_exceeds_balance", :unprocessable_content ],
    Loans::Repository::PaymentAlreadyRegistered => [ "loan_payment_already_registered", :conflict ],
    Loans::Repository::PaymentMonthOutOfRange => [ "loan_payment_month_out_of_range", :unprocessable_content ]
  }.freeze

  included do
    ERRORS.each do |error_class, (code, status)|
      rescue_from error_class do
        render json: { error: code, next_token: next_token }, status: status
      end
    end
  end

  private

  def next_token
    response.headers[Authenticatable::NEXT_TOKEN_HEADER]
  end

  def render_invalid(errors)
    render json: { errors: errors, next_token: next_token }, status: :unprocessable_content
  end
end
