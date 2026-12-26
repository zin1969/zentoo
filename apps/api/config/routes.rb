Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Defines the root path route ("/")
  # root "posts#index"
  post "/login", to: "sessions#create"

  get "/journals", to: "journals/journals#index"
  get "/journals/:id", to: "journals/journals#show", constraints: { id: /\d+/ }
  delete "/journals/:id", to: "journals/journals#destroy", constraints: { id: /\d+/ }
  get "/account-balances", to: "reports/account_balances#index"
  get "/monthly-expenses", to: "reports/monthly_expenses#index"
  get "/daily-expenses", to: "reports/daily_expenses#index"
  get "/uncategorized-expenses", to: "reports/uncategorized_expenses#show"
  put "/uncategorized-reminder", to: "uncategorized_reminders#update"
  get "/bank-account-ledgers/:id", to: "reports/bank_account_ledgers#show", constraints: { id: /\d+/ }
  get "/balance-shortfalls", to: "reports/balance_shortfalls#index"
  get "/available-money", to: "reports/available_money#show"
  get "/tag-reports/:id", to: "reports/tag_reports#show", constraints: { id: /\d+/ }
  get "/tag-reports/:id/items", to: "reports/tag_reports#items", constraints: { id: /\d+/ }
  get "/stock-holdings", to: "reports/stock_holdings#index"
  get "/budget-reports", to: "reports/budget_reports#index"
  get "/card-usages", to: "reports/card_usages#index"
  get "/card-installments", to: "reports/card_installments#index"
  get "/card-revolvings", to: "revolvings/schedules#index"
  get "/pay-later-bills", to: "pay_laters/bills#index"
  post "/pay-later-payments", to: "pay_laters/payments#create"
  get "/loans", to: "loans/loans#index"
  post "/loans", to: "loans/loans#create"
  put "/loans/:id", to: "loans/loans#update", constraints: { id: /\d+/ }
  delete "/loans/:id", to: "loans/loans#destroy", constraints: { id: /\d+/ }
  post "/loan-payments", to: "loans/payments#create"
  post "/revolving-payments", to: "revolvings/payments#create"
  post "/revolving-opening-journals", to: "revolvings/opening_journals#create"
  put "/journals/:id/revolving", to: "revolvings/journal_revolvings#update", constraints: { id: /\d+/ }
  post "/asset-opening-journals", to: "journals/asset_opening_journals#create"
  post "/liability-opening-journals", to: "journals/liability_opening_journals#create"
  post "/journal-entries", to: "journals/journal_entries#create"
  put "/journal-entries/:id", to: "journals/journal_entries#update", constraints: { id: /\d+/ }
  post "/cash-deposit-journals", to: "journals/cash_deposit_journals#create"
  post "/income-journals", to: "journals/income_journals#create"
  put "/income-journals/:id", to: "journals/income_journals#update", constraints: { id: /\d+/ }
  post "/transfer-journals", to: "journals/transfer_journals#create"
  put "/transfer-journals/:id", to: "journals/transfer_journals#update", constraints: { id: /\d+/ }
  post "/stock-trades", to: "journals/stock_trades#create"
  post "/fund-purchases", to: "journals/fund_purchases#create"
  get "/fund-purchases/latest", to: "reports/fund_purchase_defaults#show"
  post "/settlement-journals", to: "journals/settlement_journals#create"
  put "/settlement-journals/:id", to: "journals/settlement_journals#update", constraints: { id: /\d+/ }
  put "/direct-debit-journals/:id", to: "journals/direct_debit_journals#update", constraints: { id: /\d+/ }

  get "/asset-accounts", to: "accounts/asset_accounts#index"
  post "/asset-accounts", to: "accounts/asset_accounts#create"
  put "/asset-accounts/:id", to: "accounts/asset_accounts#update", constraints: { id: /\d+/ }
  delete "/asset-accounts/:id", to: "accounts/asset_accounts#destroy", constraints: { id: /\d+/ }
  get "/me", to: "me#show"
  put "/password", to: "passwords#update"
  get "/expense-accounts", to: "accounts/expense_accounts#index"
  post "/expense-accounts", to: "accounts/expense_accounts#create"
  put "/expense-accounts/:id", to: "accounts/expense_accounts#update", constraints: { id: /\d+/ }
  delete "/expense-accounts/:id", to: "accounts/expense_accounts#destroy", constraints: { id: /\d+/ }

  get "/tags", to: "tags#index"
  post "/tags", to: "tags#create"
  put "/tags/:id", to: "tags#update", constraints: { id: /\d+/ }
  delete "/tags/:id", to: "tags#destroy", constraints: { id: /\d+/ }

  get "/recurring-entries", to: "recurring_entries#index"
  get "/recurring-entries/pending", to: "recurring_occurrences#index"
  post "/recurring-entries/:id/occurrences", to: "recurring_occurrences#create", constraints: { id: /\d+/ }
  post "/recurring-entries/:id/skips", to: "recurring_occurrences#skip", constraints: { id: /\d+/ }
  post "/recurring-entries", to: "recurring_entries#create"
  put "/recurring-entries/:id", to: "recurring_entries#update", constraints: { id: /\d+/ }
  delete "/recurring-entries/:id", to: "recurring_entries#destroy", constraints: { id: /\d+/ }

  get "/budgets", to: "budgets#index"
  post "/budgets", to: "budgets#create"
  put "/budgets/:id", to: "budgets#update", constraints: { id: /\d+/ }
  delete "/budgets/:id", to: "budgets#destroy", constraints: { id: /\d+/ }
  get "/budgets/:id/periods", to: "reports/budget_periods#index", constraints: { id: /\d+/ }

  get "/revenue-accounts", to: "accounts/revenue_accounts#index"
  post "/revenue-accounts", to: "accounts/revenue_accounts#create"
  put "/revenue-accounts/:id", to: "accounts/revenue_accounts#update", constraints: { id: /\d+/ }
  delete "/revenue-accounts/:id", to: "accounts/revenue_accounts#destroy", constraints: { id: /\d+/ }
  get "/liability-accounts", to: "accounts/liability_accounts#index"

  get "/credit-cards", to: "accounts/credit_cards#index"
  post "/credit-cards", to: "accounts/credit_cards#create"
  put "/credit-cards/:id", to: "accounts/credit_cards#update", constraints: { id: /\d+/ }
  delete "/credit-cards/:id", to: "accounts/credit_cards#destroy", constraints: { id: /\d+/ }
  get "/pay-later-services", to: "accounts/pay_later_services#index"
  post "/pay-later-services", to: "accounts/pay_later_services#create"
  put "/pay-later-services/:id", to: "accounts/pay_later_services#update", constraints: { id: /\d+/ }
  delete "/pay-later-services/:id", to: "accounts/pay_later_services#destroy", constraints: { id: /\d+/ }
end
