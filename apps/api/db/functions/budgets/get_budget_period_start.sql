CREATE OR REPLACE FUNCTION get_budget_period_start(
  period_type INT,
  target_date DATE
)
RETURNS DATE
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  PERIOD_WEEK CONSTANT INT := 1;
  PERIOD_MONTH CONSTANT INT := 2;
BEGIN
  -- 予算の期間の初日。週は月曜〜日曜、月は 1 日から、年は 1 月 1 日から。
  -- 予算の画面・累計・推移・開始日で、同じ区切りを使うために 1 か所にまとめる
  RETURN CASE period_type
    WHEN PERIOD_WEEK THEN target_date - (EXTRACT(ISODOW FROM target_date)::INT - 1)
    WHEN PERIOD_MONTH THEN DATE_TRUNC('month', target_date)::DATE
    ELSE DATE_TRUNC('year', target_date)::DATE
  END;
END;
$$;
