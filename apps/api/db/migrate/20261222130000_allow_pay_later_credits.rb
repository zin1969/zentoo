class AllowPayLaterCredits < ActiveRecord::Migration[8.1]
  # 請求書で払う後払い（M52）: 負債の貸方の支払い方法に 4（後払い）を足す。
  # 20261222120000_add_pay_later で足し忘れた（開発環境では適用済みのため、別のマイグレーションにする）
  def up
    execute <<~SQL
      ALTER TABLE credits DROP CONSTRAINT credit_payment_method_type;
      ALTER TABLE credits
        ADD CONSTRAINT credit_payment_method_type CHECK (
          (element_type = 1 AND payment_method_type IN (1, 2, 3, 4, 5, 6, 7))
          OR (element_type = 2 AND payment_method_type IN (1, 2, 3, 4))
          OR (element_type IN (3, 4, 5) AND payment_method_type = 0)
        );
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
