CREATE OR REPLACE FUNCTION get_installment_payment_date(
  cutoff_day INT,
  payment_day INT,
  journal_date DATE,
  installment_number INT
)
RETURNS DATE
LANGUAGE plpgsql AS $$
DECLARE
  v_first_date_of_month DATE;
  v_cutoff_date DATE;
  v_base_date DATE;
BEGIN
  -- 分割払い（M49）の i 回目の引き落とし日。1 回目は今までの引き落とし日（get_payment_date）で、
  -- i 回目はその i−1 か月後の支払日（月に無い日は末日、休日は次の営業日）
  IF installment_number <= 1 THEN
    RETURN get_payment_date(cutoff_day, payment_day, journal_date);
  END IF;

  v_first_date_of_month := DATE_TRUNC('month', journal_date)::DATE;

  v_cutoff_date := LEAST(
    v_first_date_of_month + (cutoff_day - 1),
    get_last_date_of_month(
      EXTRACT(YEAR FROM journal_date)::INT,
      EXTRACT(MONTH FROM journal_date)::INT
    )
  );

  -- 買った日を、同じ引き落とし月になる「月の 1 日」に置き換える（締め日より後なら翌月の 1 日）。
  -- 1 日はどの月でも締め日以前なので、月をずらしても締め日との前後が変わらない
  v_base_date := CASE
    WHEN journal_date <= v_cutoff_date THEN v_first_date_of_month
    ELSE (v_first_date_of_month + INTERVAL '1 month')::DATE
  END;

  RETURN get_payment_date(
    cutoff_day,
    payment_day,
    (v_base_date + ((installment_number - 1) * INTERVAL '1 month'))::DATE
  );
END;
$$;
