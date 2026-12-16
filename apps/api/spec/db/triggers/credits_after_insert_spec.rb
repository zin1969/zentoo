# frozen_string_literal: true

require "rails_helper"

# credits への INSERT 後に、クレジットカード払いの引き落とし仕訳が自動で作られることを確認する。
# トリガーは直接呼ばず、仕訳登録（insert_journal_entry）を通して副作用を検証する。
RSpec.describe "credits_after_insert trigger" do
  let(:user) { create(:user, :masa) }
  let(:repository) { Journals::InsertJournalEntry.new }

  let!(:expense) { create(:expense_account, :eating_out, :common) }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: user) }
  let!(:jal) { create(:liability_account, :jal, user: user) }
  let!(:tcard) { create(:liability_account, :tcard, user: user) }

  before do
    create(:credit_card, :jal, user: user, liability_account: jal, bank_account: bank)
    create(:credit_card, :tcard, user: user, liability_account: tcard, bank_account: bank)
  end

  def register(date:, credit:, debits: [ { item_name: "バー", amount: 3_300 } ])
    repository.insert_journal_entry!(
      journal_data: {
        date: date,
        user_id: user.id,
        store_name: "Aquavit 001",
        debits: debits.map { |d| d.merge(element_type: 5, account_id: expense.id) },
        credits: [ credit.merge(amount: debits.sum { |d| d[:amount] }) ]
      }
    )
  end

  def card_payment(account)
    { element_type: 2, payment_method_type: 3, account_id: account.id }
  end

  context "when paying by credit card" do
    let!(:journal_id) { register(date: "2025-11-09", credit: card_payment(tcard), debits: [ { item_name: "バー", amount: 3_740 } ]) }
    let(:direct_debit) { DirectDebitJournal.find_by!(original_id: journal_id) }
    let(:debit_journal) { Journal.find(direct_debit.direct_debit_id) }

    it "creates a journal on the payment date, copying store name and user" do
      expect(debit_journal.journal_dt).to eq(Date.new(2025, 11, 27))
      expect(debit_journal.store_name).to eq("Aquavit 001")
      expect(debit_journal.user_id).to eq(user.id)
      expect(direct_debit.user_id).to eq(user.id)
    end

    it "debits the card liability and credits the bank account" do
      debit = debit_journal.debits.sole
      expect([ debit.element_type, debit.account_id, debit.item_name, debit.amount.to_i ])
        .to eq([ 2, tcard.id, "バー", 3_740 ])

      credit = debit_journal.credits.sole
      expect([ credit.element_type, credit.payment_method_type, credit.account_id, credit.amount.to_i ])
        .to eq([ 1, 2, bank.id, 3_740 ])
    end

    it "does not create a second direct debit for the generated journal" do
      expect(DirectDebitJournal.count).to eq(1)
      expect(Journal.count).to eq(2)
    end
  end

  it "joins the item names of the original journal" do
    journal_id = register(
      date: "2025-11-09",
      credit: card_payment(tcard),
      debits: [ { item_name: "ビール", amount: 1_000 }, { item_name: "つまみ", amount: 800 } ]
    )

    debit_journal = Journal.find(DirectDebitJournal.find_by!(original_id: journal_id).direct_debit_id)

    expect(debit_journal.debits.sole.item_name).to eq("ビール,つまみ")
    expect(debit_journal.debits.sole.amount.to_i).to eq(1_800)
  end

  it "does not create a direct debit for cash payments" do
    register(date: "2025-11-09", credit: { element_type: 1, payment_method_type: 1, account_id: cash.id })

    expect(DirectDebitJournal.count).to eq(0)
    expect(Journal.count).to eq(1)
  end

  it "raises CreditCardSettingNotFound and creates nothing when the card has no setting" do
    card_without_setting = create(:liability_account, :paypay, user: user)

    expect {
      ActiveRecord::Base.transaction(requires_new: true) do
        register(date: "2025-11-09", credit: card_payment(card_without_setting))
      end
    }.to raise_error(Journals::InsertJournalEntry::CreditCardSettingNotFound)

    expect(Journal.count).to eq(0)
  end
  # 分割払い（M49）。引き落とし仕訳を回数分作り、元金と手数料は等分して端数は 1 回目に入れる
  context "when paying by credit card in installments" do
    let!(:fee_account) { create(:expense_account, :common, :fee) }

    def register_installments(count:, fee:, amount: 10_000)
      register(
        date: "2025-11-09",
        credit: card_payment(tcard).merge(installment_count: count, installment_fee: fee),
        debits: [ { item_name: "冷蔵庫", amount: amount } ]
      )
    end

    def installments(journal_id)
      DirectDebitJournal.where(original_id: journal_id).order(:installment_number).map do |ddj|
        journal = Journal.find(ddj.direct_debit_id)
        card = journal.debits.find { |d| d.element_type.to_i == 2 }
        fee = journal.debits.find { |d| d.element_type.to_i == 5 }

        [ ddj.installment_number, ddj.installment_count, journal.journal_dt, card.amount.to_i, fee&.amount&.to_i,
          journal.credits.sole.amount.to_i ]
      end
    end

    it "creates one direct debit a month, splitting the principal and the fee with the remainder on the first" do
      journal_id = register_installments(count: 3, fee: 601)

      # 10 日締め・27 日払い。12/27 は土曜なので 12/29（月）
      expect(installments(journal_id)).to eq([
        [ 1, 3, Date.new(2025, 11, 27), 3_334, 201, 3_535 ],
        [ 2, 3, Date.new(2025, 12, 29), 3_333, 200, 3_533 ],
        [ 3, 3, Date.new(2026, 1, 27), 3_333, 200, 3_533 ]
      ])
    end

    it "puts the fee on the common expense account and keeps the item names on the card debit" do
      journal_id = register_installments(count: 2, fee: 100)
      journal = Journal.find(DirectDebitJournal.find_by!(original_id: journal_id, installment_number: 1).direct_debit_id)

      fee = journal.debits.find { |d| d.element_type.to_i == 5 }
      expect([ fee.account_id, fee.item_name ]).to eq([ fee_account.id, "分割払いの手数料" ])
      expect(journal.debits.find { |d| d.element_type.to_i == 2 }.item_name).to eq("冷蔵庫")
    end

    it "does not create the fee debit when there is no fee" do
      journal_id = register_installments(count: 2, fee: 0)

      expect(installments(journal_id).map { |row| row[4] }).to eq([ nil, nil ])
    end

    it "starts from the month after the next when bought after the cutoff day" do
      journal_id = register(
        date: "2025-11-11",
        credit: card_payment(tcard).merge(installment_count: 2, installment_fee: 0),
        debits: [ { item_name: "冷蔵庫", amount: 10_000 } ]
      )

      expect(installments(journal_id).map { |row| row[2] }).to eq([ Date.new(2025, 12, 29), Date.new(2026, 1, 27) ])
    end

    it "keeps a single payment without the installment number" do
      journal_id = register(date: "2025-11-09", credit: card_payment(tcard))

      expect(DirectDebitJournal.find_by!(original_id: journal_id))
        .to have_attributes(installment_number: nil, installment_count: nil)
    end

    it "raises InvalidInstallment for installments on a cash payment" do
      expect {
        ActiveRecord::Base.transaction(requires_new: true) do
          register(date: "2025-11-09", credit: { element_type: 1, payment_method_type: 1, account_id: cash.id, installment_count: 3 })
        end
      }.to raise_error(Journals::InsertJournalEntry::InvalidInstallment)
    end

    it "uses the own fee account added on the accounts screen, before the common one" do
      own_fee = create(:expense_account, :fee, user: user)
      journal_id = register_installments(count: 2, fee: 100)
      journal = Journal.find(DirectDebitJournal.find_by!(original_id: journal_id, installment_number: 1).direct_debit_id)

      expect(journal.debits.find { |d| d.element_type.to_i == 5 }.account_id).to eq(own_fee.id)
    end

    it "does not use the fee account of another user" do
      fee_account.destroy!
      create(:expense_account, :fee, user: create(:user, name: "hanako"))

      expect {
        ActiveRecord::Base.transaction(requires_new: true) do
          register_installments(count: 3, fee: 300)
        end
      }.to raise_error(Journals::InsertJournalEntry::InstallmentFeeAccountNotFound)
    end

    it "raises InstallmentFeeAccountNotFound when the fee expense account is missing" do
      fee_account.destroy!

      expect {
        ActiveRecord::Base.transaction(requires_new: true) do
          register_installments(count: 3, fee: 300)
        end
      }.to raise_error(Journals::InsertJournalEntry::InstallmentFeeAccountNotFound)

      expect(Journal.count).to eq(0)
    end
  end
end
