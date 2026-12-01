class AddInvestmentKindToAssetAccounts < ActiveRecord::Migration[8.1]
  # 種別「投資」の口座に、1 = 株式（株数で管理する。M18）か 2 = 投資信託・年金（購入金額だけで管理する）かを持たせる（M22）。
  # 種別「投資」以外の口座は持たない。
  # 今ある投資の口座は、株数を持つ明細があれば株式、無ければ投資信託・年金にする（NISA・iDeCo のファンドの口座が投資信託・年金になる）。
  # 株の DB 関数（保有株・売買・株の開始残高）は、株式の口座だけを銘柄として扱うようにする。
  # 関数は CREATE OR REPLACE なので、down では以前の定義へ戻さない（down のあとは、株式・投資信託を区別せずに動かない）
  def up
    execute <<~SQL
      ALTER TABLE asset_accounts ADD COLUMN investment_kind INTEGER;

      UPDATE asset_accounts aa
         SET investment_kind = CASE
           WHEN EXISTS (
             SELECT 1 FROM debits d WHERE d.element_type = 1 AND d.account_id = aa.id AND d.shares IS NOT NULL
           ) OR EXISTS (
             SELECT 1 FROM credits c WHERE c.element_type = 1 AND c.account_id = aa.id AND c.shares IS NOT NULL
           ) THEN 1
           ELSE 2
         END
       WHERE aa.asset_type = 5;

      ALTER TABLE asset_accounts
        ADD CONSTRAINT asset_account_investment_kind CHECK (
          (asset_type = 5 AND investment_kind IN (1, 2))
          OR (asset_type <> 5 AND investment_kind IS NULL)
        );
    SQL

    create_function 'stocks/get_stock_holdings.sql'
    create_function 'stocks/create_stock_buy_journal.sql'
    create_function 'stocks/create_stock_sell_journal.sql'
    create_function 'stocks/create_opening_stock_balance_journal.sql'
  end

  def down
    execute <<~SQL
      ALTER TABLE asset_accounts DROP CONSTRAINT asset_account_investment_kind;
      ALTER TABLE asset_accounts DROP COLUMN investment_kind;
    SQL
  end
end
