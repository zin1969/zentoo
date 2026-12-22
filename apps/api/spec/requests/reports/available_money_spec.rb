# frozen_string_literal: true

require 'rails_helper'

# 次の給料日まで、本当に使えるお金（M41）
RSpec.describe 'GET /available-money', type: :request do
  let(:user) { create(:user, :masa) }

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:rent_account) { create(:expense_account, :common, name: '家賃') }
  let!(:subscription_account) { create(:expense_account, :common, name: 'サブスク') }
  let!(:salary_account) { create(:revenue_account, :salary, :common) }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:suica) { create(:asset_account, :suica, user: user) }
  let!(:securities) { create(:asset_account, :securities, user: user) }
  let!(:nisa) { create(:asset_account, :nisa, user: user) }
  let!(:tcard) { create(:liability_account, :tcard, user: user) }

  before do
    create(:equity_account, :original_deposit, :common)
    # 10 日締め・27 日払い
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank)

    open_balance(cash, 5_000)
    open_balance(bank, 100_000)
    open_balance(suica, 2_000)
    # 証券口座はすぐ使えるお金に入れない
    open_balance(securities, 50_000)
    buy_with_card(date: '2026-10-05', amount: 8_000)
  end

  def open_balance(account, amount)
    Journals::CreateOpeningAsset.new.create_opening_asset_balance!(
      journal_date: Date.new(2026, 10, 1), asset_type: ElementType.new(ElementType::ASSETS),
      asset_account_id: account.id, amount: Amount.new(amount), user_id: user.id
    )
  end

  def buy_with_card(date:, amount:)
    Journals::InsertJournalEntry.new.insert_journal_entry!(
      journal_data: {
        date: date, user_id: user.id, store_name: 'スーパー',
        debits: [ { element_type: 5, account_id: food.id, item_name: '食材', amount: amount } ],
        credits: [ { element_type: 2, payment_method_type: 3, account_id: tcard.id, amount: amount } ]
      }
    )
  end

  def recurring(name:, amount:, day:, **attrs)
    create(:recurring_entry, user: user, name: name, amount: amount, day_of_month: day,
                             start_date: Date.new(2026, 10, 1), **attrs)
  end

  def salary
    recurring(name: '給料', amount: 250_000, day: 25, kind: 2, debit_account_id: bank.id,
              credit_element_type: 4, credit_account_id: salary_account.id)
  end

  def rent
    recurring(name: '家賃', amount: 85_000, day: 27, debit_account_id: rent_account.id, credit_account_id: bank.id)
  end

  # トークンには期限があるので、呼ぶたびにその時刻で作る
  def available_on(time)
    travel_to(time) do
      get '/available-money', headers: { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}" }
    end
    expect(response).to have_http_status(:ok)
    JSON.parse(response.body)
  end

  context 'with a salary' do
    before do
      salary
      rent
      # カード払いのサブスク、電子マネーへのチャージ（すぐ使えるお金どうし）、NISA への積立
      recurring(name: 'Netflix', amount: 1_500, day: 22, debit_account_id: subscription_account.id,
                credit_element_type: 2, credit_account_id: tcard.id)
      recurring(name: 'チャージ', amount: 3_000, day: 21, kind: 3, debit_account_id: suica.id, credit_account_id: bank.id)
      recurring(name: '積立', amount: 10_000, day: 23, kind: 3, debit_account_id: nisa.id, credit_account_id: bank.id)
    end

    it 'counts until the day before the next payday' do
      body = available_on(Time.zone.local(2026, 10, 20, 12))

      expect(response.headers['X-Next-Token']).to be_present
      # 107,000 − カード 8,000 − (Netflix 1,500 + 積立 10,000)。家賃（27 日）は給料日の後
      expect(body).to include(
        'today' => '2026-10-20', 'payday' => '2026-10-25', 'end_date' => '2026-10-24', 'days' => 5,
        'available' => 87_500, 'per_day' => 17_500
      )
      expect(body['spendable']).to eq(
        'total' => 107_000, 'balance_total' => 107_000, 'reserved_total' => 0,
        'accounts' => [
          { 'id' => cash.id, 'name' => cash.name, 'asset_type' => 'cash', 'balance' => 5_000, 'reserved' => 0,
            'available' => 5_000 },
          { 'id' => bank.id, 'name' => bank.name, 'asset_type' => 'deposit', 'balance' => 100_000, 'reserved' => 0,
            'available' => 100_000 },
          { 'id' => suica.id, 'name' => 'Suica', 'asset_type' => 'e_money', 'balance' => 2_000, 'reserved' => 0,
            'available' => 2_000 }
        ]
      )
      expect(body['reserve_shortfalls']).to eq([])
      expect(body['cards']).to eq(
        'total' => 8_000, 'installments_later_total' => 0, 'revolving_later_total' => 0, 'revolving_interest_total' => 0,
        'accounts' => [ { 'id' => tcard.id, 'name' => 'tcard', 'balance' => 8_000, 'installments_later' => 0,
                          'revolving_later' => 0, 'revolving_interest' => 0, 'amount' => 8_000 } ]
      )
      expect(body['recurring']).to eq(
        'total' => 11_500,
        'items' => [
          { 'recurring_entry_id' => RecurringEntry.find_by!(name: 'Netflix').id, 'name' => 'Netflix', 'date' => '2026-10-22',
            'deposit' => 0, 'withdrawal' => 1_500, 'card' => true },
          { 'recurring_entry_id' => RecurringEntry.find_by!(name: '積立').id, 'name' => '積立', 'date' => '2026-10-23',
            'deposit' => 0, 'withdrawal' => 10_000, 'card' => false }
        ]
      )
    end

    it 'leaves out the occurrences already skipped, and moves to the next payday after it' do
      RecurringEntryOccurrence.create!(recurring_entry: RecurringEntry.find_by!(name: 'Netflix'),
                                       scheduled_date: Date.new(2026, 10, 22), skipped: true)

      expect(available_on(Time.zone.local(2026, 10, 20, 12))['recurring']['total']).to eq(10_000)
      # 10/25 の給料が未登録のままでも、今日が 10/25 なら次は 11/25。今日の給料は入金として入る
      body = available_on(Time.zone.local(2026, 10, 25, 12))
      expect(body).to include('payday' => '2026-11-25', 'end_date' => '2026-11-24', 'days' => 31)
      expect(body['recurring']['items'].first).to include('name' => '給料', 'date' => '2026-10-25', 'deposit' => 250_000)
    end
  end

  it 'counts until the end of the month without a salary' do
    rent

    body = available_on(Time.zone.local(2026, 10, 20, 12))

    # 107,000 − 8,000 − 家賃 85,000
    expect(body).to include('payday' => nil, 'end_date' => '2026-10-31', 'days' => 12, 'available' => 14_000, 'per_day' => 1_166)
  end

  # 取り置き額（M47）
  it 'leaves out the reserved amounts, and tells which reserves are being used' do
    bank.update!(reserved_amount: 90_000)
    cash.update!(reserved_amount: 6_000)

    body = available_on(Time.zone.local(2026, 10, 20, 12))

    # 給料が無いので月末（10/31）の時点。カード 8,000 は 10/27 に銀行から引き落とされている。
    # (5,000 − 6,000) + (92,000 − 90,000) + 2,000 − カード 0 = 3,000
    expect(body['available']).to eq(3_000)
    expect(body['spendable']).to include('total' => 3_000, 'balance_total' => 99_000, 'reserved_total' => 96_000)
    expect(body['spendable']['accounts'].first).to include('balance' => 5_000, 'reserved' => 6_000, 'available' => -1_000)
    expect(body['reserve_shortfalls']).to eq([ { 'id' => cash.id, 'name' => cash.name, 'amount' => 1_000 } ])
  end

  it 'returns no per-day amount when it runs short' do
    buy_with_card(date: '2026-10-06', amount: 120_000)

    body = available_on(Time.zone.local(2026, 10, 20, 12))

    expect(body).to include('available' => -21_000, 'per_day' => nil)
  end

  # 使うペース（M42）
  context 'with the spending pace' do
    # 9 月から毎月 25 日の給料。10/20 の前の給料日は 9/25、次は 10/25
    before do
      recurring(name: '給料', amount: 250_000, day: 25, kind: 2, debit_account_id: bank.id,
                credit_element_type: 4, credit_account_id: salary_account.id).update!(start_date: Date.new(2026, 9, 1))

      # 決まった収支から登録した家賃はペースに入れない
      rent_entry = rent
      journal_id = pay_from_bank(date: '2026-10-10', account: rent_account, amount: 30_000)
      RecurringEntryOccurrence.create!(recurring_entry: rent_entry, scheduled_date: Date.new(2026, 9, 27), journal_id: journal_id)
    end

    def pay_from_bank(date:, amount:, account: food)
      Journals::InsertJournalEntry.new.insert_journal_entry!(
        journal_data: {
          date: date, user_id: user.id, store_name: 'お店',
          debits: [ { element_type: 5, account_id: account.id, item_name: '支払い', amount: amount } ],
          credits: [ { element_type: 1, payment_method_type: 2, account_id: bank.id, amount: amount } ]
        }
      )
    end

    it 'returns the pace since the last payday, and the day the money runs out' do
      pay_from_bank(date: '2026-10-19', amount: 62_000)
      # 今日の分は、ペースに入れない
      pay_from_bank(date: '2026-10-20', amount: 1_000)

      body = available_on(Time.zone.local(2026, 10, 20, 12))

      # 使えるお金: 5,000 + (100,000 − 30,000 − 62,000 − 1,000) + 2,000 − カード 8,000 = 6,000
      # ペース: (カード 8,000 + 62,000) ÷ 9/25〜10/19 の 25 日 = 2,800。6,000 ÷ 2,800 = 2 日で、10/22 に無くなる
      expect(body).to include('available' => 6_000, 'end_date' => '2026-10-24')
      expect(body['pace']).to eq(
        'start_date' => '2026-09-25', 'days' => 25, 'spent' => 70_000, 'per_day' => 2_800, 'run_out_date' => '2026-10-22'
      )
      # 今日のふだんの支出（M46）
      expect(body['today_spent']).to eq(1_000)
    end

    it 'returns no run-out date when the money lasts until the payday' do
      body = available_on(Time.zone.local(2026, 10, 20, 12))

      expect(body['pace']).to include('spent' => 8_000, 'per_day' => 320, 'run_out_date' => nil)
    end

    it 'returns no pace for the first days after the payday' do
      expect(available_on(Time.zone.local(2026, 9, 27, 12))['pace']).to be_nil
    end

    it 'returns no run-out date when the money is already short' do
      pay_from_bank(date: '2026-10-19', amount: 90_000)

      body = available_on(Time.zone.local(2026, 10, 20, 12))

      expect(body['available']).to be_negative
      expect(body['pace']).to include('run_out_date' => nil)
    end
  end

  it 'counts the pace from the first day of the month without a salary' do
    body = available_on(Time.zone.local(2026, 10, 20, 12))

    # 10/1〜10/19 の 19 日でカード 8,000
    expect(body['pace']).to eq(
      'start_date' => '2026-10-01', 'days' => 19, 'spent' => 8_000, 'per_day' => 421, 'run_out_date' => nil
    )
  end

  # 分割払い（M49）は、期間の終わりの日より後に引き落とされる元金を、未払いのカードから引かない
  it 'subtracts only the installments paid by the end of the period' do
    create(:expense_account, :common, :fee)
    Journals::InsertJournalEntry.new.insert_journal_entry!(
      journal_data: {
        date: '2026-10-05', user_id: user.id, store_name: '家電店',
        debits: [ { element_type: 5, account_id: food.id, item_name: 'パソコン', amount: 120_000 } ],
        credits: [ { element_type: 2, payment_method_type: 3, account_id: tcard.id, amount: 120_000,
                     installment_count: 12, installment_fee: 6_000 } ]
      }
    )

    # 給料が無いので月末（10/31）まで。10/27 に、1 回払いの 8,000 と分割の 1 回目（元金 10,000、手数料 500）が引き落とされる
    body = available_on(Time.zone.local(2026, 10, 20, 12))

    # 未払いのカードは分割の残りの 110,000 だけで、全部が期間の後なので引かない
    expect(body['cards']).to eq(
      'total' => 0, 'installments_later_total' => 110_000, 'revolving_later_total' => 0, 'revolving_interest_total' => 0,
      'accounts' => [ { 'id' => tcard.id, 'name' => 'tcard', 'balance' => 110_000, 'installments_later' => 110_000,
                        'revolving_later' => 0, 'revolving_interest' => 0, 'amount' => 0 } ]
    )
    # 現金 5,000 + 預金（100,000 − 8,000 − 10,500）+ Suica 2,000
    expect(body['spendable']['total']).to eq(88_500)
    expect(body['available']).to eq(88_500)
  end

  it 'does not include the accounts of other users' do
    hanako = create(:user, name: 'hanako')
    create(:asset_account, :mizuho_tamagawa, user: hanako)

    body = available_on(Time.zone.local(2026, 10, 20, 12))

    expect(body['spendable']['accounts'].map { |a| a['id'] }).to eq([ cash.id, bank.id, suica.id ])
  end

  it 'returns 401 without a token' do
    get '/available-money'

    expect(response).to have_http_status(:unauthorized)
  end
end
