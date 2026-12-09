# frozen_string_literal: true

require 'rails_helper'

# お買い物の登録・修正（POST・PUT /journal-entries）で、入れた値引きを受け取り、仕訳 1 件の取得で返す（M37）。
# 値引きは記録として持つだけで、明細の amount（値引きのあと）と残高・集計は変わらない
RSpec.describe 'Discounts on journal entries', type: :request do
  let(:user) { create(:user, :masa) }
  let(:headers) do
    {
      'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}",
      'Content-Type' => 'application/json'
    }
  end

  let!(:clothes) { create(:expense_account, :common, name: '衣料品') }
  let!(:cash) { create(:asset_account, :cash, user: user) }

  # 家族のレシート（M35）を縮めたもの: 1,800 円の 20% 引き → 1,440、小計から 5% → 1,368、外税 10% → 1,504、合計から −110 → 1,394
  def receipt(debit: {}, journal: {})
    {
      date: '2026-12-09', store_name: 'スーパー',
      subtotal_discount_value: 5, subtotal_discount_unit: 'percent', total_discount: 110,
      debits: [
        {
          element_type: 5, account_id: clothes.id, item_name: 'シャツ', amount: 1_394,
          tax_rate: 10, tax_excluded_amount: 1_368, discount_value: 20, discount_unit: 'percent', entered_amount: 1_800
        }.merge(debit)
      ],
      credits: [ { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: 1_394 } ]
    }.merge(journal)
  end

  def body
    JSON.parse(response.body)
  end

  def show(journal_id)
    get "/journals/#{journal_id}", headers: headers
    body
  end

  it 'saves the discounts and returns them on the journal, with the amount after the discounts' do
    post '/journal-entries', headers: headers, params: receipt.to_json

    expect(response).to have_http_status(:created)
    journal = show(body['journal_id'])
    expect(journal).to include(
      'subtotal_discount_value' => 5, 'subtotal_discount_unit' => 'percent', 'total_discount' => 110
    )
    expect(journal['debits'].sole).to include(
      'amount' => 1_394, 'tax_excluded_amount' => 1_368, 'discount_value' => 20, 'discount_unit' => 'percent',
      'entered_amount' => 1_800
    )
  end

  it 'returns null for a journal without discounts, as before' do
    post '/journal-entries', headers: headers, params: {
      date: '2026-12-09', store_name: 'スーパー',
      debits: [ { element_type: 5, account_id: clothes.id, item_name: 'シャツ', amount: 1_800 } ],
      credits: [ { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: 1_800 } ]
    }.to_json

    expect(response).to have_http_status(:created)
    journal = show(body['journal_id'])
    expect(journal).to include('subtotal_discount_value' => nil, 'subtotal_discount_unit' => nil, 'total_discount' => nil)
    expect(journal['debits'].sole).to include('discount_value' => nil, 'discount_unit' => nil, 'entered_amount' => nil)
  end

  it 'keeps the discounts when the journal is updated' do
    post '/journal-entries', headers: headers, params: receipt.to_json
    put "/journal-entries/#{body['journal_id']}", headers: headers,
                                                  params: receipt(debit: { discount_value: 360, discount_unit: 'yen' }).to_json

    expect(response).to have_http_status(:ok)
    journal = show(body['journal_id'])
    expect(journal['total_discount']).to eq(110)
    expect(journal['debits'].sole).to include('discount_value' => 360, 'discount_unit' => 'yen')
  end

  it 'returns 422 when a discount is out of range or half given' do
    post '/journal-entries', headers: headers, params: receipt(debit: { discount_value: 101 }).to_json
    expect(response).to have_http_status(:unprocessable_content)
    expect(body['errors'].first).to include('Discount value must be 100 or less for percent')

    post '/journal-entries', headers: headers, params: receipt(debit: { discount_unit: nil }).to_json
    expect(body['errors'].first).to include('Discount value unit must be one of yen, percent')

    post '/journal-entries', headers: headers, params: receipt(journal: { subtotal_discount_unit: 'off' }).to_json
    expect(body['errors'].first).to include('Subtotal discount value unit must be one of yen, percent')

    post '/journal-entries', headers: headers, params: receipt(journal: { total_discount: -1 }).to_json
    expect(body['errors'].first).to include('Total discount must be a non-negative integer')

    post '/journal-entries', headers: headers, params: receipt(debit: { entered_amount: -1 }).to_json
    expect(body['errors'].first).to include('Entered amount must be a non-negative integer')
    expect(Journal.count).to eq(0)
  end

  it 'returns 422 for a discount on a line that is not an expense, or on a journal without expenses' do
    advance = create(:asset_account, :advance_tanaka, user: user)
    advance_line = { element_type: 1, account_id: advance.id, item_name: '田中さんの分', amount: 1_000 }
    credits = [ { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: 1_000 } ]

    post '/journal-entries', headers: headers, params: {
      date: '2026-12-09', store_name: 'スーパー',
      debits: [ advance_line.merge(discount_value: 100, discount_unit: 'yen') ], credits: credits
    }.to_json
    expect(response).to have_http_status(:unprocessable_content)
    expect(body['error']).to eq('discounts_only_for_expense_debits')

    post '/journal-entries', headers: headers, params: {
      date: '2026-12-09', store_name: 'スーパー',
      debits: [ advance_line.merge(entered_amount: 1_000) ], credits: credits
    }.to_json
    expect(body['error']).to eq('discounts_only_for_expense_debits')

    post '/journal-entries', headers: headers, params: {
      date: '2026-12-09', store_name: 'スーパー', total_discount: 100,
      debits: [ advance_line ], credits: credits
    }.to_json
    expect(body['error']).to eq('discounts_only_for_expense_debits')
    expect(Journal.count).to eq(0)
  end
end
