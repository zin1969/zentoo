class AddAdminToUsersAndOwnAccountNames < ActiveRecord::Migration[8.1]
  # 家族で使う（M27）。
  # - ユーザーに管理者の印を持たせる。共通の科目（user_id IS NULL）を追加・変更・削除できるのは管理者だけ。
  #   今パスワードを持つユーザー（ログインできるのは masa だけ）を管理者にする。system はログインしないので管理者にしない。
  # - 自分だけの費用科目・収益科目の名前は、そのユーザーの中で、同じ親の下で一意にする（共通の科目は index_*_on_common_name で一意）
  def up
    add_column :users, :admin, :boolean, null: false, default: false
    execute "UPDATE users SET admin = TRUE WHERE password_digest IS NOT NULL"

    %i[expense_accounts revenue_accounts].each do |table|
      add_index table, "user_id, COALESCE(parent_id, 0), name",
                unique: true, where: "user_id IS NOT NULL", name: "index_#{table}_on_own_name"
    end
  end

  def down
    %i[expense_accounts revenue_accounts].each do |table|
      remove_index table, name: "index_#{table}_on_own_name"
    end

    remove_column :users, :admin
  end
end
