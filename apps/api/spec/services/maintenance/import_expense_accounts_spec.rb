# frozen_string_literal: true

require 'rails_helper'

# 費用科目を一覧（db/data/expense_accounts.yml）の形にそろえる（M21）
RSpec.describe Maintenance::ImportExpenseAccounts do
  subject(:service) { described_class.new }

  let(:user) { create(:user, :masa) }

  # 本番に入っている、以前の seed の科目
  let!(:food) { create(:expense_account, :food, :common) }
  let!(:entertainment) { create(:expense_account, :entertainment, :common) }
  let!(:transportation) { create(:expense_account, :transportation, :common) }
  let!(:education) { create(:expense_account, :education, :common) }
  let!(:eating_out) { create(:expense_account, :eating_out, :common, parent: food) }
  let!(:movie) { create(:expense_account, :movie, :common, parent: entertainment) }
  let!(:streaming) { create(:expense_account, :streaming, :common, parent: entertainment) }
  let!(:manga) { create(:expense_account, :manga, :common, parent: entertainment) }
  let!(:stock_loss) { create(:expense_account, :stock_loss, :common) }

  def tree
    ExpenseAccount.where(user_id: nil).order(:id).to_h do |account|
      [ account.name, account.parent&.name ]
    end
  end

  def kinds(actions)
    actions.group_by(&:kind).transform_values { |list| list.map(&:message) }
  end

  it 'only lists the planned changes on a dry run' do
    before_tree = tree

    actions = kinds(service.call(dry_run: true))

    expect(tree).to eq(before_tree)
    expect(actions[:rename]).to contain_exactly('食費 / 外食費 → 外食・カフェ', '交通費 → 交通・移動')
    expect(actions[:move]).to eq([ '娯楽費 / 漫画 → 親「書籍・メディア」' ])
    expect(actions[:create]).to include('食費 / 食料品', '書籍・メディア', '住居・水道光熱 / 電気', 'その他・雑費')
    expect(actions[:delete]).to contain_exactly('娯楽費 / 映画', '娯楽費 / 配信サービス', '娯楽費', '教育費')
    expect(actions[:keep]).to be_nil
  end

  it 'renames, moves, creates and deletes to match the list, keeping the ids of the reused accounts' do
    service.call(dry_run: false)

    expected = described_class.load_list.flat_map do |node|
      [ [ node[:name], nil ], *node[:children].map { |child| [ child[:name], node[:name] ] } ]
    end
    expect(tree.sort).to eq(expected.sort)

    expect(eating_out.reload.attributes.values_at('name', 'parent_id')).to eq([ '外食・カフェ', food.id ])
    expect(transportation.reload.name).to eq('交通・移動')
    expect(manga.reload.parent.name).to eq('書籍・メディア')
    expect(stock_loss.reload.name).to eq('株式売却損')
    expect(ExpenseAccount.exists?(entertainment.id)).to be(false)
  end

  it 'keeps the accounts used by a budget or a recurring entry, and still moves a budget account' do
    Budget.create!(user: user, name: '漫画', target_type: 1, expense_account_id: manga.id, period_type: 1, start_date: '2026-11-30')
    Budget.create!(user: user, name: '映画', target_type: 1, expense_account_id: movie.id, period_type: 1, start_date: '2026-11-30')
    cash = create(:asset_account, :cash, user: user)
    create(:recurring_entry, user: user, debit_account_id: education.id, credit_account_id: cash.id)

    actions = kinds(service.call(dry_run: false))

    expect(manga.reload.parent.name).to eq('書籍・メディア')
    expect(actions[:keep]).to contain_exactly(
      '娯楽費 / 映画: 仕訳・予算・決まった収支のどれかで使われているので残す',
      '教育費: 仕訳・予算・決まった収支のどれかで使われているので残す',
      '娯楽費: 子科目が残るので残す'
    )
    expect(ExpenseAccount.exists?(movie.id) && ExpenseAccount.exists?(education.id)).to be(true)
    expect(ExpenseAccount.exists?(streaming.id)).to be(false)
  end

  it 'does not move an account used in journals' do
    cash = create(:asset_account, :cash, user: user)
    Journals::InsertJournalEntry.new.insert_journal_entry!(journal_data: {
      date: '2026-11-05', store_name: '本屋', user_id: user.id,
      debits: [ { element_type: 5, account_id: manga.id, item_name: '漫画', amount: 500 } ],
      credits: [ { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: 500 } ]
    })

    actions = kinds(service.call(dry_run: false))

    expect(manga.reload.parent).to eq(entertainment)
    expect(actions[:keep]).to include(
      '娯楽費 / 漫画: 仕訳で使われているので、親を変えない（手で確認してください）',
      '娯楽費: 子科目が残るので残す'
    )
  end

  it 'changes nothing when run again' do
    service.call(dry_run: false)

    expect(service.call(dry_run: true)).to eq([])
    expect { service.call(dry_run: false) }.not_to change(ExpenseAccount, :count)
  end

  it 'leaves personal accounts alone' do
    personal = create(:expense_account, user: user, name: '自分だけの科目')

    service.call(dry_run: false)

    expect(ExpenseAccount.exists?(personal.id)).to be(true)
  end
end
