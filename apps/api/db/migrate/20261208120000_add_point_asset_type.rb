class AddPointAssetType < ActiveRecord::Migration[8.1]
  # 資産の種別に 7 = ポイント（お店・サービスのポイント）を足す（M33）。
  # ポイントで払うと、口座の種別を貸方の支払い方法（payment_method_type）に入れるので、貸方の制約も広げる。
  # down は、種別 7 の口座や仕訳が残っていると制約の追加に失敗する（消すか種別を戻してから戻す）
  def up
    execute <<~SQL
      ALTER TABLE asset_accounts DROP CONSTRAINT asset_account_asset_type;
      ALTER TABLE asset_accounts
        ADD CONSTRAINT asset_account_asset_type CHECK (asset_type IN (1, 2, 3, 4, 5, 6, 7));

      ALTER TABLE credits DROP CONSTRAINT credit_payment_method_type;
      ALTER TABLE credits
        ADD CONSTRAINT credit_payment_method_type CHECK (
          (element_type = 1 AND payment_method_type IN (1, 2, 3, 4, 5, 6, 7))
          OR (element_type = 2 AND payment_method_type IN (1, 2, 3))
          OR (element_type IN (3, 4, 5) AND payment_method_type = 0)
        );
    SQL
  end

  def down
    execute <<~SQL
      ALTER TABLE credits DROP CONSTRAINT credit_payment_method_type;
      ALTER TABLE credits
        ADD CONSTRAINT credit_payment_method_type CHECK (
          (element_type = 1 AND payment_method_type IN (1, 2, 3, 4, 5, 6))
          OR (element_type = 2 AND payment_method_type IN (1, 2, 3))
          OR (element_type IN (3, 4, 5) AND payment_method_type = 0)
        );

      ALTER TABLE asset_accounts DROP CONSTRAINT asset_account_asset_type;
      ALTER TABLE asset_accounts
        ADD CONSTRAINT asset_account_asset_type CHECK (asset_type IN (1, 2, 3, 4, 5, 6));
    SQL
  end
end
