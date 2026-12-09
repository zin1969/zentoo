class AddEnteredAmountToDebits < ActiveRecord::Migration[8.1]
  # お買い物登録で明細に入れた金額（値引きの前。外税のときは税抜）（M37）。
  # 値引きのある仕訳を修正・コピーで元の通りに開くために持つ（% の値引きは、値引きのあとの金額から元の金額へ戻せない）。
  # 値引きのない仕訳は NULL。残高・集計は今までどおり amount で計算する
  def up
    add_column :debits, :entered_amount, :integer

    add_check_constraint :debits, "entered_amount IS NULL OR entered_amount >= 0",
                         name: "debit_entered_amount_range"

    create_function 'journals/insert_journal_entry.sql'
  end

  def down
    # CREATE OR REPLACE で上書きした関数は、以前の定義へ戻せない（git の履歴から復元する）
    raise ActiveRecord::IrreversibleMigration
  end
end
