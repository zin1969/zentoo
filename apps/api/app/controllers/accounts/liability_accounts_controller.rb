# app/controllers/accounts/liability_accounts_controller.rb

module Accounts
  class LiabilityAccountsController < ApplicationController
    include Authenticatable

    def index
      settings = current_user.pay_later_settings.index_by(&:liability_account_id)
      # 引き落とし先がカードのカード（M53。キャリア決済など）。分割・リボにできない
      paid_by_card = current_user.credit_cards.where.not(payment_card_id: nil).pluck(:liability_account_id).to_set
      accounts = current_user.liability_accounts.select(:id, :name, :liability_type).order(:id).map do |account|
        setting = settings[account.id]
        {
          id: account.id,
          name: account.name,
          element_type: ElementType::LIABILITIES,
          payment_method_type: LiabilityAccount.liability_types.fetch(account.liability_type),
          # 請求書の後払い（M52）の請求の仕方。後払い以外は null
          pay_later: setting && { billing_type: setting.billing_type, due_days: setting.due_days },
          paid_by_card: paid_by_card.include?(account.id)
        }
      end

      render json: accounts
    end
  end
end
