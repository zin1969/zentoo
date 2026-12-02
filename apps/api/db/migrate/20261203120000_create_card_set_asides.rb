class CreateCardSetAsides < ActiveRecord::Migration[8.1]
  # カードの使用額と取り分け（M23）。
  # 取り分け: 週（月曜〜日曜）にカードで使った額に備えて、預金口座に入れた預入（振替）と、どの週の分かの記録。
  # 専用の画面から登録した振替だけを記録する。仕訳を削除すると記録も消え、振替を修正（作り直し）しても記録は付いたまま。
  # replace_transfer_journal は CREATE OR REPLACE なので、down では以前の定義へ戻さない
  def up
    create_table :card_set_asides do |t|
      t.references :user, null: false, foreign_key: true
      t.references :journal, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      # 週の始まり（月曜）
      t.date :week_start, null: false

      t.datetime :created_at, null: false, default: -> { "CURRENT_TIMESTAMP" }
    end

    add_index :card_set_asides, [ :user_id, :week_start ]
    add_check_constraint :card_set_asides, "EXTRACT(ISODOW FROM week_start) = 1", name: "card_set_aside_week_start_monday"

    create_function 'cards/get_card_usage.sql'
    create_function 'journals/replace_transfer_journal.sql'
  end

  def down
    drop_function 'get_card_usage', 'INT, DATE, DATE'
    drop_table :card_set_asides
  end
end
