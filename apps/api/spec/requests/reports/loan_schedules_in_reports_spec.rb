# frozen_string_literal: true

require 'rails_helper'

# ローンの返済の予定（M55）を、通帳・残高不足の警告・使えるお金に入れる
RSpec.describe 'Loan schedules in the reports', type: :request do
  let(:user) { create(:user, :masa) }

  let!(:interest_account) { create(:expense_account, :common, name: 'ローンの利息') }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }

  before do
    create(:equity_account, :original_deposit, :common)
    Journals::CreateOpeningAsset.new.create_opening_asset_balance!(
      journal_date: Date.new(2026, 12, 26), asset_type: ElementType.new(ElementType::ASSETS),
      asset_account_id: bank.id, amount: Amount.new(100_000), user_id: user.id
    )
  end

  def headers_for
    { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}", 'Content-Type' => 'application/json' }
  end

  # 年 1.2%（月 0.1%）・毎月 101,200 円・12 回・27 日。予定は 1/27（水）、3/1（2/27 は土曜）、3/29（3/27 は土曜）
  def create_loan(rate_fixed_until: nil)
    travel_to(Time.zone.local(2026, 12, 26, 12)) do
      post '/loans', headers: headers_for, params: {
        name: '住宅ローン', bank_account_id: bank.id, interest_expense_account_id: interest_account.id, payment_day: 27,
        first_payment_month: '2027-01', payment_count: 12, principal: 1_200_000, opening_date: '2026-12-26',
        terms: [ { start_month: '2027-01', annual_rate: 1.2, rate_fixed_until: rate_fixed_until,
                   repayment_type: 'level_payment', monthly_amount: 101_200, bonus_months: [], bonus_amount: 0 } ]
      }.to_json
    end
    expect(response).to have_http_status(:created), response.body
    JSON.parse(response.body)['id']
  end

  def pay_first(loan_id)
    travel_to(Time.zone.local(2027, 1, 20, 12)) do
      post '/loan-payments', headers: headers_for, params: {
        loan_id: loan_id, payment_month: '2027-01', payment_date: '2027-01-27', principal: 100_000, interest: 1_200
      }.to_json
    end
    expect(response).to have_http_status(:created), response.body
  end

  def get_on(date, path, params = {})
    travel_to(Time.zone.local(*date, 12)) { get path, params: params, headers: headers_for }
    expect(response).to have_http_status(:ok), response.body
    JSON.parse(response.body)
  end

  def ledger_on(date, account: bank, from: '2026-12-26', to: '2027-03-10')
    get_on(date, "/bank-account-ledgers/#{account.id}", from: from, to: to)['entries']
  end

  def summary(entries)
    entries.map { |entry| entry.values_at('row_type', 'date', 'balance') }
  end

  describe 'GET /bank-account-ledgers/:id' do
    it 'puts the planned payments of the loan into the balance' do
      loan_id = create_loan
      entries = ledger_on([ 2027, 1, 20 ])

      expect(summary(entries)).to eq([
        [ 'carried_over', '2026-12-25', 0 ],
        [ 'journal', '2026-12-26', 100_000 ],
        [ 'loan', '2027-01-27', -1_200 ],
        [ 'loan', '2027-03-01', -102_400 ]
      ])
      expect(entries[1]['loan_id']).to be_nil
      expect(entries[2]).to include(
        'description' => '住宅ローン（ローンの予定）', 'deposit' => 0, 'withdrawal' => 101_200, 'scheduled' => true,
        'loan_id' => loan_id, 'card_account_id' => nil, 'journal_ids' => [], 'items' => [],
        'planned_date' => '2027-01-27', 'overdue' => false
      )
    end

    it 'puts a payment that has passed without being registered on today' do
      create_loan

      expect(ledger_on([ 2027, 2, 2 ]).find { |entry| entry['row_type'] == 'loan' }).to include(
        'date' => '2027-02-02', 'planned_date' => '2027-01-27', 'overdue' => true, 'scheduled' => true
      )
    end

    it 'stops planning a payment once it is registered' do
      pay_first(create_loan)

      expect(summary(ledger_on([ 2027, 1, 20 ])).last(2)).to eq([
        [ 'journal', '2027-01-27', -1_200 ],
        [ 'loan', '2027-03-01', -102_400 ]
      ])
    end

    it 'carries over the planned payments before the period' do
      create_loan

      expect(summary(ledger_on([ 2027, 1, 20 ], from: '2027-02-01'))).to eq([
        [ 'carried_over', '2027-01-31', -1_200 ],
        [ 'loan', '2027-03-01', -102_400 ]
      ])
    end

    it 'marks the payments after the fixed rate period as estimated' do
      create_loan(rate_fixed_until: '2027-01')

      expect(ledger_on([ 2027, 1, 20 ]).last(2).map { |entry| entry['description'] })
        .to eq([ '住宅ローン（ローンの予定）', '住宅ローン（ローンの見込み）' ])
    end

    it 'does not plan the payments of another account' do
      create_loan
      other = create(:asset_account, :mizuho_tamagawa, user: user)

      expect(ledger_on([ 2027, 1, 20 ], account: other).map { |entry| entry['row_type'] }).to eq([ 'carried_over' ])
    end
  end

  describe 'GET /balance-shortfalls' do
    it 'warns on the day a planned payment runs the balance short' do
      create_loan

      expect(get_on([ 2027, 1, 20 ], '/balance-shortfalls')['shortfalls']).to eq([
        {
          'account' => { 'id' => bank.id, 'name' => '三菱UFJ銀行 用賀出張所' },
          'date' => '2027-01-27', 'balance' => -1_200, 'shortfall' => 1_200,
          'withdrawals' => [
            { 'row_type' => 'loan', 'description' => '住宅ローン（ローンの予定）', 'amount' => 101_200, 'card_account_id' => nil }
          ]
        }
      ])
    end
  end

  describe 'GET /available-money' do
    it 'subtracts only the payments in the period, not the balance of the loan' do
      loan_id = create_loan
      body = get_on([ 2027, 1, 20 ], '/available-money')

      expect(body['end_date']).to eq('2027-01-31')
      expect(body['loans']).to eq(
        'total' => 101_200,
        'items' => [ { 'loan_id' => loan_id, 'name' => '住宅ローン', 'date' => '2027-01-27', 'amount' => 101_200, 'overdue' => false } ]
      )
      expect(body['cards']['total']).to eq(0)
      expect(body['available']).to eq(-1_200)
    end

    it 'keeps the same available money after the payment is registered' do
      pay_first(create_loan)
      body = get_on([ 2027, 1, 20 ], '/available-money')

      expect(body['loans']).to eq('total' => 0, 'items' => [])
      expect(body['available']).to eq(-1_200)
    end

    it 'subtracts a payment that has passed without being registered' do
      create_loan
      body = get_on([ 2027, 2, 2 ], '/available-money')

      expect(body['loans']['items'].sole).to include('date' => '2027-01-27', 'overdue' => true)
      expect(body['available']).to eq(-1_200)
    end
  end
end
