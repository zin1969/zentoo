CREATE OR REPLACE FUNCTION create_loan_opening_journal(
  journal_date DATE,
  liability_account_id INT,
  amount INT,
  user_id INT
)
RETURNS INTEGER
LANGUAGE plpgsql AS $$
DECLARE
  v_loan_name TEXT;
  v_equity_account_id BIGINT;
  v_new_journal_id INT;
  OPENING_ITEM_NAME CONSTANT TEXT := 'ローンの開始残高';
  EQUITY_NAME CONSTANT TEXT := '元入金';
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ELEMENT_EQUITY CONSTANT INT := 3;
  LIABILITY_TYPE_LOAN CONSTANT INT := 1;
  PAYMENT_METHOD_LOAN CONSTANT INT := 1;
BEGIN
  -- ローン（M54）の今の残りの元金。借方 元入金 / 貸方 ローン
  IF amount <= 0 THEN
    RAISE EXCEPTION 'amount must be greater than 0';
  END IF;

  -- 本人のローンだけ。存在しない科目・他ユーザーの科目・ローンではない科目は区別しない
  SELECT la.name
    INTO v_loan_name
    FROM liability_accounts la
   WHERE la.id = create_loan_opening_journal.liability_account_id
     AND la.user_id = create_loan_opening_journal.user_id
     AND la.liability_type = LIABILITY_TYPE_LOAN
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'liability_account not found: %', liability_account_id;
  END IF;

  -- 元入金科目（共通科目を優先し、無ければ本人の科目）
  SELECT ea.id
    INTO v_equity_account_id
    FROM equity_accounts ea
   WHERE ea.name = EQUITY_NAME
     AND (ea.user_id IS NULL OR ea.user_id = create_loan_opening_journal.user_id)
   ORDER BY ea.user_id NULLS FIRST
   LIMIT 1
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'equity account not found: %', EQUITY_NAME;
  END IF;

  INSERT INTO journals (journal_dt, store_name, user_id)
  VALUES (journal_date, v_loan_name, create_loan_opening_journal.user_id)
  RETURNING id INTO v_new_journal_id;

  INSERT INTO debits (journal_id, element_type, account_id, item_name, amount, user_id)
  VALUES (
    v_new_journal_id, ELEMENT_EQUITY, v_equity_account_id, OPENING_ITEM_NAME, amount,
    create_loan_opening_journal.user_id
  );

  INSERT INTO credits (journal_id, element_type, payment_method_type, account_id, amount, user_id)
  VALUES (
    v_new_journal_id, ELEMENT_LIABILITIES, PAYMENT_METHOD_LOAN, liability_account_id, amount,
    create_loan_opening_journal.user_id
  );

  RETURN v_new_journal_id;
END;
$$;
