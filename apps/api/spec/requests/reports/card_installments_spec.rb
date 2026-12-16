# frozen_string_literal: true

require 'rails_helper'

# 引き落としが残っているカードの分割払い（M49）
RSpec.describe 'GET /card-installments', type: :request do
  let(:user) { create(:user, :masa) }

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:tcard) { create(:liability_account, :tcard, user: user) }

  before do
    create(:expense_account, :common, :fee)
    # 10 日締め・27 日払い
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank)
  end

  def buy(date:, amount:, item_name:, count: 1, fee: 0)
    Journals::InsertJournalEntry.new.insert_journal_entry!(
      journal_data: {
        date: date, user_id: user.id, store_name: '家電店',
        debits: [ { element_type: 5, account_id: food.id, item_name: item_name, amount: amount } ],
        credits: [ { element_type: 2, payment_method_type: 3, account_id: tcard.id, amount: amount,
                     installment_count: count, installment_fee: fee } ]
      }
    )
  end

  # トークンには期限があるので、呼ぶたびにその時刻で作る
  def installments_on(time)
    travel_to(time) do
      get '/card-installments', headers: { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}" }
    end
    expect(response).to have_http_status(:ok)
    JSON.parse(response.body)
  end

  it 'returns the unfinished installments with what is left, counting the payments until today as paid' do
    journal_id = buy(date: '2026-10-05', amount: 120_000, item_name: 'パソコン', count: 12, fee: 6_000)
    # 1 回払いと、払い終わった分割は出さない
    buy(date: '2026-10-05', amount: 3_000, item_name: '電池')
    buy(date: '2026-08-05', amount: 2_000, item_name: 'ケーブル', count: 2)

    # 10/27（火）と 11/27（金）が払い済み
    body = installments_on(Time.zone.local(2026, 11, 27, 12))

    expect(response.headers['X-Next-Token']).to be_present
    expect(body).to eq(
      'today' => '2026-11-27',
      'remaining_principal_total' => 100_000,
      'remaining_fee_total' => 5_000,
      'items' => [
        { 'original_journal_id' => journal_id, 'journal_date' => '2026-10-05', 'store_name' => '家電店',
          'item_names' => 'パソコン', 'card' => { 'account_id' => tcard.id, 'account_name' => 'tcard' },
          'installment_count' => 12, 'principal' => 120_000, 'fee' => 6_000,
          'paid_count' => 2, 'remaining_count' => 10, 'remaining_principal' => 100_000, 'remaining_fee' => 5_000,
          'next_payment_date' => '2026-12-28', 'last_payment_date' => '2027-09-27' }
      ]
    )
  end

  it 'does not include the installments of other users' do
    hanako = create(:user, name: 'hanako')
    buy(date: '2026-10-05', amount: 120_000, item_name: 'パソコン', count: 12)

    travel_to(Time.zone.local(2026, 10, 20, 12)) do
      get '/card-installments', headers: { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(hanako)}" }
    end

    expect(JSON.parse(response.body)).to include('remaining_principal_total' => 0, 'items' => [])
  end

  it 'returns 401 without a token' do
    get '/card-installments'

    expect(response).to have_http_status(:unauthorized)
  end
end
