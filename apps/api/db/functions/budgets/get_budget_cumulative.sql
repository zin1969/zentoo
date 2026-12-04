CREATE OR REPLACE FUNCTION get_budget_cumulative(
  user_id INT,
  as_of_date DATE,
  today DATE
)
RETURNS TABLE (
  budget_id BIGINT,
  from_date DATE,
  to_date DATE,
  period_count INT,
  budget_amount BIGINT,
  used_amount BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
  PERIOD_YEAR CONSTANT INT := 3;
BEGIN
  -- 週・月の予算ごとに、指定日を含む期間の年の初めから、その期間までの予算額と使った額の累計を返す（M26）。
  -- 年が変わったら 0 から数える（年をまたぐ週は月曜の年）。繰り越しはしない。
  -- 予算の開始日より前の期間と、まだ終わっていない期間（終わりが today 以降）は数えない。
  -- 年の予算は 1 年に 1 期間なので返さない。数える期間が無い予算は、件数 0・額 0 で返す
  RETURN QUERY
  SELECT b.id::BIGINT,
         MIN(p.period_start),
         MAX(p.period_end),
         COUNT(p.period_start)::INT,
         COALESCE(SUM(p.budget_amount), 0)::BIGINT,
         COALESCE(SUM(p.used_amount), 0)::BIGINT
    FROM budgets b
    LEFT JOIN LATERAL get_budget_periods(
      get_budget_cumulative.user_id,
      GREATEST(
        DATE_TRUNC('year', get_budget_period_start(b.period_type, as_of_date))::DATE,
        b.start_date
      ),
      get_budget_period_start(b.period_type, as_of_date),
      b.id
    ) p ON p.period_end < today
   WHERE b.user_id = get_budget_cumulative.user_id
     AND b.period_type <> PERIOD_YEAR
   GROUP BY b.id, b.period_type
   ORDER BY b.period_type, b.id;
END;
$$;
