class AddPayLater < ActiveRecord::Migration[8.1]
  # 請求書で払う後払い（M52）。
  # - liability_accounts.liability_type に 4（後払い）を足す
  # - pay_later_settings: サービスごとの請求の仕方。1 = 月ごとにまとめて請求（締め日・期日）、2 = 買うごとに請求（期日までの日数の目安）
  # - credits.due_date: 後払いの貸方の、払う期日（credits_before_insert トリガーが入れる）
  # - credits.pay_later_paid_journal_id: 払った登録の仕訳。払った登録を消すと NULL に戻る（未払い）
  def up
    remove_check_constraint :liability_accounts, name: "liability_account_liability_type"
    add_check_constraint :liability_accounts, "liability_type IN (1, 2, 3, 4)", name: "liability_account_liability_type"

    create_table :pay_later_settings do |t|
      t.references :user, null: false, foreign_key: true
      t.references :liability_account, null: false, foreign_key: true, index: { unique: true }
      t.integer :billing_type, null: false
      t.integer :cutoff_day
      t.integer :due_day
      t.integer :due_days

      t.timestamps
    end

    add_check_constraint :pay_later_settings,
                         "(billing_type = 1 AND cutoff_day BETWEEN 1 AND 31 AND due_day BETWEEN 1 AND 31 AND due_days IS NULL) " \
                         "OR (billing_type = 2 AND due_days BETWEEN 0 AND 365 AND cutoff_day IS NULL AND due_day IS NULL)",
                         name: "pay_later_setting_billing"

    add_column :credits, :due_date, :date
    add_reference :credits, :pay_later_paid_journal, foreign_key: { to_table: :journals, on_delete: :nullify }

    add_check_constraint :credits,
                         "(due_date IS NULL AND pay_later_paid_journal_id IS NULL) " \
                         "OR (element_type = 2 AND payment_method_type = 4 AND due_date IS NOT NULL)",
                         name: "credit_pay_later"

    create_function 'pay_laters/get_pay_later_due_date.sql'
    create_trigger 'credits/credits_before_insert.sql'
    create_function 'journals/insert_journal_entry.sql'
    create_function 'journals/delete_journal.sql'
    create_function 'pay_laters/create_pay_later_payment_journal.sql'
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
