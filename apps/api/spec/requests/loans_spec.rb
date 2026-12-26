# frozen_string_literal: true

require 'rails_helper'

# ローンの返済（M54）: 設定・返済条件・予定・毎月の登録・ふだんの支出から除く
RSpec.describe 'Loans', type: :request do
  around { |example| travel_to(Time.zone.local(2026, 12, 26, 12)) { example.run } }

  let(:user) { create(:user, :masa) }

  let!(:equity) { create(:equity_account, :original_deposit, :common) }
  let!(:interest_account) { create(:expense_account, :common, name: 'ローンの利息') }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:cash) { create(:asset_account, :cash, user: user) }

  def body
    JSON.parse(response.body)
  end

  def headers_for(account = user)
    { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(account)}", 'Content-Type' => 'application/json' }
  end

  # 年 1.2%（月 0.1%）・毎月 101,200 円・12 回
  def params_of(**changes)
    {
      name: '住宅ローン', bank_account_id: bank.id, interest_expense_account_id: interest_account.id, payment_day: 27,
      first_payment_month: '2027-01', payment_count: 12, principal: 1_200_000, opening_date: '2026-12-26',
      terms: [ { start_month: '2027-01', annual_rate: 1.2, repayment_type: 'level_payment', monthly_amount: 101_200,
                 bonus_months: [], bonus_amount: 0 } ]
    }.merge(changes)
  end

  def create_loan(**changes)
    post '/loans', params: params_of(**changes).to_json, headers: headers_for
    expect(response).to have_http_status(:created), response.body
    body['id']
  end

  def loan_json
    get '/loans', headers: headers_for
    expect(response).to have_http_status(:ok), response.body
    body['loans'].sole
  end

  def pay(loan_id, month:, date:, principal:, interest:, as: user)
    post '/loan-payments',
         params: { loan_id: loan_id, payment_month: month, payment_date: date, principal: principal, interest: interest }.to_json,
         headers: headers_for(as)
  end

  describe 'POST /loans and GET /loans' do
    it 'creates the liability account, the opening journal and the terms, and shows the schedule' do
      create_loan

      loan = loan_json
      expect(loan).to include(
        'name' => '住宅ローン', 'principal' => 1_200_000, 'balance' => 1_200_000, 'opening_date' => '2026-12-26',
        'first_payment_month' => '2027-01', 'payment_count' => 12, 'overdue_count' => 0, 'remaining_count' => 12,
        'interest_exceeds_payment' => false, 'large_final_payment' => false, 'payments' => []
      )
      expect(loan['next']).to eq(
        'payment_month' => '2027-01', 'principal' => 100_000, 'interest' => 1_200, 'payment' => 101_200,
        'balance_after' => 1_100_000, 'bonus' => false, 'estimated' => false,
        'payment_date' => '2027-01-27', 'overdue' => false
      )
      # 2027/2/27 は土曜なので翌営業日
      expect(loan['schedule'][1]).to include('payment_month' => '2027-02', 'payment_date' => '2027-03-01', 'interest' => 1_100)
      expect(loan['payoff_date']).to eq('2027-12-27')
      expect(loan['remaining_payment_total']).to eq(1_200_000 + loan['remaining_interest_total'])

      account = LiabilityAccount.find(loan['account_id'])
      expect(account).to have_attributes(liability_type: 'loan', name: '住宅ローン')
      journal = Loan.find(loan['id']).opening_journal
      expect(journal.debits.sole).to have_attributes(account_id: equity.id, item_name: 'ローンの開始残高')
      expect(journal.credits.sole.amount.to_i).to eq(1_200_000)
    end

    it 'calculates the monthly amount when it is empty' do
      create_loan(principal: 25_000_000, payment_count: 300,
                  terms: [ { start_month: '2027-01', annual_rate: 1, repayment_type: 'level_payment', monthly_amount: nil } ])

      expect(loan_json['terms'].sole).to include('monthly_amount' => nil, 'used_monthly_amount' => 94_218)
    end

    it 'calculates the payment count from the monthly amount when it is empty' do
      create_loan(principal: 20_909_918, payment_count: nil, terms: [
        { start_month: '2027-01', annual_rate: 2.05, rate_fixed_until: '2028-01', repayment_type: 'level_payment', monthly_amount: 177_074 }
      ])

      loan = loan_json
      expect(loan['payment_count']).to eq(132)
      expect(loan['schedule'].last).to include('payment_month' => '2037-12', 'balance_after' => 0)
      expect(loan['fixed_rate_end']).to include('month' => '2028-01', 'balance' => 19_053_370)
    end

    it 'requires the payment count when it cannot be calculated' do
      [
        { start_month: '2027-01', annual_rate: 1, repayment_type: 'level_payment', monthly_amount: nil },
        { start_month: '2027-01', annual_rate: 1, repayment_type: 'interest_only' },
        { start_month: '2027-01', annual_rate: 12, repayment_type: 'level_payment', monthly_amount: 1_000 }
      ].each do |term|
        post '/loans', params: params_of(payment_count: nil, terms: [ term ]).to_json, headers: headers_for
        expect(response).to have_http_status(:unprocessable_content), "#{term}: #{response.body}"
        expect(body['errors'].join).to include('Payment count is required')
      end
    end

    it 'keeps an interest only period and a later term' do
      create_loan(terms: [
        { start_month: '2027-04', annual_rate: 2.475, repayment_type: 'level_payment', monthly_amount: nil,
          bonus_months: [ 12, 7 ], bonus_amount: 50_000 },
        { start_month: '2027-01', annual_rate: 1.2, repayment_type: 'interest_only' }
      ])

      loan = loan_json
      expect(loan['terms'].map { |t| t.slice('start_month', 'annual_rate', 'repayment_type', 'bonus_months', 'bonus_amount') }).to eq([
        { 'start_month' => '2027-01', 'annual_rate' => 1.2, 'repayment_type' => 'interest_only', 'bonus_months' => [], 'bonus_amount' => 0 },
        { 'start_month' => '2027-04', 'annual_rate' => 2.475, 'repayment_type' => 'level_payment', 'bonus_months' => [ 7, 12 ],
          'bonus_amount' => 50_000 }
      ])
      expect(loan['schedule'].first(3).map { |row| row['principal'] }).to eq([ 0, 0, 0 ])
      expect(loan['schedule'].last['balance_after']).to eq(0)
    end

    it 'shows the end of the fixed rate period and marks the later months as estimated' do
      create_loan(terms: [ params_of[:terms].first.merge(rate_fixed_until: '2027-02') ])

      loan = loan_json
      expect(loan['terms'].sole['rate_fixed_until']).to eq('2027-02')
      expect(loan['schedule'].first(3).map { |row| row['estimated'] }).to eq([ false, false, true ])
      expect(loan['fixed_rate_end']).to eq(
        'month' => '2027-02', 'balance' => loan['schedule'][1]['balance_after'], 'remaining_count' => 2
      )
    end

    it 'rejects wrong values' do
      {
        { name: '' } => 'Name',
        { payment_day: 32 } => 'Payment day',
        { payment_count: 0 } => 'Payment count',
        { principal: '1200000' } => 'Principal',
        { first_payment_month: '2027-13' } => 'First payment month',
        { opening_date: '2026-02-30' } => 'Opening date',
        { terms: [] } => 'Terms',
        { terms: [ { start_month: '2027-02', annual_rate: 1, repayment_type: 'interest_only' } ] } => 'cover the first payment month',
        { terms: [ { start_month: '2027-01', annual_rate: 101, repayment_type: 'interest_only' } ] } => 'annual rate',
        { terms: [ { start_month: '2027-01', annual_rate: 1, repayment_type: 'interest_only', rate_fixed_until: '2026-12' } ] } =>
          'rate fixed until',
        { terms: [ { start_month: '2027-01', annual_rate: 1, repayment_type: 'x' } ] } => 'repayment type',
        { terms: [ { start_month: '2027-01', annual_rate: 1, repayment_type: 'level_payment', bonus_amount: 1_000 } ] } => 'bonus months'
      }.each do |changes, message|
        post '/loans', params: params_of(**changes).to_json, headers: headers_for
        expect(response).to have_http_status(:unprocessable_content), "#{changes}: #{response.body}"
        expect(body['errors'].join).to include(message)
      end

      expect(LiabilityAccount.count).to eq(0)
      expect(Journal.count).to eq(0)
    end

    it 'rejects a duplicate name, an account that is not a deposit, and an unknown expense account' do
      create_loan

      { {} => 'duplicate_account_name',
        { name: '別', bank_account_id: cash.id } => 'bank_account_not_found',
        { name: '別', interest_expense_account_id: 0x7fffffff } => 'expense_account_not_found' }.each do |changes, code|
        post '/loans', params: params_of(**changes).to_json, headers: headers_for
        expect(response).to have_http_status(:unprocessable_content)
        expect(body['error']).to eq(code)
      end
      expect(Loan.count).to eq(1)
    end
  end

  describe 'POST /loan-payments' do
    it 'splits the payment into the principal and the interest, and changes the rest' do
      id = create_loan
      pay(id, month: '2027-01', date: '2027-01-27', principal: 99_900, interest: 1_300)
      expect(response).to have_http_status(:created), response.body

      journal = Journal.find(body['journal_id'])
      expect(journal).to have_attributes(journal_dt: Date.new(2027, 1, 27), store_name: '住宅ローン')
      expect(journal.debits.order(:id).map { |d| [ d.element_type.to_i, d.item_name, d.amount.to_i ] })
        .to eq([ [ 2, 'ローンの返済', 99_900 ], [ 5, 'ローンの利息', 1_300 ] ])
      expect(journal.credits.sole).to have_attributes(account_id: bank.id, payment_method_type: 2)
      expect(journal.credits.sole.amount.to_i).to eq(101_200)

      loan = loan_json
      expect(loan).to include('balance' => 1_100_100, 'remaining_count' => 11, 'paid_principal_total' => 99_900, 'paid_interest_total' => 1_300)
      expect(loan['next']['payment_month']).to eq('2027-02')
      expect(loan['payments'].sole).to include('journal_id' => journal.id, 'payment_month' => '2027-01', 'principal' => 99_900)

      get "/journals/#{journal.id}", headers: headers_for
      expect(body['loan_payment']).to be(true)

      # 仕訳を消すと、その回は未登録に戻る
      delete "/journals/#{journal.id}", headers: headers_for
      expect(response).to have_http_status(:no_content)
      expect(loan_json).to include('balance' => 1_200_000, 'remaining_count' => 12)
    end

    it 'refuses the same month twice, a month out of the period, and more than the balance' do
      id = create_loan
      pay(id, month: '2027-01', date: '2027-01-27', principal: 100_000, interest: 1_200)

      pay(id, month: '2027-01', date: '2027-01-27', principal: 1, interest: 0)
      expect(response).to have_http_status(:conflict)
      expect(body['error']).to eq('loan_payment_already_registered')

      pay(id, month: '2028-01', date: '2028-01-27', principal: 1, interest: 0)
      expect(body['error']).to eq('loan_payment_month_out_of_range')

      pay(id, month: '2027-02', date: '2027-03-01', principal: 1_100_001, interest: 0)
      expect(body['error']).to eq('loan_payment_exceeds_balance')

      pay(id, month: '2027-02', date: '2027-03-01', principal: 0, interest: 0)
      expect(response).to have_http_status(:unprocessable_content)

      hanako = create(:user, name: 'hanako')
      pay(id, month: '2027-02', date: '2027-03-01', principal: 1, interest: 0, as: hanako)
      expect(response).to have_http_status(:not_found)
    end

    it 'marks the months until today that are not registered' do
      create_loan(first_payment_month: '2026-11', opening_date: '2026-11-01',
                  terms: [ { start_month: '2026-11', annual_rate: 1.2, repayment_type: 'level_payment', monthly_amount: 101_200 } ])

      # 11/27 は過ぎた。12/27 は日曜なので 12/28
      loan = loan_json
      expect(loan['overdue_count']).to eq(1)
      expect(loan['schedule'][1]['payment_date']).to eq('2026-12-28')
    end

    it 'does not allow editing an interest only payment as a shopping journal' do
      id = create_loan(terms: [ { start_month: '2027-01', annual_rate: 1.2, repayment_type: 'interest_only' } ])
      pay(id, month: '2027-01', date: '2027-01-27', principal: 0, interest: 1_200)
      journal_id = body['journal_id']

      put "/journal-entries/#{journal_id}", params: {
        date: '2027-01-27', store_name: 'x', debits: [ { element_type: 5, account_id: interest_account.id, amount: 1 } ],
        credits: [ { element_type: 1, payment_method_type: 2, account_id: bank.id, amount: 1 } ]
      }.to_json, headers: headers_for

      expect(response).to have_http_status(:unprocessable_content)
      expect(LoanPayment.where(journal_id: journal_id)).to exist
    end
  end

  describe 'PUT /loans/:id' do
    it 'changes the settings and the terms, and the opening journal' do
      id = create_loan
      pay(id, month: '2027-01', date: '2027-01-27', principal: 100_000, interest: 1_200)

      put "/loans/#{id}", params: params_of(name: '住宅', principal: 1_300_000, terms: params_of[:terms] + [
        { start_month: '2027-02', annual_rate: 2.4, repayment_type: 'level_payment', monthly_amount: 110_000 }
      ]).to_json, headers: headers_for
      expect(response).to have_http_status(:ok), response.body

      loan = loan_json
      expect(loan).to include('name' => '住宅', 'principal' => 1_300_000, 'balance' => 1_200_000)
      expect(loan['next']).to include('interest' => 2_400, 'payment' => 110_000)
      expect(Loan.find(id).opening_journal.debits.sole.amount.to_i).to eq(1_300_000)
    end

    it 'refuses changes that do not fit the registered payments' do
      id = create_loan
      pay(id, month: '2027-01', date: '2027-01-27', principal: 100_000, interest: 1_200)

      [ { principal: 99_999 }, { first_payment_month: '2027-02' } ].each do |changes|
        put "/loans/#{id}", params: params_of(**changes).to_json, headers: headers_for
        expect(response).to have_http_status(:unprocessable_content)
        expect(body['error']).to eq('loan_conflicts_with_payments')
      end
    end
  end

  describe 'deleting' do
    it 'deletes the loan with its opening journal, but not while it has payments' do
      id = create_loan
      pay(id, month: '2027-01', date: '2027-01-27', principal: 100_000, interest: 1_200)
      journal_id = body['journal_id']

      delete "/loans/#{id}", headers: headers_for
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('loan_in_use')

      delete "/journals/#{journal_id}", headers: headers_for
      delete "/loans/#{id}", headers: headers_for
      expect(response).to have_http_status(:no_content)
      expect([ Loan.count, LoanTerm.count, LiabilityAccount.count, Journal.count ]).to eq([ 0, 0, 0, 0 ])
    end

    it 'does not delete the opening journal, the bank account and the expense account of a loan' do
      id = create_loan

      delete "/journals/#{Loan.find(id).opening_journal_id}", headers: headers_for
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('loan_opening_not_deletable')

      delete "/asset-accounts/#{bank.id}", headers: headers_for
      expect(response).to have_http_status(:unprocessable_content)

      expect(Accounts::AccountUsage.used(element_type: ElementType::EXPENSES, ids: [ interest_account.id ])).to eq(Set[interest_account.id])
    end
  end

  it 'does not count the interest as ordinary spending' do
    id = create_loan(first_payment_month: '2026-12',
                     terms: [ { start_month: '2026-12', annual_rate: 1.2, repayment_type: 'level_payment', monthly_amount: 101_200 } ])
    pay(id, month: '2026-12', date: '2026-12-25', principal: 100_000, interest: 1_200)

    spent = Reports::SpendingPace.new.expenses_total(user_id: user.id, from: Date.new(2026, 12, 1), to: Date.new(2026, 12, 31))
    expect(spent).to eq(0)

    rows = Reports::DailyExpenses.new.list(user_id: user.id, from: Date.new(2026, 12, 1), to: Date.new(2026, 12, 31))
    expect(rows.sole.to_h).to eq(date: Date.new(2026, 12, 25), spent: 0, recurring: 1_200)
  end

  it 'does not change or delete the loan of another user' do
    id = create_loan
    hanako = create(:user, name: 'hanako')
    hanako_bank = create(:asset_account, :mizuho_tamagawa, user: hanako)

    get '/loans', headers: headers_for(hanako)
    expect(body['loans']).to eq([])

    put "/loans/#{id}", params: params_of(bank_account_id: hanako_bank.id).to_json, headers: headers_for(hanako)
    expect(response).to have_http_status(:not_found)
    delete "/loans/#{id}", headers: headers_for(hanako)
    expect(response).to have_http_status(:not_found)

    # 他ユーザーの口座では引き落とせない
    post '/loans', params: params_of.to_json, headers: headers_for(hanako)
    expect(body['error']).to eq('bank_account_not_found')
  end
end
