# 費用科目・資本科目は全ユーザー共通（user_id IS NULL）

# 費用科目は db/data/expense_accounts.yml の一覧から入れる（本番の rake maintenance:import_expense_accounts と同じ一覧）。
# 親のない科目がトップレベル（ダミーの root 科目は置かない）。ここでは無い科目を足すだけで、名前の変更や削除はしない
Maintenance::ImportExpenseAccounts.load_list.each do |node|
  parent = ExpenseAccount.find_or_create_by!(user: nil, parent: nil, name: node[:name])

  node[:children].each do |child|
    ExpenseAccount.find_or_create_by!(user: nil, parent: parent, name: child[:name])
  end
end
