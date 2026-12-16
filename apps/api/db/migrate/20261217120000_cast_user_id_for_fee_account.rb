class CastUserIdForFeeAccount < ActiveRecord::Migration[8.1]
  # credits.user_id は BIGINT で、get_fee_expense_account_id(INT) に合う関数が無かった（分割払いが登録できない）。
  # トリガーで INT に変えて呼ぶ
  def up
    create_trigger 'credits/credits_after_insert.sql'
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
