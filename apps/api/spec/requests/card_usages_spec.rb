# frozen_string_literal: true

require 'rails_helper'

# カードの使用額と取り分け（M23）: GET /card-usages、POST /card-set-asides
RSpec.describe 'Card usages and set-asides', type: :request do
  let(:user) { create(:user, :masa) }
  let(:headers) do
    {
      'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}",
      'Content-Type' => 'application/json'
    }
  end

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:mizuho) { create(:asset_account, :mizuho_tamagawa, user: user) }
  let!(:suica) { create(:asset_account, :suica, user: user) }
  let!(:tcard) { create(:liability_account, :tcard, user: user) }
  let!(:paypay) { create(:liability_account, :paypay, user: user) }

  before do
    create(:equity_account, :original_deposit, :common)
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank)
    # カードごとに引き落とし口座が違う
    create(:credit_card, :paypay, user: user, liability_account: paypay, bank_account: mizuho)

    buy('2026-11-20', 400, card: tcard) # 前の週
    buy('2026-11-24', 3_000, card: tcard)
    buy('2026-11-25', 1_000, card: paypay)
    buy('2026-11-25', 800, card: nil) # 現金払いは入らない
    buy('2026-11-29', 2_000, card: tcard) # 日曜まで
    buy('2026-11-30', 700, card: tcard) # 次の週
    # カードから電子マネーへのチャージも使用額
    post '/transfer-journals',
         params: { journal_date: '2026-11-26', from_type: 'credit_card', from_account_id: tcard.id,
                   to_account_id: suica.id, amount: 500 }.to_json,
         headers: headers
    # 開始負債（それまでの未払い）は使用額に入れない
    post '/liability-opening-journals',
         params: { journal_date: '2026-11-27', liability_account_id: tcard.id, amount: 50_000,
                   payment_date: '2026-12-28' }.to_json,
         headers: headers
  end

  def buy(date, amount, card:)
    credit = card ? { element_type: 2, payment_method_type: 3, account_id: card.id } : { element_type: 1, payment_method_type: 1, account_id: cash.id }

    Journals::InsertJournalEntry.new.insert_journal_entry!(journal_data: {
      date: date, store_name: '店', user_id: user.id,
      debits: [ { element_type: 5, account_id: food.id, item_name: '品目', amount: amount } ],
      credits: [ credit.merge(amount: amount) ]
    })
  end

  def body
    JSON.parse(response.body)
  end

  def usage(date)
    get '/card-usages', params: { date: date }, headers: headers
    body
  end

  def set_aside(overrides = {})
    post '/card-set-asides',
         params: { week_date: '2026-11-23', journal_date: '2026-12-01', from_account_id: cash.id,
                   to_account_id: bank.id, amount: 6_500 }.merge(overrides).to_json,
         headers: headers
  end

  describe 'GET /card-usages' do
    it 'returns the usage of each card in the week from Monday to Sunday, grouped by the debit account' do
      result = usage('2026-11-26')

      tcard_row = { 'account_id' => tcard.id, 'account_name' => tcard.name, 'amount' => 5_500, 'bank_account_id' => bank.id }
      paypay_row = { 'account_id' => paypay.id, 'account_name' => 'PayPay', 'amount' => 1_000, 'bank_account_id' => mizuho.id }

      expect(response).to have_http_status(:ok)
      expect(result).to include(
        'week_start' => '2026-11-23', 'week_end' => '2026-11-29',
        'banks' => [
          { 'account_id' => bank.id, 'account_name' => bank.name, 'usage' => 5_500, 'set_aside' => 0, 'remaining' => 5_500,
            'previous_remaining' => 400, 'cards' => [ tcard_row ] },
          { 'account_id' => mizuho.id, 'account_name' => mizuho.name, 'usage' => 1_000, 'set_aside' => 0,
            'remaining' => 1_000, 'previous_remaining' => 0, 'cards' => [ paypay_row ] }
        ],
        'cards' => [ tcard_row, paypay_row ],
        'usage_total' => 6_500, 'set_asides' => [], 'set_aside_total' => 0, 'remaining' => 6_500,
        'previous_remaining' => 400,
        # はじめは、出す元が現金、入れる先はまだ取り分けていない額がいちばん多い引き落とし口座
        'defaults' => { 'from_account_id' => cash.id, 'to_account_id' => bank.id }
      )
    end

    it 'returns 422 for an invalid date and 401 without a token' do
      get '/card-usages', params: { date: '2026-11-31' }, headers: headers
      expect(response).to have_http_status(:unprocessable_content)

      get '/card-usages'
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /card-set-asides' do
    it 'deposits cash into each debit account for the week and leaves nothing to set aside' do
      set_aside(amount: 5_500)

      expect(response).to have_http_status(:created)
      expect(body['next_token']).to be_present
      journal = Journal.find(body['journal_id'])
      expect(journal.store_name).to eq('カードの取り分け 11/23〜11/29')
      expect([ journal.debits.sole.account_id, journal.credits.sole.account_id ]).to eq([ bank.id, cash.id ])

      result = usage('2026-11-29')
      expect(result).to include('set_aside_total' => 5_500, 'remaining' => 1_000)
      expect(result['banks'].map { |b| b.values_at('account_id', 'set_aside', 'remaining') })
        .to eq([ [ bank.id, 5_500, 0 ], [ mizuho.id, 0, 1_000 ] ])
      expect(result['set_asides']).to eq([
        { 'journal_id' => journal.id, 'journal_date' => '2026-12-01', 'amount' => 5_500,
          'from_account_name' => '現金', 'to_account_id' => bank.id, 'to_account_name' => bank.name }
      ])
      # 入れる先の初期値は、まだ残っている口座
      expect(result['defaults']).to eq('from_account_id' => cash.id, 'to_account_id' => mizuho.id)

      set_aside(to_account_id: mizuho.id, amount: 1_000)
      expect(usage('2026-11-29')['remaining']).to eq(0)

      # 次の週: 前の週までの残りは 400（その前の週の tcard の分）
      next_week = usage('2026-11-30')
      expect(next_week).to include('usage_total' => 700, 'previous_remaining' => 400)
      expect(next_week['banks'].map { |b| b.values_at('account_id', 'previous_remaining') })
        .to eq([ [ bank.id, 400 ], [ mizuho.id, 0 ] ])
    end

    it 'does not count a deposit registered from the transfer screen' do
      post '/transfer-journals',
           params: { journal_date: '2026-12-01', from_type: 'asset', from_account_id: cash.id, to_account_id: bank.id,
                     amount: 6_500 }.to_json,
           headers: headers

      expect(usage('2026-11-26')['remaining']).to eq(6_500)
    end

    it 'keeps the record when the transfer is edited and drops it when the transfer is deleted' do
      set_aside(amount: 6_000)
      journal_id = body['journal_id']

      put "/transfer-journals/#{journal_id}",
          params: { journal_date: '2026-12-01', from_type: 'asset', from_account_id: cash.id, to_account_id: bank.id,
                    amount: 6_500, description: 'カードの取り分け 11/23〜11/29' }.to_json,
          headers: headers
      new_id = body['journal_id']
      expect(CardSetAside.sole.attributes.values_at('journal_id', 'week_start')).to eq([ new_id, Date.new(2026, 11, 23) ])
      expect(usage('2026-11-26')['remaining']).to eq(0)

      delete "/journals/#{new_id}", headers: headers
      expect(CardSetAside.count).to eq(0)
      expect(usage('2026-11-26')['remaining']).to eq(6_500)
    end

    it 'uses the last set-aside accounts as the defaults when nothing is left to set aside' do
      set_aside(to_account_id: mizuho.id, amount: 1_000)
      set_aside(amount: 5_500)

      # 次の週は tcard の 700 が残るので、その引き落とし口座
      expect(usage('2026-11-30')['defaults']).to eq('from_account_id' => cash.id, 'to_account_id' => bank.id)
      # 取り分けの済んだ週は、前回の口座
      expect(usage('2026-11-26')['defaults']).to eq('from_account_id' => cash.id, 'to_account_id' => bank.id)
    end

    it 'returns 404 for a destination that is not a deposit account of the user' do
      set_aside(to_account_id: suica.id)
      expect(response).to have_http_status(:not_found)
      expect(body).to include('error' => 'to_account_not_found')
      expect(body['next_token']).to be_present

      set_aside(to_account_id: create(:asset_account, :mufg_yoga, user: create(:user)).id)
      expect(body['error']).to eq('to_account_not_found')

      set_aside(from_account_id: bank.id)
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('same_account')
      expect(CardSetAside.count).to eq(0)
    end

    it 'returns 422 with errors for an invalid request' do
      post '/card-set-asides', params: { amount: 0 }.to_json, headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to contain_exactly(
        "Week date can't be blank",
        "Journal date can't be blank",
        'From account must be an integer between 1 and 2147483647',
        'To account must be an integer between 1 and 2147483647',
        'Amount must be an integer between 1 and 2147483647'
      )
    end
  end
end
