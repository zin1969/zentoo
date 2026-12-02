# frozen_string_literal: true

require 'rails_helper'

# カードの週ごとの使用額（M24）: GET /card-usages
RSpec.describe 'GET /card-usages', type: :request do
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
  let!(:jal) { create(:liability_account, :jal, user: user) }
  let!(:paypay) { create(:liability_account, :paypay, user: user) }
  # 引き落とし設定の無いカード
  let!(:no_setting) { create(:liability_account, name: '設定なしカード', liability_type: :credit_card, user: user) }

  before do
    create(:equity_account, :original_deposit, :common)
    # カードごとに引き落とし口座が違う（tcard と JAL は三菱UFJ、PayPay はみずほ）
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank)
    create(:credit_card, :jal, user: user, liability_account: jal, bank_account: bank)
    create(:credit_card, :paypay, user: user, liability_account: paypay, bank_account: mizuho)

    buy('2026-11-22', 400, card: tcard) # 前の週（日曜）
    buy('2026-11-23', 3_000, card: tcard) # 月曜
    buy('2026-11-25', 1_000, card: paypay)
    buy('2026-11-25', 800, card: nil) # 現金払いは入らない
    buy('2026-11-29', 2_000, card: jal) # 日曜まで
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
    credit = if card
               { element_type: 2, payment_method_type: 3, account_id: card.id }
             else
               { element_type: 1, payment_method_type: 1, account_id: cash.id }
             end

    Journals::InsertJournalEntry.new.insert_journal_entry!(journal_data: {
      date: date, store_name: '店', user_id: user.id,
      debits: [ { element_type: 5, account_id: food.id, item_name: '品目', amount: amount } ],
      credits: [ credit.merge(amount: amount) ]
    })
  end

  def body
    JSON.parse(response.body)
  end

  it 'returns the usage of each card in the week from Monday to Sunday, grouped by the debit account' do
    get '/card-usages', params: { date: '2026-11-26' }, headers: headers

    expect(response).to have_http_status(:ok)
    expect(body).to eq(
      'week_start' => '2026-11-23',
      'week_end' => '2026-11-29',
      'banks' => [
        { 'account_id' => bank.id, 'account_name' => bank.name, 'amount' => 5_500,
          'cards' => [
            { 'account_id' => tcard.id, 'account_name' => tcard.name, 'amount' => 3_500 },
            { 'account_id' => jal.id, 'account_name' => jal.name, 'amount' => 2_000 }
          ] },
        { 'account_id' => mizuho.id, 'account_name' => mizuho.name, 'amount' => 1_000,
          'cards' => [ { 'account_id' => paypay.id, 'account_name' => paypay.name, 'amount' => 1_000 } ] },
        { 'account_id' => nil, 'account_name' => nil, 'amount' => 0,
          'cards' => [ { 'account_id' => no_setting.id, 'account_name' => '設定なしカード', 'amount' => 0 } ] }
      ],
      'total' => 6_500
    )
  end

  it 'uses the week of any date in it' do
    get '/card-usages', params: { date: '2026-11-22' }, headers: headers

    expect(body).to include('week_start' => '2026-11-16', 'week_end' => '2026-11-22', 'total' => 400)
  end

  it 'does not include the cards of other users' do
    other = create(:user)
    create(:liability_account, :tcard, user: other)

    get '/card-usages', params: { date: '2026-11-26' }, headers: headers

    expect(body['banks'].flat_map { |b| b['cards'].map { |c| c['account_id'] } })
      .to contain_exactly(tcard.id, jal.id, paypay.id, no_setting.id)
  end

  it 'returns 422 for an invalid date and 401 without a token' do
    get '/card-usages', params: { date: '2026-11-31' }, headers: headers
    expect(response).to have_http_status(:unprocessable_content)

    get '/card-usages'
    expect(response).to have_http_status(:unauthorized)
  end
end
