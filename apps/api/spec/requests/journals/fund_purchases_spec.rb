# frozen_string_literal: true

require 'rails_helper'

# 投資信託・iDeCo の積立（M22）: 積立をまとめて登録（POST /fund-purchases）、画面の初期値（GET /fund-purchases/latest）、
# 投資の口座の区分（株式・投資信託・年金）と株の機能の関係
RSpec.describe 'Fund purchases', type: :request do
  let(:user) { create(:user, :masa) }
  let(:headers) do
    {
      'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}",
      'Content-Type' => 'application/json'
    }
  end

  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:securities) { create(:asset_account, :securities, user: user) }
  let!(:world) { create(:asset_account, :nisa, name: 'NISA 全世界株式', user: user) }
  let!(:sp500) { create(:asset_account, :nisa, name: 'NISA S&P500', user: user) }
  let!(:ideco) { create(:asset_account, :ideco, name: 'iDeCo 先進国株式', user: user) }
  let!(:toyota) { create(:asset_account, :toyota, user: user) }

  def body
    JSON.parse(response.body)
  end

  def purchase(from: securities, purchases: [ [ world, 20_000 ], [ sp500, 13_333 ] ], date: '2026-12-01')
    post '/fund-purchases',
         params: { journal_date: date, from_account_id: from.id,
                   purchases: purchases.map { |fund, amount| { account_id: fund.id, amount: amount } } }.to_json,
         headers: headers
  end

  def balances
    get '/account-balances', params: { date: '2026-12-31' }, headers: headers
    JSON.parse(response.body)['assets'].to_h { |a| [ a['account_id'], a['balance'] ] }
  end

  describe 'POST /fund-purchases' do
    it 'creates a transfer to each fund with the amount only' do
      purchase

      expect(response).to have_http_status(:created)
      expect(body['next_token']).to be_present
      journals = Journal.find(body['journal_ids'])
      expect(journals.map(&:store_name)).to eq([ '積立 NISA 全世界株式', '積立 NISA S&P500' ])
      expect(journals.map { |j| [ j.debits.sole.account_id, j.debits.sole.amount.to_i, j.debits.sole.shares ] })
        .to eq([ [ world.id, 20_000, nil ], [ sp500.id, 13_333, nil ] ])
      expect(journals.map { |j| j.credits.sole.account_id }.uniq).to eq([ securities.id ])
      expect(balances.values_at(securities.id, world.id, sp500.id)).to eq([ -33_333, 20_000, 13_333 ])

      get '/monthly-expenses', params: { month: '2026-12' }, headers: headers
      expect(JSON.parse(response.body)['total']).to eq(0)
    end

    it 'buys iDeCo funds from a bank account, and the transfers can be edited one by one' do
      purchase(from: bank, purchases: [ [ ideco, 23_000 ] ])
      journal_id = body['journal_ids'].sole

      put "/transfer-journals/#{journal_id}",
          params: { journal_date: '2026-12-01', from_type: 'asset', from_account_id: bank.id, to_account_id: ideco.id,
                    amount: 20_000, description: '積立 iDeCo 先進国株式' }.to_json,
          headers: headers

      expect(response).to have_http_status(:ok)
      expect(balances[ideco.id]).to eq(20_000)
    end

    it 'returns 404 and registers nothing for a source or a fund that cannot be used' do
      purchase(from: cash)
      expect(response).to have_http_status(:not_found)
      expect(body).to include('error' => 'from_account_not_found')
      expect(body['next_token']).to be_present

      purchase(purchases: [ [ world, 1_000 ], [ toyota, 1_000 ] ])
      expect(body['error']).to eq('fund_account_not_found')

      purchase(purchases: [ [ world, 1_000 ], [ create(:asset_account, :nisa, user: create(:user)), 1_000 ] ])
      expect(body['error']).to eq('fund_account_not_found')
      expect(Journal.count).to eq(0)
    end

    it 'returns 422 with errors for an invalid request' do
      post '/fund-purchases', params: { purchases: [] }.to_json, headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to contain_exactly(
        "Journal date can't be blank",
        'From account must be a positive integer',
        'Purchases must be 1 to 30 items of a fund account id and an amount (1 or more)'
      )

      purchase(purchases: [ [ world, 0 ] ])
      expect(body['errors']).to eq([ 'Purchases must be 1 to 30 items of a fund account id and an amount (1 or more)' ])

      purchase(purchases: [ [ world, 1 ], [ world, 2 ] ])
      expect(body['errors']).to eq([ 'Purchases must not repeat the same fund account' ])
    end

    it 'returns 401 without a token' do
      post '/fund-purchases', params: {}.to_json, headers: { 'Content-Type' => 'application/json' }

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /fund-purchases/latest' do
    it 'returns the fund accounts with the last amount and the last source' do
      create(:equity_account, :original_deposit, :common)
      post '/asset-opening-journals',
           params: { journal_date: '2026-11-30', asset_type: 1, asset_account_id: world.id, amount: 500_000 }.to_json,
           headers: headers
      purchase(date: '2026-11-01', purchases: [ [ world, 10_000 ] ])
      purchase(date: '2026-12-01', purchases: [ [ world, 20_000 ], [ sp500, 13_333 ] ])
      purchase(date: '2026-11-15', from: bank, purchases: [ [ ideco, 23_000 ] ])

      get '/fund-purchases/latest', headers: headers

      expect(response).to have_http_status(:ok)
      expect(body).to eq(
        'from_account_id' => securities.id,
        'funds' => [
          { 'account_id' => world.id, 'account_name' => 'NISA 全世界株式', 'last_amount' => 20_000, 'last_date' => '2026-12-01' },
          { 'account_id' => sp500.id, 'account_name' => 'NISA S&P500', 'last_amount' => 13_333, 'last_date' => '2026-12-01' },
          { 'account_id' => ideco.id, 'account_name' => 'iDeCo 先進国株式', 'last_amount' => 23_000, 'last_date' => '2026-11-15' }
        ]
      )
    end

    it 'returns no amounts before the first purchase' do
      get '/fund-purchases/latest', headers: headers

      expect(body['from_account_id']).to be_nil
      expect(body['funds'].map { |fund| fund['last_amount'] }).to eq([ nil, nil, nil ])
    end
  end

  describe 'funds and stock features' do
    before { create(:equity_account, :original_deposit, :common) }

    it 'does not take shares for a fund account and leaves funds out of the stock screens' do
      post '/asset-opening-journals',
           params: { journal_date: '2026-11-30', asset_type: 1, asset_account_id: world.id, amount: 100_000, shares: 10 }.to_json,
           headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('shares_require_investment_account')

      post '/stock-trades',
           params: { trade_type: 'buy', journal_date: '2026-12-01', stock_account_id: world.id,
                     securities_account_id: securities.id, shares: 1, amount: 1_000 }.to_json,
           headers: headers
      expect(response).to have_http_status(:not_found)
      expect(body['error']).to eq('stock_account_not_found')

      post '/stock-trades',
           params: { trade_type: 'buy', journal_date: '2026-12-01', stock_account_id: toyota.id,
                     securities_account_id: securities.id, shares: 100, amount: 250_000 }.to_json,
           headers: headers
      expect(response).to have_http_status(:created)

      get '/stock-holdings', params: { date: '2026-12-31' }, headers: headers
      expect(body['holdings'].map { |holding| holding['account_id'] }).to eq([ toyota.id ])
    end
  end
end
