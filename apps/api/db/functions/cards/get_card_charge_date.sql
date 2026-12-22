CREATE OR REPLACE FUNCTION get_card_charge_date(
  cutoff_day INT,
  payment_day INT,
  journal_date DATE
)
RETURNS DATE
LANGUAGE plpgsql AS $$
DECLARE
  v_first_date_of_month DATE;
  v_cutoff_date DATE;
  v_months_ahead INT;
  v_payment_month DATE;
BEGIN
  -- カードで払うカード（M53。キャリア決済など）の、払うカードに請求される日。
  -- 締め日・支払日の決め方は get_payment_date と同じだが、銀行の引き落としではないので、土日・祝日でずらさない
  v_first_date_of_month := DATE_TRUNC('month', journal_date)::DATE;

  v_cutoff_date := LEAST(
    v_first_date_of_month + (cutoff_day - 1),
    get_last_date_of_month(EXTRACT(YEAR FROM journal_date)::INT, EXTRACT(MONTH FROM journal_date)::INT)
  );

  IF cutoff_day < payment_day THEN
    v_months_ahead := CASE WHEN journal_date <= v_cutoff_date THEN 0 ELSE 1 END;
  ELSE
    v_months_ahead := CASE WHEN journal_date <= v_cutoff_date THEN 1 ELSE 2 END;
  END IF;

  v_payment_month := (v_first_date_of_month + (v_months_ahead * INTERVAL '1 month'))::DATE;

  RETURN LEAST(
    v_payment_month + (payment_day - 1),
    get_last_date_of_month(EXTRACT(YEAR FROM v_payment_month)::INT, EXTRACT(MONTH FROM v_payment_month)::INT)
  );
END;
$$;
