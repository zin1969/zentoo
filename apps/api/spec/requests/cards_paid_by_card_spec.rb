# frozen_string_literal: true

require 'rails_helper'

# 引き落とし先がカードのカード（M53。キャリア決済を、携帯料金を払うカードにつなぐ）
RSpec.describe 'Cards paid by a card', type: :request do
  let(:user) { create(:user, :masa) }
  let(:headers) do
    { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}", 'Content-Type' => 'application/json' }
  end

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  # 携帯料金を払うカード。10 日締め・27 日払い（休日は次の営業日）
  let!(:tcard) { create(:liability_account, :tcard, user: user) }
  # キャリア決済。月末締め・翌月 15 日に tcard に請求される
  let(:carrier) { LiabilityAccount.find(body['id']) }

  before do
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank)
    post '/credit-cards', params: { name: 'ドコモ払い', cutoff_day: 31, payment_day: 15, payment_card_id: tcard.id }.to_json,
                          headers: headers
    expect(response).to have_http_status(:created)
    carrier
  end

  def body
    JSON.parse(response.body)
  end

  def entry(date:, amount:, card: carrier, installment_count: nil)
    credit = { element_type: 2, payment_method_type: 3, account_id: card.id, amount: amount }
    credit[:installment_count] = installment_count if installment_count
    { date: date, store_name: 'アプリ', debits: [ { element_type: 5, account_id: food.id, item_name: 'ゲーム', amount: amount } ],
      credits: [ credit ] }
  end

  def buy(**args)
    post '/journal-entries', params: entry(**args).to_json, headers: headers
    expect(response).to have_http_status(:created)
    body['journal_id']
  end

  # 元の仕訳から、引き落とし仕訳をたどる（[請求, 口座の引き落とし]）
  def chain_of(journal_id)
    charge = DirectDebitJournal.find_by!(original_id: journal_id).direct_debit_id
    bank_debit = DirectDebitJournal.find_by!(original_id: charge).direct_debit_id
    [ Journal.find(charge), Journal.find(bank_debit) ]
  end

  describe 'card settings' do
    it 'shows the payment card and the paid-by-card flag' do
      get '/credit-cards', headers: headers
      expect(body.find { |c| c['id'] == carrier.id }).to include(
        'bank_account_id' => nil, 'bank_account_name' => nil, 'payment_card_id' => tcard.id, 'payment_card_name' => 'tcard'
      )

      get '/liability-accounts', headers: headers
      expect(body.to_h { |a| [ a['id'], a['paid_by_card'] ] }).to include(carrier.id => true, tcard.id => false)
    end

    it 'allows only a card paid from a bank account as the payment card, and keeps it while it is used' do
      post '/credit-cards', params: { name: 'x', cutoff_day: 31, payment_day: 15, payment_card_id: carrier.id }.to_json,
                            headers: headers
      expect(response).to have_http_status(:not_found)
      expect(body['error']).to eq('payment_card_not_found')

      put "/credit-cards/#{tcard.id}", params: { name: 'tcard', cutoff_day: 10, payment_day: 27, payment_card_id: carrier.id }.to_json,
                                       headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('payment_card_in_use')

      put "/credit-cards/#{carrier.id}", params: { name: 'ドコモ払い', cutoff_day: 31, payment_day: 15, payment_card_id: carrier.id }.to_json,
                                         headers: headers
      expect(response).to have_http_status(:not_found)

      post '/credit-cards', params: { name: 'y', cutoff_day: 31, payment_day: 15, bank_account_id: bank.id,
                                      payment_card_id: tcard.id }.to_json, headers: headers
      expect(response).to have_http_status(:unprocessable_content)

      delete "/credit-cards/#{tcard.id}", headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('credit_card_in_use')
    end
  end

  describe 'purchases' do
    it 'becomes a payment of the paying card on the charge day, then a bank debit on its payment day' do
      journal_id = buy(date: '2026-10-05', amount: 1_000)

      charge, bank_debit = chain_of(journal_id)
      # 11/15 は日曜だが、カードへの請求はずらさない
      expect(charge.journal_dt).to eq(Date.new(2026, 11, 15))
      expect(charge.debits.map { |d| [ d.account_id, d.amount.to_i ] }).to eq([ [ carrier.id, 1_000 ] ])
      expect(charge.credits.map { |c| [ c.element_type.to_i, c.payment_method_type, c.account_id, c.amount.to_i ] })
        .to eq([ [ 2, 3, tcard.id, 1_000 ] ])
      # tcard は 10 日締め・27 日払い。11/15 は締め日の後なので 12/27（日曜）→ 12/28
      expect(bank_debit.journal_dt).to eq(Date.new(2026, 12, 28))
      expect(bank_debit.debits.map { |d| [ d.account_id, d.amount.to_i ] }).to eq([ [ tcard.id, 1_000 ] ])
      expect(bank_debit.credits.map { |c| [ c.account_id, c.amount.to_i ] }).to eq([ [ bank.id, 1_000 ] ])
    end

    it 'rebuilds both debits when the purchase is changed, and deletes both with it' do
      journal_id = buy(date: '2026-10-05', amount: 1_000)
      old_ids = chain_of(journal_id).map(&:id)

      put "/journal-entries/#{journal_id}", params: entry(date: '2026-11-03', amount: 1_500).to_json, headers: headers
      expect(response).to have_http_status(:ok)
      new_id = body['journal_id']
      expect(Journal.where(id: old_ids)).to be_empty
      charge, bank_debit = chain_of(new_id)
      expect([ charge.journal_dt, bank_debit.journal_dt ]).to eq([ Date.new(2026, 12, 15), Date.new(2027, 1, 27) ])

      delete "/journals/#{new_id}", headers: headers
      expect(response).to have_http_status(:no_content)
      expect(Journal.where(id: [ new_id, charge.id, bank_debit.id ])).to be_empty
      expect(DirectDebitJournal.where(original_id: [ new_id, charge.id ])).to be_empty
    end

    it 'refuses installments, revolving the charge and changing the charge date' do
      post '/journal-entries', params: entry(date: '2026-10-05', amount: 1_000, installment_count: 2).to_json, headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('invalid_installment')

      purchase_id = buy(date: '2026-10-05', amount: 1_000)
      charge, bank_debit = chain_of(purchase_id)

      # 仕訳の貸方に、引き落とし先がカードのカードでの払いかが出る（画面は「リボにする」を出さない）
      get "/journals/#{purchase_id}", headers: headers
      expect(body['credits'].sole).to include('account_id' => carrier.id, 'paid_by_card' => true)
      get "/journals/#{bank_debit.id}", headers: headers
      expect(body['credits'].sole['paid_by_card']).to be(false)

      travel_to(Time.zone.local(2026, 10, 10, 12)) do
        put "/journals/#{purchase_id}/revolving", params: { revolving: true }.to_json, headers: headers
      end
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('revolving_not_set')

      travel_to(Time.zone.local(2026, 10, 10, 12)) do
        put "/journals/#{charge.id}/revolving", params: { revolving: true }.to_json, headers: headers
      end
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('card_payment_required')

      put "/direct-debit-journals/#{charge.id}", params: { payment_date: '2026-11-16' }.to_json, headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('card_charge_date_not_editable')

      # 口座の引き落としの日は、いつも通り変えられる
      put "/direct-debit-journals/#{bank_debit.id}", params: { payment_date: '2026-12-29' }.to_json, headers: headers
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'GET /card-usages' do
    it 'shows the card paid by a card on the purchase week, and the paying card on the charge week' do
      buy(date: '2026-10-05', amount: 1_000)

      get '/card-usages', params: { date: '2026-10-05' }, headers: headers
      expect(body['banks'].flat_map { |b| b['cards'].map { |c| c['account_id'] } }).to eq([ tcard.id ])
      expect(body['paid_by_cards']).to eq([
        { 'payment_card_id' => tcard.id, 'payment_card_name' => 'tcard', 'amount' => 1_000,
          'cards' => [ { 'account_id' => carrier.id, 'account_name' => 'ドコモ払い', 'amount' => 1_000 } ] }
      ])
      expect(body['total']).to eq(1_000)

      get '/card-usages', params: { date: '2026-11-15' }, headers: headers
      expect(body['banks'].sole['cards']).to eq([ { 'account_id' => tcard.id, 'account_name' => 'tcard', 'amount' => 1_000 } ])
      expect(body['paid_by_cards'].sole['amount']).to eq(0)
    end
  end

  describe 'recurring entries paid by a card paid by a card' do
    it 'plans the bank debit of the paying card' do
      create(:recurring_entry, user: user, name: 'アプリの月額', amount: 500, debit_account_id: food.id,
                               credit_element_type: 2, credit_account_id: carrier.id, day_of_month: 5,
                               start_date: Date.new(2026, 10, 1))

      rows = ActiveRecord::Base.connection.select_all(
        ActiveRecord::Base.sanitize_sql_array([
          "SELECT * FROM get_recurring_account_movements(?, ?, ?::DATE, ?::DATE)",
          user.id, bank.id, '2026-10-01', '2026-12-31'
        ])
      ).to_a

      # 10/5 の回 → 11/15 に tcard → 12/28 に口座。11/5 の回 → 12/15 → 1/27（期間の外）
      expect(rows.map { |r| [ r['movement_date'].to_s, r['withdrawal'].to_i ] }).to eq([ [ '2026-12-28', 500 ] ])
    end
  end
end
