class AddUncategorizedReminderHiddenToUsers < ActiveRecord::Migration[8.1]
  # ホームの「未分類の支出」の案内（M56）を出さない人は true。科目を分けない人には、案内が出続けるため
  def change
    add_column :users, :uncategorized_reminder_hidden, :boolean, null: false, default: false
  end
end
