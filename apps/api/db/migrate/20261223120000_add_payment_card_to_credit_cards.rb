class AddPaymentCardToCreditCards < ActiveRecord::Migration[8.1]
  # カードの引き落とし先にカードを選べるようにする（M53。キャリア決済を、携帯料金を払うカードにつなぐ）。
  # - credit_cards.payment_card_id: 引き落とし先のカード（負債科目）。引き落とし先は預金口座かカードのどちらか
  # - 引き落とし先がカードのカードは、リボ払いの設定を持たない（分割はトリガーが断る）
  # - 請求日に「借方 このカード / 貸方 払うカード」の引き落とし仕訳を作り、そこから払うカードの口座の引き落とし仕訳ができる（2 段）
  def up
    add_reference :credit_cards, :payment_card, foreign_key: { to_table: :liability_accounts }

    add_check_constraint :credit_cards, "bank_account_id IS NULL OR payment_card_id IS NULL",
                         name: "credit_card_payment_destination"
    add_check_constraint :credit_cards, "payment_card_id IS NULL OR payment_card_id <> liability_account_id",
                         name: "credit_card_payment_card_not_self"
    add_check_constraint :credit_cards, "payment_card_id IS NULL OR revolving_method IS NULL",
                         name: "credit_card_paid_by_card_revolving"

    create_function 'cards/get_card_charge_date.sql'
    create_trigger 'credits/credits_after_insert.sql'
    create_function 'journals/delete_journal.sql'
    create_function 'journals/update_direct_debit_date.sql'
    create_function 'revolvings/set_journal_revolving.sql'
    create_function 'recurring_entries/get_recurring_account_movements.sql'
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
