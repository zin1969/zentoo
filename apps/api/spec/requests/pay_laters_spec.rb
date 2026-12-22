# frozen_string_literal: true

require 'rails_helper'

# 請求書で払う後払い（M52）: サービスの設定・期日・請求・払った登録・使えるお金
RSpec.describe 'Pay later', type: :request do
  let(:user) { create(:user, :masa) }

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:fee) { create(:expense_account, :fee, :common) }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  # 月末締め・翌月 27 日が期日
  let!(:paidy) { create(:liability_account, user: user, liability_type: :pay_later, name: 'Paidy') }
  # 買うごとに請求。期日は買った日から 14 日
  let!(:np) { create(:liability_account, user: user, liability_type: :pay_later, name: 'NP後払い') }

  before do
    create(:pay_later_setting, user: user, liability_account: paidy)
    create(:pay_later_setting, user: user, liability_account: np, billing_type: :per_purchase,
                               cutoff_day: nil, due_day: nil, due_days: 14)
  end

  def body
    JSON.parse(response.body)
  end

  def headers_for(account = user)
    { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(account)}", 'Content-Type' => 'application/json' }
  end

  def buy(date:, amount:, service:, due_date: nil, store: '通販')
    credit = { element_type: 2, payment_method_type: 4, account_id: service.id, amount: amount }
    credit[:due_date] = due_date if due_date
    Journals::InsertJournalEntry.new.insert_journal_entry!(
      journal_data: {
        date: date, user_id: user.id, store_name: store,
        debits: [ { element_type: 5, account_id: food.id, item_name: '服', amount: amount } ],
        credits: [ credit ]
      }
    )
  end

  def due_date_of(journal_id)
    Credit.find_by!(journal_id: journal_id).due_date
  end

  def bills_on(time)
    travel_to(time) { get '/pay-later-bills', headers: headers_for }
    expect(response).to have_http_status(:ok)
    body
  end

  def pay(credit_ids:, date: '2026-11-20', asset: bank, fee: 0, late_fee: 0)
    travel_to(Time.zone.local(2026, 11, 20, 12)) do
      post '/pay-later-payments',
           params: { credit_ids: credit_ids, payment_date: date, asset_account_id: asset.id, fee: fee, late_fee: late_fee }.to_json,
           headers: headers_for
    end
  end

  describe 'services (/pay-later-services)' do
    it 'lists, adds, changes and deletes the services' do
      get '/pay-later-services', headers: headers_for
      expect(body.map { |s| s.slice('name', 'billing_type', 'cutoff_day', 'due_day', 'due_days', 'in_use') }).to eq([
        { 'name' => 'Paidy', 'billing_type' => 'monthly', 'cutoff_day' => 31, 'due_day' => 27, 'due_days' => nil, 'in_use' => false },
        { 'name' => 'NP後払い', 'billing_type' => 'per_purchase', 'cutoff_day' => nil, 'due_day' => nil, 'due_days' => 14,
          'in_use' => false }
      ])

      post '/pay-later-services', params: { name: 'atone', billing_type: 'monthly', cutoff_day: 31, due_day: 10 }.to_json,
                                  headers: headers_for
      expect(response).to have_http_status(:created)
      atone = LiabilityAccount.find(body['id'])
      expect(atone).to have_attributes(liability_type: 'pay_later', name: 'atone')

      put "/pay-later-services/#{atone.id}", params: { name: 'atone', billing_type: 'per_purchase', due_days: 20 }.to_json,
                                             headers: headers_for
      expect(response).to have_http_status(:ok)
      expect(atone.reload.pay_later_setting).to have_attributes(billing_type: 'per_purchase', cutoff_day: nil, due_days: 20)

      delete "/pay-later-services/#{atone.id}", headers: headers_for
      expect(response).to have_http_status(:no_content)
      expect(LiabilityAccount.exists?(atone.id)).to be(false)
    end

    it 'rejects a wrong billing and the deletion of a service in use' do
      post '/pay-later-services', params: { name: 'x', billing_type: 'monthly', cutoff_day: 0, due_day: 27 }.to_json,
                                  headers: headers_for
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to include('Cutoff day must be an integer between 1 and 31')

      buy(date: '2026-10-05', amount: 1_000, service: paidy)
      delete "/pay-later-services/#{paidy.id}", headers: headers_for
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('pay_later_service_in_use')
    end
  end

  describe 'due dates' do
    it 'puts the purchases of a month on the due day of the next month for a monthly service' do
      expect(due_date_of(buy(date: '2026-10-05', amount: 1_000, service: paidy))).to eq(Date.new(2026, 11, 27))
      expect(due_date_of(buy(date: '2026-10-31', amount: 1_000, service: paidy))).to eq(Date.new(2026, 11, 27))
      expect(due_date_of(buy(date: '2026-11-01', amount: 1_000, service: paidy))).to eq(Date.new(2026, 12, 27))
    end

    it 'ignores a given due date for a monthly service' do
      expect(due_date_of(buy(date: '2026-10-05', amount: 1_000, service: paidy, due_date: '2026-10-20')))
        .to eq(Date.new(2026, 11, 27))
    end

    it 'uses the given due date, or the days after the purchase, for a per purchase service' do
      expect(due_date_of(buy(date: '2026-10-05', amount: 1_000, service: np))).to eq(Date.new(2026, 10, 19))
      expect(due_date_of(buy(date: '2026-10-05', amount: 1_000, service: np, due_date: '2026-10-25')))
        .to eq(Date.new(2026, 10, 25))
    end

    it 'rejects a due date before the purchase' do
      expect {
        ActiveRecord::Base.transaction(requires_new: true) do
          buy(date: '2026-10-05', amount: 1_000, service: np, due_date: '2026-10-04')
        end
      }.to raise_error(Journals::InsertJournalEntry::InvalidDueDate)
    end

    it 'shows the due date on the credit of the journal' do
      journal_id = buy(date: '2026-10-05', amount: 1_000, service: np)

      get "/journals/#{journal_id}", headers: headers_for

      expect(body['credits'].sole).to include('due_date' => '2026-10-19', 'pay_later_paid_journal_id' => nil)
      expect(body['pay_later_payment']).to be(false)
    end
  end

  describe 'GET /pay-later-bills' do
    it 'groups a monthly service by the due date and a per purchase service by the purchase' do
      a = buy(date: '2026-10-05', amount: 3_000, service: paidy, store: 'A')
      b = buy(date: '2026-10-20', amount: 2_000, service: paidy, store: 'B')
      c = buy(date: '2026-11-03', amount: 500, service: paidy, store: 'C')
      d = buy(date: '2026-11-10', amount: 1_200, service: np, store: 'D')
      e = buy(date: '2026-11-10', amount: 800, service: np, store: 'E')

      data = bills_on(Time.zone.local(2026, 11, 20, 12))

      expect(data['today']).to eq('2026-11-20')
      expect(data['unpaid_total']).to eq(7_500)
      # 11/24 の NP 2 つ（近い）と 11/27 の Paidy（近い）
      expect(data['soon_total']).to eq(7_000)
      expect(data['bills'].map { |bill| [ bill['service']['name'], bill['due_date'], bill['amount'], bill['status'] ] }).to eq([
        [ 'NP後払い', '2026-11-24', 1_200, 'soon' ],
        [ 'NP後払い', '2026-11-24', 800, 'soon' ],
        [ 'Paidy', '2026-11-27', 5_000, 'soon' ],
        [ 'Paidy', '2026-12-27', 500, 'later' ]
      ])
      expect(data['bills'][2]).to include(
        'billing_type' => 'monthly',
        'credit_ids' => Credit.where(journal_id: [ a, b ]).order(:id).pluck(:id),
        'items' => [
          { 'journal_id' => a, 'journal_date' => '2026-10-05', 'store_name' => 'A', 'amount' => 3_000 },
          { 'journal_id' => b, 'journal_date' => '2026-10-20', 'store_name' => 'B', 'amount' => 2_000 }
        ]
      )
      expect([ c, d, e ]).to all(be_present)
      expect(data['paid']).to eq([])
    end

    it 'marks a bill past the due date as overdue' do
      buy(date: '2026-10-05', amount: 1_000, service: np)

      expect(bills_on(Time.zone.local(2026, 10, 20, 12))['bills'].sole['status']).to eq('overdue')
      expect(bills_on(Time.zone.local(2026, 10, 19, 12))['bills'].sole['status']).to eq('soon')
      expect(bills_on(Time.zone.local(2026, 10, 11, 12))['bills'].sole['status']).to eq('later')
    end

    it "does not show another user's bills" do
      buy(date: '2026-10-05', amount: 1_000, service: np)
      hanako = create(:user)

      travel_to(Time.zone.local(2026, 10, 10, 12)) { get '/pay-later-bills', headers: headers_for(hanako) }

      expect(body['bills']).to eq([])
    end
  end

  describe 'POST /pay-later-payments' do
    let!(:a) { buy(date: '2026-10-05', amount: 3_000, service: paidy) }
    let!(:b) { buy(date: '2026-10-20', amount: 2_000, service: paidy) }
    let(:credit_ids) { Credit.where(journal_id: [ a, b ]).order(:id).pluck(:id) }

    it 'pays the bill from the account with the fees, and moves it to the paid bills' do
      pay(credit_ids: credit_ids, asset: cash, fee: 110, late_fee: 50)

      expect(response).to have_http_status(:created)
      journal = Journal.find(body['journal_id'])
      expect(journal).to have_attributes(journal_dt: Date.new(2026, 11, 20), store_name: 'Paidy')
      expect(journal.debits.map { |d| [ d.element_type.to_i, d.account_id, d.item_name, d.amount.to_i ] }).to contain_exactly(
        [ 2, paidy.id, '後払い', 5_000 ], [ 5, fee.id, '後払いの手数料', 110 ], [ 5, fee.id, '後払いの延滞金', 50 ]
      )
      expect(journal.credits.sole).to have_attributes(account_id: cash.id)
      expect(journal.credits.sole.amount.to_i).to eq(5_160)

      data = bills_on(Time.zone.local(2026, 11, 20, 12))
      expect(data['bills']).to eq([])
      expect(data['paid'].sole).to include(
        'journal_id' => journal.id, 'payment_date' => '2026-11-20', 'service' => { 'id' => paidy.id, 'name' => 'Paidy' },
        'due_date' => '2026-11-27', 'amount' => 5_000, 'fee' => 110, 'late_fee' => 50, 'asset_account_name' => cash.name
      )
      expect(data['paid'].sole['items'].map { |item| item['journal_id'] }).to eq([ a, b ])

      get "/journals/#{journal.id}", headers: headers_for
      expect(body['pay_later_payment']).to be(true)
    end

    it 'does not delete or change a paid purchase, and deleting the payment makes the bill unpaid again' do
      pay(credit_ids: credit_ids)
      payment_id = body['journal_id']

      delete "/journals/#{a}", headers: headers_for
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('pay_later_already_paid')

      delete "/journals/#{payment_id}", headers: headers_for
      expect(response).to have_http_status(:no_content)
      expect(bills_on(Time.zone.local(2026, 11, 20, 12))['bills'].sole['amount']).to eq(5_000)
    end

    it 'refuses a paid bill, bills of two services and the bill of another user' do
      np_credit = Credit.find_by!(journal_id: buy(date: '2026-10-05', amount: 1_000, service: np)).id

      pay(credit_ids: credit_ids + [ np_credit ])
      expect(response).to have_http_status(:not_found)
      expect(body['error']).to eq('pay_later_bill_not_found')

      pay(credit_ids: credit_ids)
      pay(credit_ids: credit_ids)
      expect(response).to have_http_status(:not_found)
      expect(body['error']).to eq('pay_later_bill_not_found')

      hanako = create(:user)
      hanako_cash = create(:asset_account, :cash, user: hanako)
      travel_to(Time.zone.local(2026, 11, 20, 12)) do
        post '/pay-later-payments',
             params: { credit_ids: [ np_credit ], payment_date: '2026-11-20', asset_account_id: hanako_cash.id }.to_json,
             headers: headers_for(hanako)
      end
      expect(response).to have_http_status(:not_found)
      expect(Credit.find(np_credit).pay_later_paid_journal_id).to be_nil
    end

    it 'refuses an account that cannot pay and wrong amounts' do
      securities = create(:asset_account, :securities, user: user)

      pay(credit_ids: credit_ids, asset: securities)
      expect(response).to have_http_status(:not_found)
      expect(body['error']).to eq('asset_account_not_found')

      pay(credit_ids: credit_ids, fee: -1)
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to include('Fee must be an integer between 0 and 2147483647')
    end
  end

  describe 'GET /available-money' do
    it 'subtracts the unpaid bills due by the end of the period' do
      create(:equity_account, :original_deposit, :common)
      Journals::CreateOpeningAsset.new.create_opening_asset_balance!(
        journal_date: Date.new(2026, 11, 1), asset_type: ElementType.new(ElementType::ASSETS),
        asset_account_id: bank.id, amount: Amount.new(50_000), user_id: user.id
      )
      buy(date: '2026-10-05', amount: 5_000, service: paidy)
      buy(date: '2026-11-03', amount: 500, service: paidy)
      buy(date: '2026-11-01', amount: 1_200, service: np)

      travel_to(Time.zone.local(2026, 11, 20, 12)) { get '/available-money', headers: headers_for }

      # 期間は月末まで。11/15 の NP（過ぎた）と 11/27 の Paidy は引き、12/27 の Paidy は引かない
      expect(body['pay_later']).to eq(
        'total' => 6_200,
        'items' => [
          { 'service' => { 'id' => np.id, 'name' => 'NP後払い' }, 'due_date' => '2026-11-15', 'amount' => 1_200, 'status' => 'overdue' },
          { 'service' => { 'id' => paidy.id, 'name' => 'Paidy' }, 'due_date' => '2026-11-27', 'amount' => 5_000, 'status' => 'soon' }
        ]
      )
      expect(body['available']).to eq(50_000 - 6_200)
    end
  end
end
