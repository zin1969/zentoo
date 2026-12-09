class AddRecurringEntriesToBankAccountLedger < ActiveRecord::Migration[8.1]
  # 決まった収支でまだ登録していない今日以降の回を、通帳と残高不足の警告の予定に入れる（M40）。
  # get_bank_account_ledger は今日を引数で受け取り、予定の行（row_type = 'recurring'）と recurring_entry_id を返す。
  # 引数が変わるので、古い定義を消してから作る
  def up
    create_function 'recurring_entries/get_recurring_account_movements.sql'
    execute 'DROP FUNCTION get_bank_account_ledger(INT, INT, DATE, DATE)'
    create_function 'journals/get_bank_account_ledger.sql'
  end

  def down
    # CREATE OR REPLACE で上書きした関数は、以前の定義へ戻せない（git の履歴から復元する）
    raise ActiveRecord::IrreversibleMigration
  end
end
