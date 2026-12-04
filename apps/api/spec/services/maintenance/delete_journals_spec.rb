# frozen_string_literal: true

require 'rails_helper'

# 本運用の前に、テストの仕訳をまとめて消す（M21）
RSpec.describe Maintenance::DeleteJournals do
  subject(:service) { described_class.new }

  let(:user) { create(:user, :masa) }
  let(:other) { create(:user) }

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:tcard) { create(:liability_account, :tcard, user: user) }
  let!(:tag) { create(:tag, user: user) }
  let!(:budget) { Budget.create!(user: user, name: '食費', target_type: 1, expense_account_id: food.id, period_type: 1, start_date: '2026-11-30') }
  let!(:recurring) { create(:recurring_entry, user: user, debit_account_id: food.id, credit_account_id: cash.id) }
  let!(:other_cash) { create(:asset_account, :cash, user: other) }

  before do
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank)

    # カード払い（引き落とし仕訳も自動で作られる）にタグを付け、決まった収支の回の記録（登録・飛ばし）を作る
    card_journal_id = buy(user, credit: { element_type: 2, payment_method_type: 3, account_id: tcard.id }, tag_ids: [ tag.id ])
    RecurringEntryOccurrence.create!(recurring_entry: recurring, scheduled_date: Date.new(2026, 11, 1), journal_id: card_journal_id)
    RecurringEntryOccurrence.create!(recurring_entry: recurring, scheduled_date: Date.new(2026, 10, 1), skipped: true)

    buy(other, credit: { element_type: 1, payment_method_type: 1, account_id: other_cash.id })
  end

  def buy(owner, credit:, tag_ids: [])
    Journals::InsertJournalEntry.new.insert_journal_entry!(journal_data: {
      date: '2026-11-05', store_name: '店', user_id: owner.id,
      debits: [ { element_type: 5, account_id: food.id, item_name: 'パン', amount: 300, tag_ids: tag_ids } ],
      credits: [ credit.merge(amount: 300) ]
    })
  end

  it 'only counts the rows on a dry run' do
    counts = service.call(user: user, dry_run: true)

    expect(counts.to_h).to eq(
      journals: 2, debits: 2, credits: 2, debit_tags: 1, direct_debit_journals: 1, recurring_entry_occurrences: 2
    )
    expect(Journal.where(user_id: user.id).count).to eq(2)
  end

  it "deletes the user's journals and what belongs to them, and keeps the settings and other users' journals" do
    service.call(user: user, dry_run: false)

    expect(Journal.where(user_id: user.id)).to be_empty
    expect(Debit.where(user_id: user.id)).to be_empty
    expect(Credit.where(user_id: user.id)).to be_empty
    expect(DebitTag.count).to eq(0)
    expect(DirectDebitJournal.count).to eq(0)
    expect(RecurringEntryOccurrence.count).to eq(0)

    expect(Journal.where(user_id: other.id).count).to eq(1)
    expect([ cash, bank, tcard, tag, budget, recurring ].map { |record| record.class.exists?(record.id) }).to all(be(true))
    expect(CreditCard.where(user_id: user.id).count).to eq(1)
  end

  it 'lets opening balances be registered again afterwards' do
    create(:equity_account, :original_deposit, :common)
    Journals::CreateOpeningAsset.new.create_opening_asset_balance!(
      journal_date: Date.new(2026, 11, 1), asset_type: ElementType.new(1), asset_account_id: cash.id,
      amount: Amount.new(1_000), user_id: user.id
    )

    service.call(user: user, dry_run: false)

    journal_id = Journals::CreateOpeningAsset.new.create_opening_asset_balance!(
      journal_date: Date.new(2026, 11, 30), asset_type: ElementType.new(1), asset_account_id: cash.id,
      amount: Amount.new(5_000), user_id: user.id
    )
    expect(Journal.find(journal_id).journal_dt).to eq(Date.new(2026, 11, 30))
  end
end
