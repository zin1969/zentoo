# frozen_string_literal: true

require 'rails_helper'

# 仕訳一覧を種類で絞る（M57）: GET /journals?kind=
RSpec.describe 'GET /journals by kind', type: :request do
  around { |example| travel_to(Time.zone.local(2026, 12, 26, 12)) { example.run } }

  let(:user) { create(:user, :masa) }
  let(:headers) do
    { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}", 'Content-Type' => 'application/json' }
  end

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:fee) { create(:expense_account, :fee, :common) }
  let!(:salary) { create(:revenue_account, :salary, :common) }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:suica) { create(:asset_account, :suica, user: user) }
  let!(:tanaka) { create(:asset_account, :advance_tanaka, user: user) }
  let!(:tcard) { create(:liability_account, :tcard, user: user) }

  before do
    create(:equity_account, :original_deposit, :common)
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank,
                                 revolving_method: :principal_fixed, revolving_monthly_amount: 10_000,
                                 revolving_annual_rate: 15)
  end

  def post_json(path, params)
    post path, params: params.to_json, headers: headers
    expect(response).to have_http_status(:created), response.body
  end

  # ブロックの中で増えた仕訳の ID
  def new_ids
    before_ids = Journal.ids
    yield
    (Journal.ids - before_ids).tap { |ids| expect(ids).not_to be_empty }
  end

  def buy(debits:, credit: {})
    credit = { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: debits.sum { |d| d[:amount] } }.merge(credit)
    Journals::InsertJournalEntry.new.insert_journal_entry!(
      journal_data: { date: '2026-12-20', user_id: user.id, store_name: '店', debits: debits, credits: [ credit ] }
    )
  end

  def expense(amount = 1_000)
    { element_type: 5, account_id: food.id, item_name: 'パン', amount: amount }
  end

  def advance(amount = 1_000)
    { element_type: 1, account_id: tanaka.id, item_name: '立替', amount: amount }
  end

  def by_card
    { element_type: 2, payment_method_type: 3, account_id: tcard.id }
  end

  def transfer(params)
    post_json '/transfer-journals', { journal_date: '2026-12-20', from_type: 'asset', amount: 500 }.merge(params)
  end

  def ids_of(kind)
    get '/journals', params: { kind: kind }, headers: headers
    expect(response).to have_http_status(:ok), response.body
    JSON.parse(response.body)['journals'].map { |j| j['id'] }
  end

  # その種類だけに出て、ほかの種類には出ないこと
  def expect_kind(ids, kind)
    found = Journals::JournalKind::ALL.select { |name| (ids_of(name) & ids).any? }

    expect(found).to eq([ kind ])
    expect(ids_of(kind)).to include(*ids)
  end

  it 'splits a card purchase into the shopping journal and its direct debit' do
    purchase = nil
    ids = new_ids { purchase = buy(debits: [ expense ], credit: by_card) }

    expect_kind([ purchase ], 'shopping')
    expect_kind(ids - [ purchase ], 'payment')
  end

  it 'treats purchases paid for others as shopping' do
    expect_kind([ buy(debits: [ expense, advance ]) ], 'shopping')
    # 全額を立て替えたカード払い
    expect_kind([ buy(debits: [ advance ], credit: by_card) ], 'shopping')
  end

  it 'finds incomes' do
    ids = new_ids do
      post_json '/income-journals', { journal_date: '2026-12-25', asset_account_id: bank.id, revenue_account_id: salary.id,
                                      amount: 300_000, description: '会社' }
    end

    expect_kind(ids, 'income')
  end

  it 'finds transfers, including charges by card and moves into a receivable' do
    expect_kind(new_ids { transfer(from_account_id: bank.id, to_account_id: cash.id) }, 'transfer')
    expect_kind(new_ids { transfer(from_account_id: suica.id, to_account_id: tanaka.id) }, 'transfer')

    charge = new_ids { transfer(from_type: 'credit_card', from_account_id: tcard.id, to_account_id: suica.id) }
    direct_debits = DirectDebitJournal.where(original_id: charge).pluck(:direct_debit_id)
    expect_kind(charge - direct_debits, 'transfer')
    expect_kind(direct_debits, 'payment')
  end

  it 'finds revolving, pay later and loan payments, even with interest or fees' do
    purchase = buy(debits: [ expense(30_000) ], credit: by_card)
    put "/journals/#{purchase}/revolving", params: { revolving: true }.to_json, headers: headers
    revolving = new_ids do
      post_json '/revolving-payments', { liability_account_id: tcard.id, payment_date: '2026-12-26', principal: 10_000, interest: 300 }
    end
    expect_kind(revolving, 'payment')
    expect_kind([ purchase ], 'shopping')

    paidy = create(:liability_account, user: user, liability_type: :pay_later, name: 'Paidy')
    create(:pay_later_setting, user: user, liability_account: paidy)
    bought = buy(debits: [ expense ], credit: { element_type: 2, payment_method_type: 4, account_id: paidy.id })
    pay_later = new_ids do
      post_json '/pay-later-payments', { credit_ids: [ Credit.find_by!(journal_id: bought).id ], payment_date: '2026-12-26',
                                         asset_account_id: bank.id, fee: 100, late_fee: 0 }
    end
    expect_kind(pay_later, 'payment')
    expect_kind([ bought ], 'shopping')

    opening = new_ids do
      post_json '/loans', {
        name: '住宅ローン', bank_account_id: bank.id, interest_expense_account_id: fee.id, payment_day: 27,
        first_payment_month: '2027-01', payment_count: 12, principal: 1_200_000, opening_date: '2026-12-26',
        terms: [ { start_month: '2027-01', annual_rate: 1.2, repayment_type: 'level_payment', monthly_amount: 101_200,
                   bonus_months: [], bonus_amount: 0 } ]
      }
    end
    loan_id = JSON.parse(response.body)['id']
    repayment = new_ids do
      post_json '/loan-payments', { loan_id: loan_id, payment_month: '2027-01', payment_date: '2027-01-27', principal: 100_000, interest: 1_200 }
    end
    expect_kind(opening, 'other')
    expect_kind(repayment, 'payment')
  end

  it 'puts opening balances, stock trades and settlements into other' do
    opening = new_ids do
      post_json '/asset-opening-journals', { journal_date: '2026-12-01', asset_type: 1, asset_account_id: cash.id, amount: 10_000 }
    end
    expect_kind(opening, 'other')

    securities = create(:asset_account, :securities, user: user)
    toyota = create(:asset_account, :toyota, user: user)
    stock = new_ids do
      post_json '/stock-trades', { trade_type: 'buy', journal_date: '2026-12-10', stock_account_id: toyota.id,
                                   securities_account_id: securities.id, shares: 1, amount: 3_000 }
    end
    expect_kind(stock, 'other')

    buy(debits: [ expense, advance ])
    settlement = new_ids do
      post_json '/settlement-journals', { journal_date: '2026-12-21', receivable_account_id: tanaka.id, settled_amount: 1_000,
                                          received_amount: 1_000, to_account_id: cash.id }
    end
    expect_kind(settlement, 'other')
  end

  it 'combines the kind with the keyword and the account totals' do
    purchase = buy(debits: [ expense(1_000) ], credit: by_card)

    get '/journals', params: { q: '店', kind: 'shopping', element_type: 2, account_id: tcard.id }, headers: headers
    body = JSON.parse(response.body)

    expect(body['journals'].map { |j| j['id'] }).to eq([ purchase ])
    expect(body['total_count']).to eq(1)
    # 引き落とし仕訳の借方は、合計にも入らない
    expect(body['account_totals']).to eq('debit_total' => 0, 'credit_total' => 1_000)
  end
end
