# frozen_string_literal: true

require 'rails_helper'

# リボ払いの予定（M51）を、通帳・残高不足の警告・使えるお金に入れる
RSpec.describe 'Revolving schedules in the reports', type: :request do
  let(:user) { create(:user, :masa) }

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:fee) { create(:expense_account, :fee, :common) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:tcard) { create(:liability_account, :tcard, user: user) }

  before do
    create(:equity_account, :original_deposit, :common)
    # 10 日締め・27 日払い。元金定額で毎月 10,000、年率 15%
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank,
                                 revolving_method: :principal_fixed, revolving_monthly_amount: 10_000,
                                 revolving_annual_rate: 15)
    Journals::CreateOpeningAsset.new.create_opening_asset_balance!(
      journal_date: Date.new(2026, 10, 1), asset_type: ElementType.new(ElementType::ASSETS),
      asset_account_id: bank.id, amount: Amount.new(10_000), user_id: user.id
    )
    # リボの残高 30,000。予定は 10/27 10,320（利息 320）・11/27 10,254・12/28 10,127
    Revolvings::Repository.new.create_opening_balance!(
      journal_date: Date.new(2026, 10, 1), liability_account_id: tcard.id, amount: 30_000, user_id: user.id
    )
  end

  def get_on(time, path, params = {})
    travel_to(time) do
      get path, params: params, headers: { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}" }
    end
    expect(response).to have_http_status(:ok)
    JSON.parse(response.body)
  end

  def revolving_entries(body)
    body['entries'].select { |entry| entry['row_type'] == 'revolving' }
  end

  describe 'GET /bank-account-ledgers/:id' do
    it 'puts the planned payments of the card into the balance' do
      body = get_on(Time.zone.local(2026, 10, 20, 12), "/bank-account-ledgers/#{bank.id}",
                    from: '2026-10-01', to: '2026-11-30')

      expect(body['entries'].map { |e| [ e['row_type'], e['date'], e['balance'] ] }).to eq([
        [ 'carried_over', '2026-09-30', 0 ],
        [ 'journal', '2026-10-01', 10_000 ],
        [ 'revolving', '2026-10-27', -320 ],
        [ 'revolving', '2026-11-27', -10_574 ]
      ])
      expect(revolving_entries(body).first).to include(
        'description' => 'tcard（リボの予定）', 'deposit' => 0, 'withdrawal' => 10_320, 'scheduled' => true,
        'card_account_id' => tcard.id, 'journal_ids' => [], 'items' => [], 'planned_date' => '2026-10-27', 'overdue' => false
      )
    end

    it 'puts a planned payment that has passed without being registered on today' do
      body = get_on(Time.zone.local(2026, 11, 2, 12), "/bank-account-ledgers/#{bank.id}",
                    from: '2026-10-01', to: '2026-11-30')

      expect(revolving_entries(body).first).to include('date' => '2026-11-02', 'planned_date' => '2026-10-27', 'overdue' => true)
    end

    it 'stops planning a payment once it is registered' do
      Revolvings::Repository.new.create_payment!(
        liability_account_id: tcard.id, payment_date: Date.new(2026, 10, 27), principal: 10_000, interest: 320,
        user_id: user.id
      )

      body = get_on(Time.zone.local(2026, 10, 20, 12), "/bank-account-ledgers/#{bank.id}",
                    from: '2026-10-01', to: '2026-11-30')

      expect(body['entries'].map { |e| [ e['row_type'], e['date'], e['balance'] ] }).to eq([
        [ 'carried_over', '2026-09-30', 0 ],
        [ 'journal', '2026-10-01', 10_000 ],
        [ 'journal', '2026-10-27', -320 ],
        [ 'revolving', '2026-11-27', -10_574 ]
      ])
    end

    it 'carries over the planned payments before the period' do
      body = get_on(Time.zone.local(2026, 10, 20, 12), "/bank-account-ledgers/#{bank.id}",
                    from: '2026-11-01', to: '2026-11-30')

      expect(body['entries'].map { |e| [ e['row_type'], e['date'], e['balance'] ] }).to eq([
        [ 'carried_over', '2026-10-31', -320 ],
        [ 'revolving', '2026-11-27', -10_574 ]
      ])
    end

    it 'does not plan the payments of another account' do
      other = create(:asset_account, :mizuho_tamagawa, user: user)

      body = get_on(Time.zone.local(2026, 10, 20, 12), "/bank-account-ledgers/#{other.id}",
                    from: '2026-10-01', to: '2026-11-30')

      expect(revolving_entries(body)).to be_empty
    end
  end

  describe 'GET /balance-shortfalls' do
    it 'warns on the day a planned payment runs the balance short' do
      body = get_on(Time.zone.local(2026, 10, 20, 12), '/balance-shortfalls')

      expect(body['shortfalls']).to eq([
        {
          'account' => { 'id' => bank.id, 'name' => '三菱UFJ銀行 用賀出張所' },
          'date' => '2026-10-27', 'balance' => -320, 'shortfall' => 320,
          'withdrawals' => [
            { 'row_type' => 'revolving', 'description' => 'tcard（リボの予定）', 'amount' => 10_320, 'card_account_id' => tcard.id }
          ]
        }
      ])
    end
  end

  describe 'GET /available-money' do
    it 'subtracts only the planned payments in the period, not the whole revolving balance' do
      body = get_on(Time.zone.local(2026, 10, 20, 12), '/available-money')

      # 期間は月末まで。10/27 の 10,320（元金 10,000 + 利息 320）だけを引き、11 月からの元金 20,000 は引かない
      expect(body['end_date']).to eq('2026-10-31')
      expect(body['cards']).to eq(
        'total' => 10_320, 'installments_later_total' => 0, 'revolving_later_total' => 20_000, 'revolving_interest_total' => 320,
        'accounts' => [ { 'id' => tcard.id, 'name' => 'tcard', 'balance' => 30_000, 'installments_later' => 0,
                          'revolving_later' => 20_000, 'revolving_interest' => 320, 'amount' => 10_320 } ]
      )
      expect(body['available']).to eq(-320)
    end
  end
end
