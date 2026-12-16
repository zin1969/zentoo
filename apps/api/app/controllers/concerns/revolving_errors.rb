# リボ払い（M50）の API で、DB 関数のエラーを JSON にする。本文に新しいトークンを載せる（BFF が Cookie を更新する）
module RevolvingErrors
  extend ActiveSupport::Concern

  ERRORS = {
    Revolvings::Repository::JournalNotFound => [ "journal_not_found", :not_found ],
    Revolvings::Repository::CardPaymentRequired => [ "card_payment_required", :unprocessable_content ],
    Revolvings::Repository::RevolvingNotSet => [ "revolving_not_set", :unprocessable_content ],
    Revolvings::Repository::DirectDebitAlreadyPaid => [ "direct_debit_already_paid", :unprocessable_content ],
    Revolvings::Repository::RevolvingPaymentAlreadyRegistered => [ "revolving_payment_already_registered", :unprocessable_content ],
    Revolvings::Repository::LiabilityAccountNotFound => [ "liability_account_not_found", :not_found ],
    Revolvings::Repository::OpeningRevolvingAlreadyExists => [ "opening_revolving_already_exists", :conflict ],
    Revolvings::Repository::InvalidPayment => [ "invalid_revolving_payment", :unprocessable_content ],
    Revolvings::Repository::PaymentExceedsBalance => [ "revolving_payment_exceeds_balance", :unprocessable_content ],
    Revolvings::Repository::FeeAccountNotFound => [ "fee_account_not_found", :unprocessable_content ],
    Revolvings::Repository::CreditCardSettingNotFound => [ "credit_card_setting_not_found", :unprocessable_content ]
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
