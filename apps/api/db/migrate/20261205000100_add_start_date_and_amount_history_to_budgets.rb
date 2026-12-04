class AddStartDateAndAmountHistoryToBudgets < ActiveRecord::Migration[8.1]
  # 予算との差異の累計（M26）。
  # - 予算に開始日（start_date）を持たせる。期間の初日（週は月曜、月は 1 日、年は 1 月 1 日）にそろえる。
  #   今ある予算は、作った日（日本時間）を含む期間の初日にする。開始日より前の期間は累計に数えない。
  # - 予算の額を履歴（budget_amounts）にする。effective_from の期間から、その額になる。
  #   今の額（budgets.amount・monthly_amounts）は、開始日から効く履歴 1 件に移し、budgets からは消す。
  # 予算の DB 関数は CREATE OR REPLACE で入れ替えるので、down はできない
  def up
    create_table :budget_amounts do |t|
      t.references :budget, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.date :effective_from, null: false
      t.integer :amount, null: false
      t.integer :monthly_amounts, array: true

      t.datetime :created_at, null: false, default: -> { "CURRENT_TIMESTAMP" }
    end

    add_index :budget_amounts, [ :budget_id, :effective_from ], unique: true
    add_check_constraint :budget_amounts, "amount >= 0", name: "budget_amount_amount"
    add_check_constraint :budget_amounts,
                         "monthly_amounts IS NULL OR (CARDINALITY(monthly_amounts) = 12 " \
                         "AND 0 <= ALL(monthly_amounts) AND array_position(monthly_amounts, NULL) IS NULL)",
                         name: "budget_amount_monthly_amounts"

    create_function 'budgets/get_budget_period_start.sql'

    execute <<~SQL
      ALTER TABLE budgets ADD COLUMN start_date DATE;

      UPDATE budgets
         SET start_date = get_budget_period_start(
               period_type, (created_at AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Tokyo')::DATE
             );

      ALTER TABLE budgets ALTER COLUMN start_date SET NOT NULL;

      INSERT INTO budget_amounts (budget_id, effective_from, amount, monthly_amounts)
      SELECT id, start_date, amount, monthly_amounts FROM budgets;

      ALTER TABLE budgets DROP CONSTRAINT budget_amount;
      ALTER TABLE budgets DROP CONSTRAINT budget_monthly_amounts;
      ALTER TABLE budgets DROP COLUMN amount;
      ALTER TABLE budgets DROP COLUMN monthly_amounts;
    SQL

    create_function 'budgets/get_budget_periods.sql'
    create_function 'budgets/get_budget_report.sql'
    create_function 'budgets/get_budget_cumulative.sql'
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
