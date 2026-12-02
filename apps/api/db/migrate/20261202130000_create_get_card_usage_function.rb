class CreateGetCardUsageFunction < ActiveRecord::Migration[8.1]
  # カードの週ごとの使用額（M24）。カードごとに、期間の中の日付（買った日）の、カードで払った額を集計する。
  # 表は変えない
  def up
    create_function 'cards/get_card_usage.sql'
  end

  def down
    drop_function 'get_card_usage', 'INT, DATE, DATE'
  end
end
