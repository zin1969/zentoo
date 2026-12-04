CREATE OR REPLACE FUNCTION get_budget_report(
  user_id INT,
  as_of_date DATE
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
BEGIN
  -- 予算ごとに、指定日を含む期間（週は月曜〜日曜、月、年は 1 月〜12 月）の予算額と使った額を返す。
  -- 期間の数え方・予算額・使った額は、累計・推移と同じ get_budget_periods に任せる（M26）
  RETURN QUERY
  SELECT p.budget_id, p.period_start, p.period_end, p.budget_amount, p.used_amount
    FROM budgets b
    CROSS JOIN LATERAL get_budget_periods(
      get_budget_report.user_id,
      get_budget_period_start(b.period_type, as_of_date),
      as_of_date,
      b.id
    ) p
   WHERE b.user_id = get_budget_report.user_id
   ORDER BY b.period_type, b.id;
END;
$$;
