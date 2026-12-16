class AddInstallmentsToCredits < ActiveRecord::Migration[8.1]
  # カードの分割払い（M49）。カード払いの貸方に、支払い回数と手数料の合計を持たせる。
  # credits_after_insert トリガーが、引き落とし仕訳を回数分作る（元金と手数料は等分し、端数は 1 回目）。
  # 引き落とし仕訳の紐付けには、何回目か・何回払いかを持たせる（1 回払いは NULL）
  def up
    add_column :credits, :installment_count, :integer, null: false, default: 1
    add_column :credits, :installment_fee, :integer, null: false, default: 0

    # 回数は 1〜60。分割（2 回以上）にできるのはカード払いの貸方（負債・クレジットカード）だけ。
    # 手数料は 0 以上で、1 回払いでは 0
    add_check_constraint :credits,
                         "installment_count BETWEEN 1 AND 60 " \
                         "AND (installment_count = 1 OR (element_type = 2 AND payment_method_type = 3)) " \
                         "AND installment_fee >= 0 " \
                         "AND (installment_count > 1 OR installment_fee = 0)",
                         name: "credit_installment"

    add_column :direct_debit_journals, :installment_number, :integer
    add_column :direct_debit_journals, :installment_count, :integer

    add_check_constraint :direct_debit_journals,
                         "(installment_number IS NULL AND installment_count IS NULL) " \
                         "OR (installment_count BETWEEN 2 AND 60 AND installment_number BETWEEN 1 AND installment_count)",
                         name: "direct_debit_journal_installment"

    create_function 'cards/get_installment_payment_date.sql'
    create_trigger 'credits/credits_after_insert.sql'
    create_function 'journals/insert_journal_entry.sql'
    create_function 'journals/replace_journal_entry.sql'
  end

  def down
    # CREATE OR REPLACE で上書きした関数は、以前の定義へ戻せない（git の履歴から復元する）
    raise ActiveRecord::IrreversibleMigration
  end
end
