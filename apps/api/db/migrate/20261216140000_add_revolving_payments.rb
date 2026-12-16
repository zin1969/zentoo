class AddRevolvingPayments < ActiveRecord::Migration[8.1]
  # カードのリボ払い（M50）。
  # - credit_cards: リボの方式（1 = 元金定額、2 = 元利定額）・毎月の額・年率（%）。3 つとも NULL ならリボの設定なし
  # - credits.revolving: リボにしたカード払い（あとからリボ・リボの開始残高）。引き落とし仕訳は作らず、リボの残高に積む
  # - revolving_payments: 登録した毎月の引き落としの仕訳（元金がリボの残高を減らす）
  def up
    add_column :credit_cards, :revolving_method, :integer
    add_column :credit_cards, :revolving_monthly_amount, :integer
    add_column :credit_cards, :revolving_annual_rate, :decimal, precision: 5, scale: 2

    add_check_constraint :credit_cards,
                         "(revolving_method IS NULL AND revolving_monthly_amount IS NULL AND revolving_annual_rate IS NULL) " \
                         "OR (revolving_method IN (1, 2) AND revolving_monthly_amount > 0 " \
                         "AND revolving_annual_rate >= 0 AND revolving_annual_rate <= 100)",
                         name: "credit_card_revolving"

    add_column :credits, :revolving, :boolean, null: false, default: false

    add_check_constraint :credits,
                         "NOT revolving OR (element_type = 2 AND payment_method_type = 3 AND installment_count = 1)",
                         name: "credit_revolving"

    create_table :revolving_payments do |t|
      t.references :user, null: false, foreign_key: true
      t.references :liability_account, null: false, foreign_key: true
      # 仕訳を消すと、記録も消える
      t.references :journal, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }

      t.datetime :created_at, null: false, default: -> { "CURRENT_TIMESTAMP" }
    end

    create_function 'commons/get_fee_expense_account_id.sql'
    create_trigger 'credits/credits_after_insert.sql'
    create_function 'journals/insert_journal_entry.sql'
    create_function 'revolvings/get_revolving_balance.sql'
    create_function 'revolvings/set_journal_revolving.sql'
    create_function 'revolvings/create_opening_revolving_balance_journal.sql'
    create_function 'revolvings/create_revolving_payment_journal.sql'
  end

  def down
    # CREATE OR REPLACE で上書きした関数は、以前の定義へ戻せない（git の履歴から復元する）
    raise ActiveRecord::IrreversibleMigration
  end
end
