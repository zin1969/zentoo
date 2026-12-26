class AddUncategorizedExpenseAccount < ActiveRecord::Migration[8.1]
  # かんたん入力（M56）で科目を選ばなかった支出を入れる、共通の費用科目。
  # 本番は DB を新しく作ったときにしか seed が走らないので、ここで入れる
  def up
    execute <<~SQL
      INSERT INTO expense_accounts (name)
      SELECT '未分類'
       WHERE NOT EXISTS (
         SELECT 1 FROM expense_accounts WHERE user_id IS NULL AND parent_id IS NULL AND name = '未分類'
       );
    SQL
  end

  def down
    # 仕訳で使われているかもしれないので、科目は残す（要らなければ管理画面で消す）
  end
end
