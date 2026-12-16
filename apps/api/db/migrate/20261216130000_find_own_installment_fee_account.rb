class FindOwnInstallmentFeeAccount < ActiveRecord::Migration[8.1]
  # 分割払い（M49）の手数料を入れる費用「手数料」を、共通のトップレベルの科目だけでなく、
  # 本人だけの科目（管理画面で足した科目）と子科目からも探す
  def up
    create_trigger 'credits/credits_after_insert.sql'
  end

  def down
    # CREATE OR REPLACE で上書きした関数は、以前の定義へ戻せない（git の履歴から復元する）
    raise ActiveRecord::IrreversibleMigration
  end
end
