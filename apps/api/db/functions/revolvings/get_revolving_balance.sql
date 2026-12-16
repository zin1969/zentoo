CREATE OR REPLACE FUNCTION get_revolving_balance(user_id INT, liability_account_id INT)
RETURNS BIGINT
LANGUAGE plpgsql AS $$
DECLARE
  v_balance BIGINT;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
BEGIN
  -- カードのリボ払い（M50）の残高 = リボにした額（リボの印の付いたカード払いの貸方。開始残高も含む）
  --   − 登録した毎月の引き落とし（revolving_payments）の元金（カードの借方）
  SELECT COALESCE((
           SELECT SUM(c.amount)
             FROM credits c
            WHERE c.user_id = get_revolving_balance.user_id
              AND c.account_id = get_revolving_balance.liability_account_id
              AND c.element_type = ELEMENT_LIABILITIES
              AND c.revolving
         ), 0)
       - COALESCE((
           SELECT SUM(d.amount)
             FROM revolving_payments rp
             JOIN debits d ON d.journal_id = rp.journal_id
            WHERE rp.user_id = get_revolving_balance.user_id
              AND rp.liability_account_id = get_revolving_balance.liability_account_id
              AND d.element_type = ELEMENT_LIABILITIES
              AND d.account_id = get_revolving_balance.liability_account_id
         ), 0)
    INTO v_balance
  ;

  RETURN v_balance;
END;
$$;
