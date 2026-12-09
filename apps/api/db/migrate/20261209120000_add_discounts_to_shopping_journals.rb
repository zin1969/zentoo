class AddDiscountsToShoppingJournals < ActiveRecord::Migration[8.1]
  # お買い物登録で入れた値引き（M37）。修正・コピーで元の通りに開くために、入れた値（円か %、その数）を持つ。
  # 明細の amount は今までどおり値引きのあとの税込の額で、残高・集計は amount で計算する。
  # 値引きの額・割り振りは保存せず、Web が入れた値から計算し直す。値引きのない仕訳はどれも NULL
  def up
    # 明細ごとの値引き
    add_column :debits, :discount_value, :integer
    add_column :debits, :discount_unit, :text

    add_check_constraint :debits, "(discount_value IS NULL) = (discount_unit IS NULL)",
                         name: "debit_discount_columns_together"
    add_check_constraint :debits, "discount_unit IS NULL OR discount_unit IN ('yen', 'percent')",
                         name: "debit_discount_unit"
    add_check_constraint :debits,
                         "discount_value IS NULL OR (discount_value >= 0 AND (discount_unit = 'yen' OR discount_value <= 100))",
                         name: "debit_discount_value_range"

    # レシート全体の値引き。小計から（税の前。円か %）と、合計から（税の後。円だけ）
    add_column :journals, :subtotal_discount_value, :integer
    add_column :journals, :subtotal_discount_unit, :text
    add_column :journals, :total_discount, :integer

    add_check_constraint :journals, "(subtotal_discount_value IS NULL) = (subtotal_discount_unit IS NULL)",
                         name: "journal_subtotal_discount_columns_together"
    add_check_constraint :journals, "subtotal_discount_unit IS NULL OR subtotal_discount_unit IN ('yen', 'percent')",
                         name: "journal_subtotal_discount_unit"
    add_check_constraint :journals,
                         "subtotal_discount_value IS NULL OR (subtotal_discount_value >= 0 AND " \
                         "(subtotal_discount_unit = 'yen' OR subtotal_discount_value <= 100))",
                         name: "journal_subtotal_discount_value_range"
    add_check_constraint :journals, "total_discount IS NULL OR total_discount >= 0",
                         name: "journal_total_discount_range"

    create_function 'journals/insert_journal_entry.sql'
  end

  def down
    # CREATE OR REPLACE で上書きした関数は、以前の定義へ戻せない（git の履歴から復元する）
    raise ActiveRecord::IrreversibleMigration
  end
end
