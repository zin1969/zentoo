CREATE OR REPLACE FUNCTION get_budget_periods(
  user_id INT,
  from_date DATE,
  to_date DATE,
  target_budget_id BIGINT DEFAULT NULL
)
RETURNS TABLE (
  budget_id BIGINT,
  period_start DATE,
  period_end DATE,
  budget_amount BIGINT,
  used_amount BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
  ELEMENT_EXPENSES CONSTANT INT := 5;
  TARGET_EXPENSE_ACCOUNT CONSTANT INT := 1;
  TARGET_TAG CONSTANT INT := 2;
  PERIOD_WEEK CONSTANT INT := 1;
  PERIOD_MONTH CONSTANT INT := 2;
BEGIN
  -- 予算ごとに、初日が from_date〜to_date（どちらも含む）に入る期間を並べ、期間ごとの予算額と使った額を返す。
  -- target_budget_id を指定すると、その予算だけ（ユーザーの予算でなければ何も返さない）。
  -- 週は初日（月曜）で数えるので、年をまたぐ週は月曜の年に入る。
  -- 予算額は、期間の初日までに効いている額の履歴（budget_amounts）。初日より前の履歴が無ければ、いちばん古い額を使う。
  -- 使った額は、期間の中の日付（買った日）の費用の明細の合計。立替金の明細は費用ではないので入らない
  RETURN QUERY
  WITH periods AS (
    SELECT b.id AS p_budget_id,
           b.period_type AS p_period_type,
           b.target_type AS p_target_type,
           b.expense_account_id AS p_expense_account_id,
           b.tag_id AS p_tag_id,
           s.p_start
      FROM budgets b
      CROSS JOIN LATERAL (
        SELECT gs::DATE AS p_start
          FROM generate_series(
                 get_budget_period_start(b.period_type, from_date),
                 to_date,
                 CASE b.period_type
                   WHEN PERIOD_WEEK THEN INTERVAL '1 week'
                   WHEN PERIOD_MONTH THEN INTERVAL '1 month'
                   ELSE INTERVAL '1 year'
                 END
               ) AS gs
      ) s
     WHERE b.user_id = get_budget_periods.user_id
       AND (target_budget_id IS NULL OR b.id = target_budget_id)
       AND s.p_start >= from_date
  ), ranges AS (
    SELECT p.*,
           CASE p.p_period_type
             WHEN PERIOD_WEEK THEN p.p_start + 6
             WHEN PERIOD_MONTH THEN (p.p_start + INTERVAL '1 month')::DATE - 1
             ELSE (p.p_start + INTERVAL '1 year')::DATE - 1
           END AS p_end,
           (
             SELECT ba
               FROM budget_amounts ba
              WHERE ba.budget_id = p.p_budget_id
              -- 初日までに効いている額を先に、無ければいちばん古い額
              ORDER BY (ba.effective_from <= p.p_start) DESC,
                       CASE WHEN ba.effective_from <= p.p_start THEN ba.effective_from END DESC,
                       ba.effective_from
              LIMIT 1
           ) AS p_amounts
      FROM periods p
  )
  SELECT r.p_budget_id::BIGINT,
         r.p_start,
         r.p_end,
         -- 月ごとに決めた額があれば、その月の額
         COALESCE((r.p_amounts).monthly_amounts[EXTRACT(MONTH FROM r.p_start)::INT], (r.p_amounts).amount, 0)::BIGINT,
         COALESCE((
           SELECT SUM(d.amount)
             FROM debits d
             JOIN journals j ON j.id = d.journal_id
            WHERE j.user_id = get_budget_periods.user_id
              AND j.journal_dt BETWEEN r.p_start AND r.p_end
              AND d.element_type = ELEMENT_EXPENSES
              AND (
                -- 費用科目: その科目と子科目。除くタグの付いた明細は外す
                (
                  r.p_target_type = TARGET_EXPENSE_ACCOUNT
                  AND (
                    d.account_id = r.p_expense_account_id
                    OR d.account_id IN (
                      SELECT ea.id FROM expense_accounts ea WHERE ea.parent_id = r.p_expense_account_id
                    )
                  )
                  AND NOT EXISTS (
                    SELECT 1
                      FROM debit_tags dt
                      JOIN budget_excluded_tags bet ON bet.tag_id = dt.tag_id
                     WHERE dt.debit_id = d.id
                       AND bet.budget_id = r.p_budget_id
                  )
                )
                -- タグ: そのタグが付いた明細
                OR (
                  r.p_target_type = TARGET_TAG
                  AND EXISTS (
                    SELECT 1
                      FROM debit_tags dt
                     WHERE dt.debit_id = d.id
                       AND dt.tag_id = r.p_tag_id
                  )
                )
              )
         ), 0)::BIGINT
    FROM ranges r
   ORDER BY r.p_period_type, r.p_budget_id, r.p_start;
END;
$$;
