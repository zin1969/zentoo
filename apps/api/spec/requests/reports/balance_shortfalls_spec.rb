# frozen_string_literal: true

require 'rails_helper'

# 預金口座の残高が、引き落とし（などの予定）で足りなくなる日（M38）
RSpec.describe 'GET /balance-shortfalls', type: :request do
  let(:user) { create(:user, :masa) }

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:tcard) { create(:liability_account, :tcard, user: user) }

  before do
    create(:equity_account, :original_deposit, :common)
    # 10 日締め・27 日払い
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank)
    open_balance(user, bank, 10_000)
  end

  def open_balance(owner, account, amount)
    Journals::CreateOpeningAsset.new.create_opening_asset_balance!(
      journal_date: Date.new(2026, 10, 1), asset_type: ElementType.new(ElementType::ASSETS),
      asset_account_id: account.id, amount: Amount.new(amount), user_id: owner.id
    )
  end

  def insert(owner, date:, debits:, credits:)
    Journals::InsertJournalEntry.new.insert_journal_entry!(
      journal_data: { date: date, user_id: owner.id, store_name: 'スーパー', debits: debits, credits: credits }
    )
  end

  def buy_with_card(date:, amount:)
    insert(user, date: date,
                 debits: [ { element_type: 5, account_id: food.id, item_name: '食材', amount: amount } ],
                 credits: [ { element_type: 2, payment_method_type: 3, account_id: tcard.id, amount: amount } ])
  end

  # 現金を預金口座に入れる
  def deposit(date:, amount:)
    insert(user, date: date,
                 debits: [ { element_type: 1, account_id: bank.id, item_name: '預入', amount: amount } ],
                 credits: [ { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: amount } ])
  end

  # トークンには期限があるので、呼ぶたびにその時刻で作る
  def shortfalls_on(time)
    travel_to(time) do
      get '/balance-shortfalls', headers: { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}" }
    end
    expect(response).to have_http_status(:ok)
    JSON.parse(response.body)
  end

  it 'returns the first day the balance runs short, with the withdrawals of that day' do
    buy_with_card(date: '2026-10-05', amount: 8_000)
    buy_with_card(date: '2026-10-08', amount: 4_000)

    body = shortfalls_on(Time.zone.local(2026, 10, 20, 12))

    expect(response.headers['X-Next-Token']).to be_present
    expect(body['today']).to eq('2026-10-20')
    expect(body['shortfalls']).to eq([
      {
        'account' => { 'id' => bank.id, 'name' => '三菱UFJ銀行 用賀出張所' },
        'date' => '2026-10-27', 'balance' => -2_000, 'shortfall' => 2_000,
        'withdrawals' => [
          { 'row_type' => 'card_payment', 'description' => 'tcard', 'amount' => 12_000, 'card_account_id' => tcard.id }
        ]
      }
    ])
  end

  it 'returns nothing when the balance is enough, or a deposit on the same day covers it' do
    buy_with_card(date: '2026-10-05', amount: 10_000)
    expect(shortfalls_on(Time.zone.local(2026, 10, 20, 12))['shortfalls']).to eq([])

    buy_with_card(date: '2026-10-06', amount: 3_000)
    deposit(date: '2026-10-27', amount: 5_000)
    expect(shortfalls_on(Time.zone.local(2026, 10, 20, 12))['shortfalls']).to eq([])
  end

  it 'looks as far as the last scheduled debit' do
    # 11 月 15 日の買い物は、12 月 27 日（日曜）の翌営業日 28 日に引き落とされる
    buy_with_card(date: '2026-11-15', amount: 15_000)

    body = shortfalls_on(Time.zone.local(2026, 10, 20, 12))

    expect(body['shortfalls'].sole).to include('date' => '2026-12-28', 'balance' => -5_000, 'shortfall' => 5_000)
  end

  it 'returns today when the balance is already short, and ignores a shortfall that has passed' do
    # 10 月 27 日に足りなくなり、11 月 2 日に入れて戻った
    buy_with_card(date: '2026-10-05', amount: 13_000)
    deposit(date: '2026-11-02', amount: 5_000)

    expect(shortfalls_on(Time.zone.local(2026, 10, 30, 12))['shortfalls'].sole)
      .to include('date' => '2026-10-30', 'balance' => -3_000, 'withdrawals' => [])
    expect(shortfalls_on(Time.zone.local(2026, 11, 5, 12))['shortfalls']).to eq([])
  end

  context 'with recurring entries not registered yet (M40)' do
    let!(:salary_account) { create(:revenue_account, :salary, :common) }
    let!(:rent_account) { create(:expense_account, :common, name: '家賃') }

    it 'counts a salary before the debit, so it does not warn' do
      create(:recurring_entry, user: user, name: '給料', kind: 2, amount: 250_000, day_of_month: 25,
                               debit_account_id: bank.id, credit_element_type: 4, credit_account_id: salary_account.id,
                               start_date: Date.new(2026, 10, 1))
      buy_with_card(date: '2026-10-05', amount: 12_000)

      expect(shortfalls_on(Time.zone.local(2026, 10, 20, 12))['shortfalls']).to eq([])
    end

    it 'warns when a rent runs the balance short, with its name in the withdrawals' do
      create(:recurring_entry, user: user, name: '家賃', amount: 85_000, day_of_month: 27,
                               debit_account_id: rent_account.id, credit_account_id: bank.id,
                               start_date: Date.new(2026, 10, 1))

      body = shortfalls_on(Time.zone.local(2026, 10, 20, 12))

      expect(body['shortfalls'].sole).to include(
        'date' => '2026-10-27', 'balance' => -75_000, 'shortfall' => 75_000,
        'withdrawals' => [ { 'row_type' => 'recurring', 'description' => '家賃', 'amount' => 85_000, 'card_account_id' => nil } ]
      )
    end
  end

  it 'does not include the accounts of other users' do
    hanako = create(:user, name: 'hanako')
    hanako_bank = create(:asset_account, :mufg_yoga, user: hanako)
    hanako_cash = create(:asset_account, :cash, user: hanako)
    open_balance(hanako, hanako_bank, 1_000)
    insert(hanako, date: '2026-10-21',
                   debits: [ { element_type: 1, account_id: hanako_cash.id, item_name: '引き出し', amount: 5_000 } ],
                   credits: [ { element_type: 1, payment_method_type: 2, account_id: hanako_bank.id, amount: 5_000 } ])

    expect(shortfalls_on(Time.zone.local(2026, 10, 20, 12))['shortfalls']).to eq([])
  end
end
