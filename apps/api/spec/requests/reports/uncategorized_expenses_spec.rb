# frozen_string_literal: true

require 'rails_helper'

# 金額と払い方だけの登録（かんたん入力）と、未分類の支出（M56）
RSpec.describe 'GET /uncategorized-expenses', type: :request do
  let(:user) { create(:user, :masa) }
  let!(:food) { create(:expense_account, :food, :common) }
  let!(:cash) { create(:asset_account, :cash, user: user) }

  def headers_of(owner)
    { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(owner)}", 'Content-Type' => 'application/json' }
  end

  # お店・品目名を送らない（かんたん入力の画面と同じ形）
  def body_of(account, amount, credit)
    {
      date: '2026-10-05',
      debits: [ { element_type: 5, account_id: account.id, amount: amount } ],
      credits: [ credit.merge(amount: amount) ]
    }.to_json
  end

  def quick_entry(account:, amount:, owner: user, credit: { element_type: 1, payment_method_type: 1, account_id: cash.id })
    post '/journal-entries', params: body_of(account, amount, credit), headers: headers_of(owner)
    expect(response).to have_http_status(:created), response.body
    JSON.parse(response.body)['journal_id']
  end

  def summary
    get '/uncategorized-expenses', headers: headers_of(user)
    expect(response).to have_http_status(:ok)
    JSON.parse(response.body)
  end

  context 'with the common uncategorized account' do
    let!(:uncategorized) { create(:expense_account, :uncategorized, :common) }

    it 'returns zero when nothing is uncategorized' do
      quick_entry(account: food, amount: 500)

      expect(summary).to eq('account_id' => uncategorized.id, 'count' => 0, 'total' => 0, 'reminder_hidden' => false)
      expect(response.headers['X-Next-Token']).to be_present
    end

    it 'counts the journals registered without a store or an item name' do
      journal_id = quick_entry(account: uncategorized, amount: 1_280)
      quick_entry(account: uncategorized, amount: 700)
      quick_entry(account: food, amount: 500)

      expect(Journal.find(journal_id).store_name).to be_nil
      expect(Debit.find_by!(journal_id: journal_id).item_name).to be_nil
      expect(summary).to eq('account_id' => uncategorized.id, 'count' => 2, 'total' => 1_980,
                            'reminder_hidden' => false)
    end

    it 'counts a card payment once, and still creates its direct debit journal' do
      card = create(:liability_account, :tcard, user: user)
      create(:credit_card, :tcard, user: user, liability_account: card,
                                   bank_account: create(:asset_account, :mufg_yoga, user: user))

      journal_id = quick_entry(account: uncategorized, amount: 3_000,
                               credit: { element_type: 2, payment_method_type: 3, account_id: card.id })

      expect(DirectDebitJournal.where(original_id: journal_id).count).to eq(1)
      expect(summary).to include('count' => 1, 'total' => 3_000)
    end

    it 'decreases when the category is corrected, keeping the store and the item name blank' do
      journal_id = quick_entry(account: uncategorized, amount: 1_280)

      put "/journal-entries/#{journal_id}",
          params: body_of(food, 1_280, { element_type: 1, payment_method_type: 1, account_id: cash.id }),
          headers: headers_of(user)

      expect(response).to have_http_status(:ok), response.body
      expect(summary).to include('count' => 0, 'total' => 0)
    end

    it 'does not include the expenses of other users' do
      hanako = create(:user, name: 'hanako')
      hanako_cash = create(:asset_account, :cash, user: hanako)
      quick_entry(account: uncategorized, amount: 9_999, owner: hanako,
                  credit: { element_type: 1, payment_method_type: 1, account_id: hanako_cash.id })

      expect(summary).to include('count' => 0, 'total' => 0)
    end
  end

  it 'returns no account id when the common account does not exist, even if the user has one with the same name' do
    create(:expense_account, :uncategorized, user: user)

    expect(summary).to eq('account_id' => nil, 'count' => 0, 'total' => 0, 'reminder_hidden' => false)
  end

  it 'returns 401 without a token' do
    get '/uncategorized-expenses'

    expect(response).to have_http_status(:unauthorized)
  end
end
