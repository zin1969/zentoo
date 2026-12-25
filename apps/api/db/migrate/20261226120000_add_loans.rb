class AddLoans < ActiveRecord::Migration[8.1]
  # ローンの返済（M54）。
  # - loans: ローン（負債科目。liability_type = 1）ごとの設定。opening_journal は今の残りの元金の開始残高の仕訳
  # - loan_terms: 返済条件。適用開始の月から、次の条件の月の前まで使う（金利の変更・利息だけの期間）
  #   repayment_type 1 = 元利均等（monthly_amount が NULL なら計算する）、2 = 利息だけ
  # - loan_payments: 登録した毎月の返済の仕訳と、どの月の回か
  def up
    create_table :loans do |t|
      t.references :user, null: false, foreign_key: true
      t.references :liability_account, null: false, foreign_key: true, index: { unique: true }
      t.references :bank_account, null: false, foreign_key: { to_table: :asset_accounts }
      t.references :interest_expense_account, null: false, foreign_key: { to_table: :expense_accounts }
      t.references :opening_journal, null: false, foreign_key: { to_table: :journals }, index: { unique: true }
      t.integer :payment_day, null: false
      # 登録したあとの最初の返済の月（1 日の日付で持つ）と、そこからの残りの回数
      t.date :first_payment_month, null: false
      t.integer :payment_count, null: false

      t.timestamps
    end

    add_check_constraint :loans, "payment_day BETWEEN 1 AND 31", name: "loan_payment_day"
    add_check_constraint :loans, "payment_count BETWEEN 1 AND 600", name: "loan_payment_count"
    add_check_constraint :loans, "EXTRACT(DAY FROM first_payment_month) = 1", name: "loan_first_payment_month"

    create_table :loan_terms do |t|
      t.references :loan, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.date :start_month, null: false
      t.decimal :annual_rate, precision: 6, scale: 3, null: false
      t.integer :repayment_type, null: false
      t.integer :monthly_amount
      t.integer :bonus_months, array: true, null: false, default: []
      t.integer :bonus_amount, null: false, default: 0

      t.timestamps
    end

    add_index :loan_terms, [ :loan_id, :start_month ], unique: true
    add_check_constraint :loan_terms, "EXTRACT(DAY FROM start_month) = 1", name: "loan_term_start_month"
    add_check_constraint :loan_terms, "annual_rate BETWEEN 0 AND 100", name: "loan_term_annual_rate"
    add_check_constraint :loan_terms,
                         "(repayment_type = 1 AND (monthly_amount IS NULL OR monthly_amount > 0) AND bonus_amount >= 0 " \
                         "AND (bonus_amount > 0) = (cardinality(bonus_months) > 0)) " \
                         "OR (repayment_type = 2 AND monthly_amount IS NULL AND bonus_amount = 0 AND cardinality(bonus_months) = 0)",
                         name: "loan_term_repayment"
    add_check_constraint :loan_terms, "bonus_months <@ ARRAY[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]", name: "loan_term_bonus_months"

    create_table :loan_payments do |t|
      t.references :user, null: false, foreign_key: true
      t.references :loan, null: false, foreign_key: true, index: false
      # 仕訳を消すと、記録も消える（その回は未登録に戻る）
      t.references :journal, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.date :payment_month, null: false

      t.datetime :created_at, null: false, default: -> { "CURRENT_TIMESTAMP" }
    end

    add_index :loan_payments, [ :loan_id, :payment_month ], unique: true
    add_check_constraint :loan_payments, "EXTRACT(DAY FROM payment_month) = 1", name: "loan_payment_month"

    create_function 'loans/get_loan_balance.sql'
    create_function 'loans/create_loan_opening_journal.sql'
    create_function 'loans/create_loan_payment_journal.sql'
    create_function 'journals/delete_journal.sql'
    create_function 'journals/replace_journal_entry.sql'
  end

  def down
    # CREATE OR REPLACE で上書きした関数は、以前の定義へ戻せない（git の履歴から復元する）
    raise ActiveRecord::IrreversibleMigration
  end
end
