# frozen_string_literal: true

require 'rails_helper'

# カードのリボ払い（M50）: あとからリボ・リボの開始残高・毎月の引き落としの登録・残高と予定
RSpec.describe 'Revolving payments', type: :request do
  let(:user) { create(:user, :masa) }

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:fee) { create(:expense_account, :fee, :common) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:tcard) { create(:liability_account, :tcard, user: user) }
  let!(:jal) { create(:liability_account, :jal, user: user) }

  before do
    create(:equity_account, :original_deposit, :common)
    # 10 日締め・27 日払い。元金定額で毎月 10,000、年率 15%
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank,
                                 revolving_method: :principal_fixed, revolving_monthly_amount: 10_000,
                                 revolving_annual_rate: 15)
    # リボの設定の無いカード
    create(:credit_card, :jal, user: user, liability_account: jal, bank_account: bank)
  end

  def body
    JSON.parse(response.body)
  end

  # トークンには期限があるので、呼ぶたびにその時刻で作る
  def headers_for(account = user)
    { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(account)}", 'Content-Type' => 'application/json' }
  end

  def buy(date:, amount:, card: tcard, credit: {})
    Journals::InsertJournalEntry.new.insert_journal_entry!(
      journal_data: {
        date: date, user_id: user.id, store_name: '家電店',
        debits: [ { element_type: 5, account_id: food.id, item_name: 'テレビ', amount: amount } ],
        credits: [ { element_type: 2, payment_method_type: 3, account_id: card.id, amount: amount }.merge(credit) ]
      }
    )
  end

  def set_revolving(journal_id, revolving, on:)
    travel_to(on) do
      put "/journals/#{journal_id}/revolving", params: { revolving: revolving }.to_json, headers: headers_for
    end
  end

  def register_payment(date:, principal:, interest:, card: tcard, on: Time.zone.local(2026, 11, 1, 12))
    travel_to(on) do
      post '/revolving-payments',
           params: { liability_account_id: card.id, payment_date: date, principal: principal, interest: interest }.to_json,
           headers: headers_for
    end
  end

  def open_balance(amount:, card: tcard, date: '2026-10-01')
    travel_to(Time.zone.local(2026, 10, 1, 12)) do
      post '/revolving-opening-journals',
           params: { journal_date: date, liability_account_id: card.id, amount: amount }.to_json, headers: headers_for
    end
  end

  def schedules_on(time)
    travel_to(time) { get '/card-revolvings', headers: headers_for }
    expect(response).to have_http_status(:ok)
    body
  end

  describe 'PUT /journals/:id/revolving' do
    let!(:journal_id) { buy(date: '2026-10-05', amount: 30_000) }

    it 'removes the direct debit and marks the card payment as revolving before the payment date' do
      expect(DirectDebitJournal.where(original_id: journal_id).count).to eq(1)

      set_revolving(journal_id, true, on: Time.zone.local(2026, 10, 20, 12))

      expect(response).to have_http_status(:ok)
      expect(body).to include('journal_id' => journal_id, 'next_token' => be_present)
      expect(DirectDebitJournal.where(original_id: journal_id)).to be_empty
      expect(Journal.count).to eq(1)
      expect(Credit.find_by!(journal_id: journal_id).revolving).to be(true)
    end

    it 'puts the payment back to a single payment with a new direct debit' do
      set_revolving(journal_id, true, on: Time.zone.local(2026, 10, 20, 12))
      set_revolving(journal_id, false, on: Time.zone.local(2026, 10, 21, 12))

      expect(response).to have_http_status(:ok)
      expect(Credit.find_by!(journal_id: journal_id).revolving).to be(false)
      debit = Journal.find(DirectDebitJournal.find_by!(original_id: journal_id).direct_debit_id)
      expect(debit.journal_dt).to eq(Date.new(2026, 10, 27))
    end

    it 'refuses after the payment date' do
      set_revolving(journal_id, true, on: Time.zone.local(2026, 10, 27, 12))

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('direct_debit_already_paid')
    end

    it 'refuses a card without the revolving settings' do
      jal_journal = buy(date: '2026-10-05', amount: 1_000, card: jal)

      set_revolving(jal_journal, true, on: Time.zone.local(2026, 10, 20, 12))

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('revolving_not_set')
    end

    it 'refuses a payment that is not a single card payment' do
      installments = buy(date: '2026-10-05', amount: 3_000, credit: { installment_count: 3 })
      cash_journal = Journals::InsertJournalEntry.new.insert_journal_entry!(
        journal_data: {
          date: '2026-10-05', user_id: user.id, store_name: 'スーパー',
          debits: [ { element_type: 5, account_id: food.id, item_name: 'パン', amount: 100 } ],
          credits: [ { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: 100 } ]
        }
      )

      [ installments, cash_journal ].each do |id|
        set_revolving(id, true, on: Time.zone.local(2026, 10, 20, 12))

        expect(response).to have_http_status(:unprocessable_content)
        expect(body['error']).to eq('card_payment_required')
      end
    end

    it 'refuses to put it back after a monthly payment is registered' do
      set_revolving(journal_id, true, on: Time.zone.local(2026, 10, 20, 12))
      register_payment(date: '2026-10-27', principal: 10_000, interest: 0)

      set_revolving(journal_id, false, on: Time.zone.local(2026, 11, 1, 12))

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('revolving_payment_already_registered')
    end

    it 'keeps the payment revolving when the shopping journal is edited' do
      set_revolving(journal_id, true, on: Time.zone.local(2026, 10, 20, 12))

      new_id = Journals::ReplaceJournalEntry.new.replace_journal_entry!(
        journal_id: journal_id,
        journal_data: {
          date: '2026-10-06', user_id: user.id, store_name: '家電店',
          debits: [ { element_type: 5, account_id: food.id, item_name: 'テレビ', amount: 32_000 } ],
          credits: [ { element_type: 2, payment_method_type: 3, account_id: tcard.id, amount: 32_000, revolving: true } ]
        }
      )

      expect(Credit.find_by!(journal_id: new_id).revolving).to be(true)
      expect(DirectDebitJournal.where(original_id: new_id)).to be_empty
    end

    it "returns 404 for another user's journal" do
      hanako = create(:user, name: 'hanako')

      travel_to(Time.zone.local(2026, 10, 20, 12)) do
        put "/journals/#{journal_id}/revolving", params: { revolving: true }.to_json, headers: headers_for(hanako)
      end

      expect(response).to have_http_status(:not_found)
      expect(Credit.find_by!(journal_id: journal_id).revolving).to be(false)
    end
  end

  describe 'POST /revolving-opening-journals' do
    it 'records the current revolving balance once a card, without a direct debit' do
      open_balance(amount: 30_000)

      expect(response).to have_http_status(:created)
      journal = Journal.find(body['journal_id'])
      expect(journal.credits.sole).to have_attributes(account_id: tcard.id, revolving: true)
      expect(journal.debits.sole.item_name).to eq('リボの開始残高')
      expect(DirectDebitJournal.count).to eq(0)

      open_balance(amount: 1_000)
      expect(response).to have_http_status(:conflict)
      expect(body['error']).to eq('opening_revolving_already_exists')
    end

    it 'refuses a card without the revolving settings' do
      open_balance(amount: 1_000, card: jal)

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('revolving_not_set')
    end
  end

  describe 'POST /revolving-payments' do
    before { open_balance(amount: 30_000) }

    it 'pays the principal from the bank and the interest as the fee expense' do
      register_payment(date: '2026-10-27', principal: 10_000, interest: 320)

      expect(response).to have_http_status(:created)
      journal = Journal.find(body['journal_id'])
      expect(journal.journal_dt).to eq(Date.new(2026, 10, 27))
      expect(journal.debits.map { |d| [ d.element_type.to_i, d.account_id, d.item_name, d.amount.to_i ] })
        .to contain_exactly([ 2, tcard.id, 'リボ払い', 10_000 ], [ 5, fee.id, 'リボ払いの手数料', 320 ])
      expect(journal.credits.sole).to have_attributes(account_id: bank.id)
      expect(journal.credits.sole.amount.to_i).to eq(10_320)
      expect(RevolvingPayment.find_by!(journal_id: journal.id).liability_account_id).to eq(tcard.id)
    end

    it 'refuses a principal over the balance and a payment of 0' do
      register_payment(date: '2026-10-27', principal: 30_001, interest: 0)
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('revolving_payment_exceeds_balance')

      register_payment(date: '2026-10-27', principal: 0, interest: 0)
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to be_present
    end

    it 'shows the payment journal as a revolving payment, and deleting it brings the balance back' do
      register_payment(date: '2026-10-27', principal: 10_000, interest: 320)
      journal_id = body['journal_id']

      travel_to(Time.zone.local(2026, 11, 1, 12)) { get "/journals/#{journal_id}", headers: headers_for }
      expect(body).to include('revolving_payment' => true)

      travel_to(Time.zone.local(2026, 11, 1, 12)) { delete "/journals/#{journal_id}", headers: headers_for }
      expect(response).to have_http_status(:no_content)
      expect(RevolvingPayment.count).to eq(0)
      expect(schedules_on(Time.zone.local(2026, 11, 1, 12))['cards'].sole['balance']).to eq(30_000)
    end
  end

  describe 'GET /card-revolvings' do
    it 'returns only the cards with the revolving settings, with an empty schedule without a balance' do
      expect(schedules_on(Time.zone.local(2026, 10, 20, 12))['cards']).to contain_exactly(
        include('card' => { 'account_id' => tcard.id, 'account_name' => 'tcard' }, 'balance' => 0, 'next' => nil,
                'schedule' => [], 'payoff_date' => nil, 'never_decreases' => false)
      )
    end

    it 'counts the schedule until paid off with the principal fixed' do
      open_balance(amount: 30_000)

      card = schedules_on(Time.zone.local(2026, 10, 20, 12))['cards'].sole

      # 利息: 30,000 × 15% × 26 日 ÷ 365 = 320、20,000 × 15% × 31 日 ÷ 365 = 254、10,000 × 15% × 31 日 ÷ 365 = 127。
      # 12/27 は日曜なので 12/28
      expect(card).to include(
        'revolving_method' => 'principal_fixed', 'monthly_amount' => 10_000, 'annual_rate' => 15.0,
        'balance' => 30_000, 'paid_principal_total' => 0, 'paid_interest_total' => 0, 'last_payment_date' => nil,
        'overdue_count' => 0, 'remaining_interest_total' => 701, 'remaining_payment_total' => 30_701,
        'payment_count' => 3, 'payoff_date' => '2026-12-28', 'never_decreases' => false
      )
      expect(card['schedule']).to eq([
        { 'payment_date' => '2026-10-27', 'principal' => 10_000, 'interest' => 320, 'payment' => 10_320,
          'balance_after' => 20_000, 'overdue' => false },
        { 'payment_date' => '2026-11-27', 'principal' => 10_000, 'interest' => 254, 'payment' => 10_254,
          'balance_after' => 10_000, 'overdue' => false },
        { 'payment_date' => '2026-12-28', 'principal' => 10_000, 'interest' => 127, 'payment' => 10_127,
          'balance_after' => 0, 'overdue' => false }
      ])
      expect(card['next']).to eq(card['schedule'].first)
    end

    it 'starts after the last registered payment and marks the unregistered past ones as overdue' do
      open_balance(amount: 30_000)
      register_payment(date: '2026-10-27', principal: 10_000, interest: 320)

      card = schedules_on(Time.zone.local(2026, 11, 30, 12))['cards'].sole

      expect(card).to include(
        'balance' => 20_000, 'paid_principal_total' => 10_000, 'paid_interest_total' => 320,
        'last_payment_date' => '2026-10-27', 'overdue_count' => 1, 'payment_count' => 2, 'remaining_interest_total' => 381
      )
      expect(card['next']).to include('payment_date' => '2026-11-27', 'interest' => 254, 'overdue' => true)
    end

    it 'puts a purchase after the cutoff day into the next month' do
      journal_id = buy(date: '2026-10-11', amount: 10_000)
      set_revolving(journal_id, true, on: Time.zone.local(2026, 10, 20, 12))

      card = schedules_on(Time.zone.local(2026, 10, 20, 12))['cards'].sole

      # 10/11 は締め日の後なので、初めは 11/27。利息は 10,000 × 15% × 47 日 ÷ 365 = 193
      expect(card['schedule']).to eq([
        { 'payment_date' => '2026-11-27', 'principal' => 10_000, 'interest' => 193, 'payment' => 10_193,
          'balance_after' => 0, 'overdue' => false }
      ])
    end

    it 'warns that the balance does not go down when the interest is at least the monthly amount' do
      CreditCard.find_by!(liability_account: tcard).update!(revolving_method: :total_fixed, revolving_monthly_amount: 300)
      open_balance(amount: 30_000)

      card = schedules_on(Time.zone.local(2026, 10, 20, 12))['cards'].sole

      expect(card).to include('never_decreases' => true, 'payoff_date' => nil, 'payment_count' => 1)
      expect(card['next']).to include('principal' => 0, 'interest' => 300, 'payment' => 300, 'balance_after' => 30_000)
    end

    it 'pays the interest first with the total fixed' do
      CreditCard.find_by!(liability_account: tcard).update!(revolving_method: :total_fixed)
      open_balance(amount: 30_000)

      card = schedules_on(Time.zone.local(2026, 10, 20, 12))['cards'].sole

      expect(card['next']).to include('principal' => 9_680, 'interest' => 320, 'payment' => 10_000, 'balance_after' => 20_320)
      expect(card['schedule'].last['balance_after']).to eq(0)
    end
  end
end
