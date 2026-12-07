class AddEarnedPointsToShoppingJournals < ActiveRecord::Migration[8.1]
  # お買い物でもらったポイントを、同じ仕訳に入れられるようにする（M33）。
  # insert_journal_entry は収益の貸方を受け付け、ポイントの口座の借方の合計と同じ額か確かめる。
  # replace_journal_entry は、もらったポイントの明細があってもお買い物の仕訳として直せる
  def up
    create_function 'journals/insert_journal_entry.sql'
    create_function 'journals/replace_journal_entry.sql'
  end

  def down
    # CREATE OR REPLACE で上書きした関数は、以前の定義へ戻せない（git の履歴から復元する）
    raise ActiveRecord::IrreversibleMigration
  end
end
