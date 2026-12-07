class MovePointAccountsToPointType < ActiveRecord::Migration[8.1]
  # M33 の前は、ポイントを種別「電子マネー」（3）の口座で持っていた（例: 「ドトール ポイント」「nanaco ポイント」）。
  # 名前に「ポイント」を含む電子マネーの口座を種別「ポイント」（7）に移し、その口座から払った貸方の明細の
  # payment_method_type も 3 → 7 にそろえる。該当する口座が無ければ何もしない。
  # down は、種別 7 の口座を全部 3 に戻す（M33 の後に作ったポイントの口座も戻る）
  def up
    execute <<~SQL
      UPDATE credits c
         SET payment_method_type = 7
        FROM asset_accounts aa
       WHERE c.element_type = 1
         AND c.account_id = aa.id
         AND c.payment_method_type = 3
         AND aa.asset_type = 3
         AND aa.name LIKE '%ポイント%';

      UPDATE asset_accounts
         SET asset_type = 7, updated_at = CURRENT_TIMESTAMP
       WHERE asset_type = 3
         AND name LIKE '%ポイント%';
    SQL
  end

  def down
    execute <<~SQL
      UPDATE credits c
         SET payment_method_type = 3
        FROM asset_accounts aa
       WHERE c.element_type = 1
         AND c.account_id = aa.id
         AND c.payment_method_type = 7
         AND aa.asset_type = 7;

      UPDATE asset_accounts
         SET asset_type = 3, updated_at = CURRENT_TIMESTAMP
       WHERE asset_type = 7;
    SQL
  end
end
