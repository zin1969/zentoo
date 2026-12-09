# frozen_string_literal: true

require "rails_helper"

# 通帳に、決まった収支でまだ登録していない今日以降の回を、予定として入れる（M40）
RSpec.describe "get_bank_account_ledger with recurring entries" do
  let(:user) { create(:user, :masa) }
  let(:repository) { Reports::BankAccountLedger.new }

  let!(:rent_account) { create(:expense_account, :common, name: "家賃") }
  let!(:subscription_account) { create(:expense_account, :common, name: "サブスク") }
  let!(:salary_account) { create(:revenue_account, :salary, :common) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:mizuho) { create(:asset_account, :mizuho_tamagawa, user: user) }
  let!(:tcard) { create(:liability_account, :tcard, user: user) }

  # 毎月 25 日の給料（銀行に入る）、26 日の積立（銀行 → みずほ）、27 日の家賃（銀行から）、3 日のサブスク（tcard 払い）
  let!(:salary) do
    create(:recurring_entry, user: user, name: "給料", kind: 2, amount: 250_000, day_of_month: 25,
                             debit_account_id: bank.id, credit_element_type: 4, credit_account_id: salary_account.id,
                             start_date: Date.new(2026, 10, 1))
  end
  let!(:saving) do
    create(:recurring_entry, user: user, name: "積立", kind: 3, amount: 30_000, day_of_month: 26,
                             debit_account_id: mizuho.id, credit_account_id: bank.id, start_date: Date.new(2026, 10, 1))
  end
  let!(:rent) do
    create(:recurring_entry, user: user, name: "家賃", amount: 85_000, day_of_month: 27,
                             debit_account_id: rent_account.id, credit_account_id: bank.id, start_date: Date.new(2026, 10, 1))
  end
  let!(:subscription) do
    create(:recurring_entry, user: user, name: "Netflix", amount: 1_500, day_of_month: 3,
                             debit_account_id: subscription_account.id, credit_element_type: 2, credit_account_id: tcard.id,
                             start_date: Date.new(2026, 10, 1))
  end

  before do
    create(:equity_account, :original_deposit, :common)
    # 10 日締め・27 日払い
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank)

    Journals::CreateOpeningAsset.new.create_opening_asset_balance!(
      journal_date: Date.new(2026, 10, 1), asset_type: ElementType.new(ElementType::ASSETS),
      asset_account_id: bank.id, amount: Amount.new(100_000), user_id: user.id
    )
  end

  def ledger(from:, to:, today:, account: bank)
    ActiveRecord::Base.transaction(requires_new: true) do
      repository.list(user_id: user.id, asset_account_id: account.id, from: from, to: to, today: today)
    end
  end

  def summary(rows)
    rows.map { |r| [ r.row_type, r.entry_date, r.description, r.deposit, r.withdrawal, r.balance ] }
  end

  it "adds the pending occurrences from today, with card payments on the debit date" do
    rows = ledger(from: Date.new(2026, 10, 1), to: Date.new(2026, 11, 30), today: Date.new(2026, 10, 20))

    # サブスクの 10/3 の回は今日より前なので入らない。11/3 の回は 11/27 に引き落とされる。12/3 の回の引き落とし（12/28）は期間の外
    expect(summary(rows)).to eq([
      [ "carried_over", Date.new(2026, 9, 30), "繰越", 0, 0, 0 ],
      [ "journal", Date.new(2026, 10, 1), "開始残高", 100_000, 0, 100_000 ],
      [ "recurring", Date.new(2026, 10, 25), "給料", 250_000, 0, 350_000 ],
      [ "recurring", Date.new(2026, 10, 26), "積立", 0, 30_000, 320_000 ],
      [ "recurring", Date.new(2026, 10, 27), "家賃", 0, 85_000, 235_000 ],
      [ "recurring", Date.new(2026, 11, 25), "給料", 250_000, 0, 485_000 ],
      [ "recurring", Date.new(2026, 11, 26), "積立", 0, 30_000, 455_000 ],
      [ "recurring", Date.new(2026, 11, 27), "家賃", 0, 85_000, 370_000 ],
      [ "recurring", Date.new(2026, 11, 27), "Netflix（tcard）", 0, 1_500, 368_500 ]
    ])
    expect(rows.last.to_h.slice(:recurring_entry_id, :card_account_id, :journal_ids))
      .to eq(recurring_entry_id: subscription.id, card_account_id: tcard.id, journal_ids: [])
    expect(rows[1].recurring_entry_id).to be_nil
  end

  it "leaves out the occurrences that were registered or skipped, and those before today" do
    RecurringEntryOccurrence.create!(recurring_entry: rent, scheduled_date: Date.new(2026, 10, 27), skipped: true)

    rows = ledger(from: Date.new(2026, 10, 1), to: Date.new(2026, 10, 31), today: Date.new(2026, 10, 26))

    # 10/25 の給料は今日より前、10/27 の家賃は「今回はなし」
    expect(summary(rows).map { |row| row.first(3) }).to eq([
      [ "carried_over", Date.new(2026, 9, 30), "繰越" ],
      [ "journal", Date.new(2026, 10, 1), "開始残高" ],
      [ "recurring", Date.new(2026, 10, 26), "積立" ]
    ])
  end

  it "adds the occurrences between today and the start of the period to the carried-over balance" do
    rows = ledger(from: Date.new(2026, 11, 1), to: Date.new(2026, 11, 30), today: Date.new(2026, 10, 20))

    # 100,000 + 給料 250,000 − 積立 30,000 − 家賃 85,000
    expect(rows.first.to_h.slice(:row_type, :balance)).to eq(row_type: "carried_over", balance: 235_000)
  end

  it "shows a transfer into the account as a deposit" do
    rows = ledger(from: Date.new(2026, 10, 1), to: Date.new(2026, 10, 31), today: Date.new(2026, 10, 20), account: mizuho)

    expect(summary(rows).last).to eq([ "recurring", Date.new(2026, 10, 26), "積立", 30_000, 0, 30_000 ])
  end

  it "does not include the recurring entries of other users" do
    hanako = create(:user, name: "hanako")
    create(:recurring_entry, user: hanako, name: "他人の家賃", amount: 1_000, day_of_month: 21,
                             debit_account_id: rent_account.id, credit_account_id: bank.id, start_date: Date.new(2026, 10, 1))

    rows = ledger(from: Date.new(2026, 10, 1), to: Date.new(2026, 10, 31), today: Date.new(2026, 10, 20))

    expect(rows.map(&:description)).not_to include("他人の家賃")
  end
end
