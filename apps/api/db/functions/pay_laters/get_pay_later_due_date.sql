CREATE OR REPLACE FUNCTION get_pay_later_due_date(cutoff_day INT, due_day INT, journal_date DATE)
RETURNS DATE
LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
  v_month DATE := date_trunc('month', journal_date)::DATE;
  v_due_month DATE;
BEGIN
  -- 月ごとにまとめて請求する後払い（M52）の期日。締め日で区切り、締めた月の翌月の期日。
  -- 月に無い日（31 日など）は月末として扱う。後払いは自分で払うので、土日・祝日はずらさない
  IF EXTRACT(DAY FROM journal_date)
       > LEAST(cutoff_day, EXTRACT(DAY FROM (v_month + INTERVAL '1 month' - INTERVAL '1 day'))::INT) THEN
    v_month := (v_month + INTERVAL '1 month')::DATE;
  END IF;

  v_due_month := (v_month + INTERVAL '1 month')::DATE;

  RETURN v_due_month
         + LEAST(due_day, EXTRACT(DAY FROM (v_due_month + INTERVAL '1 month' - INTERVAL '1 day'))::INT) - 1;
END;
$$;
