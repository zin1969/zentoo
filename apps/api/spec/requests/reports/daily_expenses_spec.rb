# frozen_string_literal: true

require 'rails_helper'

# 月の日ごとの支出（M46）
RSpec.describe 'GET /daily-expenses', type: :request do
  let(:user) { create(:user, :masa) }

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:rent_account) { create(:expense_account, :common, name: '家賃') }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:tcard) { create(:liability_account, :tcard, user: user) }

  def spend(date:, amount:, account: food, credit: { element_type: 1, payment_method_type: 1, account_id: cash.id }, owner: user)
    Journals::InsertJournalEntry.new.insert_journal_entry!(
      journal_data: {
        date: date, user_id: owner.id, store_name: '店',
        debits: [ { element_type: 5, account_id: account.id, item_name: '品', amount: amount } ],
        credits: [ credit.merge(amount: amount) ]
      }
    )
  end

  # トークンには期限があるので、呼ぶたびにその時刻で作る
  def daily_on(time, params = {})
    travel_to(time) do
      get '/daily-expenses', params: params,
                             headers: { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}" }
    end
    JSON.parse(response.body)
  end

  before do
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: create(:asset_account, :mufg_yoga, user: user))

    spend(date: '2026-10-05', amount: 500)
    # カード払いも使った日で数える
    spend(date: '2026-10-05', amount: 3_000,
          credit: { element_type: 2, payment_method_type: 3, account_id: tcard.id })
    spend(date: '2026-10-19', amount: 1_200)

    # 決まった収支から登録した家賃は、決まった支払いとして分ける
    rent = create(:recurring_entry, user: user, name: '家賃', amount: 30_000, day_of_month: 10,
                                    debit_account_id: rent_account.id, credit_account_id: cash.id,
                                    start_date: Date.new(2026, 10, 1))
    journal_id = spend(date: '2026-10-10', amount: 30_000, account: rent_account)
    RecurringEntryOccurrence.create!(recurring_entry: rent, scheduled_date: Date.new(2026, 10, 10), journal_id: journal_id)
  end

  it 'returns every day of the month with the usual spending and the recurring payments' do
    body = daily_on(Time.zone.local(2026, 10, 20, 12))

    expect(response).to have_http_status(:ok)
    expect(response.headers['X-Next-Token']).to be_present
    # ふだん 4,700 ÷ 10/1〜10/20 の 20 日 = 235
    expect(body).to include(
      'month' => '2026-10', 'today' => '2026-10-20',
      'total_spent' => 4_700, 'total_recurring' => 30_000, 'average_spent' => 235
    )
    expect(body['days'].size).to eq(31)
    expect(body['days'].first).to eq('date' => '2026-10-01', 'spent' => 0, 'recurring' => 0)
    expect(body['days'].select { |day| day['spent'].positive? || day['recurring'].positive? }).to eq([
      { 'date' => '2026-10-05', 'spent' => 3_500, 'recurring' => 0 },
      { 'date' => '2026-10-10', 'spent' => 0, 'recurring' => 30_000 },
      { 'date' => '2026-10-19', 'spent' => 1_200, 'recurring' => 0 }
    ])
  end

  it 'averages a past month over all its days, and returns no average for a future month' do
    expect(daily_on(Time.zone.local(2026, 11, 20, 12), month: '2026-10')['average_spent']).to eq(151)
    expect(daily_on(Time.zone.local(2026, 10, 20, 12), month: '2026-11')).to include('total_spent' => 0, 'average_spent' => nil)
  end

  it 'does not include the spending of other users' do
    hanako = create(:user, name: 'hanako')
    hanako_cash = create(:asset_account, :cash, user: hanako)
    spend(date: '2026-10-05', amount: 9_999, owner: hanako,
          credit: { element_type: 1, payment_method_type: 1, account_id: hanako_cash.id })

    body = daily_on(Time.zone.local(2026, 10, 20, 12))

    expect(body['total_spent']).to eq(4_700)
  end

  it 'returns 422 for an invalid month' do
    body = daily_on(Time.zone.local(2026, 10, 20, 12), month: '2026-13')

    expect(response).to have_http_status(:unprocessable_content)
    expect(body['errors']).to eq([ 'Month must be a month (YYYY-MM)' ])
  end

  it 'returns 401 without a token' do
    get '/daily-expenses'

    expect(response).to have_http_status(:unauthorized)
  end
end
