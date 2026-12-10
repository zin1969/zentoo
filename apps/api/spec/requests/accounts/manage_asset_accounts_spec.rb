# frozen_string_literal: true

require 'rails_helper'

# 口座の追加・変更・削除（POST /asset-accounts、PUT・DELETE /asset-accounts/:id）
RSpec.describe 'Managing asset accounts', type: :request do
  let(:user) { create(:user, :masa) }
  let(:headers) do
    {
      'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}",
      'Content-Type' => 'application/json'
    }
  end

  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:expense) { create(:expense_account, :eating_out, :common) }

  def body
    JSON.parse(response.body)
  end

  def listed
    get '/asset-accounts', headers: headers
    body.to_h { |account| [ account['id'], account ] }
  end

  def pay_with(account)
    Journals::InsertJournalEntry.new.insert_journal_entry!(
      journal_data: {
        date: '2026-10-20', user_id: user.id, store_name: 'Aquavit 001',
        debits: [ { element_type: 5, account_id: expense.id, item_name: 'バー', amount: 1_000 } ],
        credits: [ { element_type: 1, payment_method_type: 1, account_id: account.id, amount: 1_000 } ]
      }
    )
  end

  describe 'GET /asset-accounts' do
    it 'tells which accounts are in use by journals or as a card bank account' do
      suica = create(:asset_account, :suica, user: user)
      pay_with(cash)
      create(:credit_card, :tcard, user: user, liability_account: create(:liability_account, :tcard, user: user),
                                   bank_account: bank)

      expect(listed.transform_values { |account| account['in_use'] })
        .to eq(cash.id => true, bank.id => true, suica.id => false)
    end
  end

  describe 'POST /asset-accounts' do
    def post_account(params)
      post '/asset-accounts', params: params.to_json, headers: headers
    end

    it 'returns 201 with the new id and a next token, and the account can be used' do
      post_account(name: ' みずほ銀行 玉川支店 ', asset_type: 2)

      expect(response).to have_http_status(:created)
      expect(body['next_token']).to be_present

      account = AssetAccount.find(body['id'])
      expect([ account.user_id, account.name, account.asset_type ]).to eq([ user.id, 'みずほ銀行 玉川支店', 'deposit' ])
      expect(listed[account.id]).to include('payment_method_type' => 2, 'in_use' => false)
    end

    it 'returns 422 for a duplicate name, but allows the name of another user' do
      post_account(name: '三菱UFJ銀行 用賀出張所', asset_type: 2)
      expect(response).to have_http_status(:unprocessable_content)
      expect(body).to include('error' => 'duplicate_account_name')
      expect(body['next_token']).to be_present

      create(:asset_account, :suica, user: create(:user))
      post_account(name: 'Suica', asset_type: 3)
      expect(response).to have_http_status(:created)
    end

    it 'creates a securities account and investment accounts with their kind' do
      post_account(name: '証券口座', asset_type: 4, investment_kind: 1)
      securities_id = body['id']
      post_account(name: '積立 NISA', asset_type: 5, investment_kind: 2)
      nisa_id = body['id']
      post_account(name: 'トヨタ 7203', asset_type: 5, investment_kind: 1)
      toyota_id = body['id']

      expect(AssetAccount.find(securities_id).attributes.values_at('asset_type', 'investment_kind')).to eq([ 'securities', nil ])
      expect(AssetAccount.find(nisa_id).attributes.values_at('asset_type', 'investment_kind')).to eq([ 'investment', 'fund' ])
      expect(listed[securities_id]).to include('payment_method_type' => 4, 'investment_kind' => nil)
      expect(listed[nisa_id]).to include('payment_method_type' => 5, 'investment_kind' => 2)
      expect(listed[toyota_id]).to include('investment_kind' => 1)
    end

    it 'creates a point account that can pay for shopping' do
      post_account(name: 'ドトール ポイント', asset_type: 7)

      expect(response).to have_http_status(:created)
      point = AssetAccount.find(body['id'])
      expect(point.asset_type).to eq('point')
      expect(listed[point.id]).to include('payment_method_type' => 7, 'investment_kind' => nil)

      Journals::InsertJournalEntry.new.insert_journal_entry!(
        journal_data: {
          date: '2026-12-08', user_id: user.id, store_name: 'ドトール',
          debits: [ { element_type: 5, account_id: expense.id, item_name: 'コーヒー', amount: 300 } ],
          credits: [ { element_type: 1, payment_method_type: 7, account_id: point.id, amount: 300 } ]
        }
      )
      expect(listed[point.id]['in_use']).to be(true)
    end

    it 'returns 422 for an investment account without a kind' do
      post_account(name: '積立 NISA', asset_type: 5)

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to eq([ 'Investment kind must be 1 (stock) or 2 (fund) for an investment account' ])
    end

    it 'changes the kind, but not to a fund while the account has shares' do
      create(:equity_account, :original_deposit, :common)
      stock = create(:asset_account, :toyota, user: user)
      fund = create(:asset_account, :nisa, user: user)

      put "/asset-accounts/#{fund.id}", params: { name: '積立 NISA', asset_type: 5, investment_kind: 1 }.to_json,
                                        headers: headers
      expect(response).to have_http_status(:ok)
      expect(fund.reload.investment_kind).to eq('stock')

      post '/asset-opening-journals',
           params: { journal_date: '2026-11-30', asset_type: 1, asset_account_id: stock.id, amount: 1_000, shares: 1 }.to_json,
           headers: headers
      put "/asset-accounts/#{stock.id}", params: { name: 'トヨタ 7203', asset_type: 5, investment_kind: 2 }.to_json,
                                         headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('asset_account_has_shares')
      expect(stock.reload.investment_kind).to eq('stock')
    end

    # 取り置き額（M47）
    it 'creates an account with a reserved amount, and ignores it for a type that cannot reserve' do
      post_account(name: 'みずほ銀行 玉川支店', asset_type: 2, reserved_amount: 450_000)
      bank_id = body['id']
      post_account(name: '証券口座', asset_type: 4, reserved_amount: 1_000)
      securities_id = body['id']

      expect(listed[bank_id]).to include('reserved_amount' => 450_000)
      expect(listed[securities_id]).to include('reserved_amount' => 0)
      expect(listed[cash.id]).to include('reserved_amount' => 0)
    end

    it 'returns 422 for a negative or non-integer reserved amount' do
      post_account(name: 'みずほ銀行 玉川支店', asset_type: 2, reserved_amount: -1)
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to eq([ 'Reserved amount must be an integer between 0 and 2000000000' ])

      post_account(name: 'みずほ銀行 玉川支店', asset_type: 2, reserved_amount: '1000')
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'returns 422 for a second cash account' do
      post_account(name: 'へそくり', asset_type: 1)

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('cash_account_already_exists')
    end

    it 'returns 422 with errors for a blank name or an unknown type' do
      post_account(name: ' ', asset_type: 8)

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to contain_exactly("Name can't be blank", 'Asset type must be 1 (cash), 2 (deposit), 3 (e_money), 4 (securities), 5 (investment), 6 (receivable) or 7 (point)')
    end
  end

  describe 'PUT /asset-accounts/:id' do
    def put_account(account, params)
      put "/asset-accounts/#{account.id}", params: params.to_json, headers: headers
    end

    it 'renames an account in use' do
      pay_with(cash)

      put_account(cash, name: 'お財布', asset_type: 1)

      expect(response).to have_http_status(:ok)
      expect(body).to include('id' => cash.id)
      expect(body['next_token']).to be_present
      expect(cash.reload.name).to eq('お財布')
    end

    it 'sets the reserved amount, keeps it when omitted, and clears it for a type that cannot reserve' do
      put_account(cash, name: '現金', asset_type: 1, reserved_amount: 300_000)
      expect(response).to have_http_status(:ok)
      expect(cash.reload.reserved_amount).to eq(300_000)

      put_account(cash, name: 'お財布', asset_type: 1)
      expect(cash.reload.reserved_amount).to eq(300_000)

      suica = create(:asset_account, :suica, user: user, reserved_amount: 5_000)
      put_account(suica, name: 'Suica', asset_type: 4)
      expect(suica.reload.reserved_amount).to eq(0)
    end

    it 'changes the type of an unused account' do
      suica = create(:asset_account, :suica, user: user)

      put_account(suica, name: 'Suica', asset_type: 2)

      expect(response).to have_http_status(:ok)
      expect(suica.reload.asset_type).to eq('deposit')
    end

    it 'returns 422 when changing the type of an account in use' do
      pay_with(cash)

      put_account(cash, name: '現金', asset_type: 3)

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('asset_account_in_use')
      expect(cash.reload.asset_type).to eq('cash')
    end

    it "returns 422 for a name used by another of the user's accounts" do
      put_account(cash, name: '三菱UFJ銀行 用賀出張所', asset_type: 1)

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('duplicate_account_name')
    end

    it 'keeps the same name without a duplicate error' do
      put_account(bank, name: '三菱UFJ銀行 用賀出張所', asset_type: 2)

      expect(response).to have_http_status(:ok)
    end

    it "returns 404 for another user's account" do
      other = create(:asset_account, :suica, user: create(:user))

      put_account(other, name: 'Suica', asset_type: 3)

      expect(response).to have_http_status(:not_found)
      expect(body['error']).to eq('asset_account_not_found')
    end
  end

  describe 'DELETE /asset-accounts/:id' do
    it 'returns 204 and deletes an unused account' do
      suica = create(:asset_account, :suica, user: user)

      delete "/asset-accounts/#{suica.id}", headers: headers

      expect(response).to have_http_status(:no_content)
      expect(response.headers['X-Next-Token']).to be_present
      expect(AssetAccount.exists?(suica.id)).to be(false)
    end

    it 'returns 422 for an account used by a journal' do
      pay_with(cash)

      delete "/asset-accounts/#{cash.id}", headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('asset_account_in_use')
      expect(AssetAccount.exists?(cash.id)).to be(true)
    end

    it 'returns 422 for the bank account of a card' do
      create(:credit_card, :tcard, user: user, liability_account: create(:liability_account, :tcard, user: user),
                                   bank_account: bank)

      delete "/asset-accounts/#{bank.id}", headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(AssetAccount.exists?(bank.id)).to be(true)
    end

    it "returns 404 for another user's account" do
      other = create(:asset_account, :suica, user: create(:user))

      delete "/asset-accounts/#{other.id}", headers: headers

      expect(response).to have_http_status(:not_found)
      expect(AssetAccount.exists?(other.id)).to be(true)
    end
  end

  it 'returns 401 without a token' do
    post '/asset-accounts', params: { name: 'x', asset_type: 3 }.to_json, headers: { 'Content-Type' => 'application/json' }

    expect(response).to have_http_status(:unauthorized)
  end
end
