CREATE OR REPLACE FUNCTION get_loan_balance(loan_id BIGINT)
RETURNS BIGINT
LANGUAGE plpgsql AS $$
DECLARE
  v_balance BIGINT;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
BEGIN
  -- ローン（M54）の残りの元金 = 開始残高 − 登録した返済（loan_payments）の元金（ローンの借方）
  SELECT COALESCE((
           SELECT SUM(c.amount)
             FROM credits c
            WHERE c.journal_id = l.opening_journal_id
              AND c.element_type = ELEMENT_LIABILITIES
              AND c.account_id = l.liability_account_id
         ), 0)
       - COALESCE((
           SELECT SUM(d.amount)
             FROM loan_payments lp
             JOIN debits d ON d.journal_id = lp.journal_id
            WHERE lp.loan_id = l.id
              AND d.element_type = ELEMENT_LIABILITIES
              AND d.account_id = l.liability_account_id
         ), 0)
    INTO v_balance
    FROM loans l
   WHERE l.id = get_loan_balance.loan_id
  ;

  RETURN v_balance;
END;
$$;
