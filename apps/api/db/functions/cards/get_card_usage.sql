CREATE OR REPLACE FUNCTION get_card_usage(
  user_id INT,
  from_date DATE,
  to_date DATE
)
RETURNS TABLE (
  account_id BIGINT,
  account_name TEXT,
  amount BIGINT
)
LANGUAGE plpgsql AS $$
DECLARE
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ELEMENT_EQUITY CONSTANT INT := 3;
  PAYMENT_METHOD_CREDIT_CARD CONSTANT INT := 3;
  LIABILITY_TYPE_CREDIT_CARD CONSTANT INT := 3;
BEGIN
  -- カードごとの、期間（from_date が NULL なら始めから、to_date まで。どちらも含む）の使用額。
  -- 使用額は、貸方がクレジットカードの明細（お買い物・電子マネーへのチャージ）の合計で、日付は買った日。
  -- 開始負債（借方が元入金）は、それまでの未払いで、その期間に使った額ではないので入れない。
  -- 使っていないカードも 0 で返す
  RETURN QUERY
  SELECT la.id::BIGINT,
         la.name,
         COALESCE((
           SELECT SUM(c.amount)
             FROM credits c
             JOIN journals j ON j.id = c.journal_id
            WHERE j.user_id = get_card_usage.user_id
              AND (from_date IS NULL OR j.journal_dt >= from_date)
              AND j.journal_dt <= to_date
              AND c.element_type = ELEMENT_LIABILITIES
              AND c.payment_method_type = PAYMENT_METHOD_CREDIT_CARD
              AND c.account_id = la.id
              AND NOT EXISTS (
                SELECT 1
                  FROM debits d
                 WHERE d.journal_id = j.id
                   AND d.element_type = ELEMENT_EQUITY
              )
         ), 0)::BIGINT
    FROM liability_accounts la
   WHERE la.user_id = get_card_usage.user_id
     AND la.liability_type = LIABILITY_TYPE_CREDIT_CARD
   ORDER BY la.id;
END;
$$;
