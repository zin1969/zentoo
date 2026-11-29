# frozen_string_literal: true

require 'rails_helper'
require 'rake'

# 費用科目を一覧の形にそろえるタスク（M21）
RSpec.describe 'rake maintenance:import_expense_accounts' do
  let(:task) { Rake::Task['maintenance:import_expense_accounts'] }
  let!(:transportation) { create(:expense_account, :transportation, :common) }

  before(:all) { Rails.application.load_tasks unless Rake::Task.task_defined?('maintenance:import_expense_accounts') }

  after { task.reenable }

  # タスクは環境変数で指定を受け取るので、実行の間だけ設定して元に戻す
  def run_task(confirm)
    saved = ENV.fetch('CONFIRM', nil)
    ENV['CONFIRM'] = confirm
    task.invoke
  ensure
    ENV['CONFIRM'] = saved
  end

  it 'only shows the planned changes without CONFIRM' do
    expect { run_task(nil) }.to output(/dry run.*rename\s+交通費 → 交通・移動/m).to_stdout
    expect(transportation.reload.name).to eq('交通費')
  end

  it 'applies the changes with the right CONFIRM and stops on a wrong one' do
    expect { run_task('yes') }.to raise_error(SystemExit).and output(/CONFIRM must be import-expense-accounts/).to_stderr
    task.reenable

    expect { run_task('import-expense-accounts') }.to output(/applied changes/).to_stdout
    expect(transportation.reload.name).to eq('交通・移動')
    expect(ExpenseAccount.where(user_id: nil, parent_id: nil, name: '株式売却損')).to exist
  end
end
