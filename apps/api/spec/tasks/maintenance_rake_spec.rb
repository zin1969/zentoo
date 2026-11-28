# frozen_string_literal: true

require 'rails_helper'
require 'rake'

# 本運用の前に、テストの仕訳をまとめて消すタスク（M21）
RSpec.describe 'rake maintenance:delete_journals' do
  let(:task) { Rake::Task['maintenance:delete_journals'] }
  let!(:user) { create(:user, :masa) }
  let!(:cash) { create(:asset_account, :cash, user: user) }

  before(:all) { Rails.application.load_tasks unless Rake::Task.task_defined?('maintenance:delete_journals') }

  before do
    food = create(:expense_account, :food, :common)
    Journals::InsertJournalEntry.new.insert_journal_entry!(journal_data: {
      date: '2026-11-05', store_name: '店', user_id: user.id,
      debits: [ { element_type: 5, account_id: food.id, item_name: 'パン', amount: 300 } ],
      credits: [ { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: 300 } ]
    })
  end

  after { task.reenable }

  # タスクは環境変数で指定を受け取るので、実行の間だけ設定して元に戻す
  def run_task(env)
    saved = env.keys.to_h { |key| [ key, ENV.fetch(key, nil) ] }
    env.each { |key, value| ENV[key] = value }
    task.invoke
  ensure
    saved.each { |key, value| ENV[key] = value }
  end

  it 'only shows the counts without CONFIRM' do
    expect { run_task('USER_NAME' => 'masa', 'CONFIRM' => nil) }.to output(/dry run.*journals\s+1/m).to_stdout
    expect(Journal.count).to eq(1)
  end

  it 'deletes the journals with the right CONFIRM' do
    expect { run_task('USER_NAME' => 'masa', 'CONFIRM' => 'delete-all-journals-of-masa') }
      .to output(/deleted rows for masa/).to_stdout
    expect(Journal.count).to eq(0)
    expect(AssetAccount.exists?(cash.id)).to be(true)
  end

  it 'stops on a wrong CONFIRM or an unknown user without deleting' do
    expect { run_task('USER_NAME' => 'masa', 'CONFIRM' => 'yes') }
      .to raise_error(SystemExit).and output(/CONFIRM must be delete-all-journals-of-masa/).to_stderr
    task.reenable

    expect { run_task('USER_NAME' => 'nobody', 'CONFIRM' => nil) }
      .to raise_error(SystemExit).and output(/user not found: nobody/).to_stderr
    expect(Journal.count).to eq(1)
  end
end
