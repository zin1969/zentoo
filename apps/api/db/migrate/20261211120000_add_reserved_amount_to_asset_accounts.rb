class AddReservedAmountToAssetAccounts < ActiveRecord::Migration[8.1]
  # 口座ごとの取り置き額（M47）。使わずにとっておきたい額で、次の給料日まで使えるお金（M41）の計算から除く。
  # 使えるお金に入る種別（1: 現金、2: 預金、3: 電子マネー）だけが持ち、それ以外の種別は 0
  def change
    add_column :asset_accounts, :reserved_amount, :integer, null: false, default: 0

    add_check_constraint :asset_accounts,
                         "reserved_amount >= 0 AND (asset_type IN (1, 2, 3) OR reserved_amount = 0)",
                         name: "asset_account_reserved_amount"
  end
end
