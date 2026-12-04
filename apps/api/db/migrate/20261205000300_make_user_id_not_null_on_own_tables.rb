class MakeUserIdNotNullOnOwnTables < ActiveRecord::Migration[8.1]
  # 他の人のデータの総点検（M29）。口座・カード・仕訳は、いつも誰かひとりのもの（共通のものは無い）。
  # 登録では必ず本人が入るが、列が NULL を許していると、バグや手作業で持ち主の無い行ができてしまうので、DB でも防ぐ。
  # NULL を共通として扱うのは、費用科目・収益科目・資本科目だけ（この 3 つは変えない）。
  # NULL の行があると失敗する（先に docs/deployment.md の手順で、本番に NULL の行が無いことを確かめる）
  TABLES = %i[asset_accounts liability_accounts credit_cards journals debits credits direct_debit_journals].freeze

  def change
    TABLES.each { |table| change_column_null table, :user_id, false }
  end
end
