CREATE OR REPLACE FUNCTION create_opening_revolving_balance_journal(
  journal_date DATE,
  liability_account_id INT,
  amount INT,
  user_id INT
)
RETURNS INTEGER
LANGUAGE plpgsql AS $$
DECLARE
  v_card_name TEXT;
  v_equity_account_id BIGINT;
  v_new_journal_id INT;
  OPENING_ITEM_NAME CONSTANT TEXT := 'リボの開始残高';
  EQUITY_NAME CONSTANT TEXT := '元入金';
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ELEMENT_EQUITY CONSTANT INT := 3;
  PAYMENT_METHOD_CREDIT_CARD CONSTANT INT := 3;
BEGIN
  -- 今のリボ払いの残高（M50）。借方 元入金 / 貸方 カード（リボの印付き。引き落とし仕訳は作らない）
  IF amount <= 0 THEN
    RAISE EXCEPTION 'amount must be greater than 0';
  END IF;

  -- 本人のカードで、リボの設定があるものだけ。存在しない科目・他ユーザーの科目・カードではない科目は区別しない
  SELECT la.name
    INTO v_card_name
    FROM liability_accounts la
   WHERE la.id = create_opening_revolving_balance_journal.liability_account_id
     AND la.user_id = create_opening_revolving_balance_journal.user_id
     AND la.liability_type = 3
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'liability_account not found: %', liability_account_id;
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM credit_cards cc
     WHERE cc.liability_account_id = create_opening_revolving_balance_journal.liability_account_id
       AND cc.user_id = create_opening_revolving_balance_journal.user_id
       AND cc.revolving_method IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'revolving not set for card: liability_account_id=%', liability_account_id;
  END IF;

  -- リボの開始残高はカードごとに 1 つ
  IF EXISTS (
    SELECT 1
      FROM credits c
      JOIN debits d ON d.journal_id = c.journal_id AND d.element_type = ELEMENT_EQUITY
     WHERE c.user_id = create_opening_revolving_balance_journal.user_id
       AND c.account_id = create_opening_revolving_balance_journal.liability_account_id
       AND c.element_type = ELEMENT_LIABILITIES
       AND c.revolving
  ) THEN
    RAISE EXCEPTION 'opening revolving balance already exists: liability_account_id=%', liability_account_id;
  END IF;

  -- 元入金科目（共通科目を優先し、無ければ本人の科目）
  SELECT ea.id
    INTO v_equity_account_id
    FROM equity_accounts ea
   WHERE ea.name = EQUITY_NAME
     AND (ea.user_id IS NULL OR ea.user_id = create_opening_revolving_balance_journal.user_id)
   ORDER BY ea.user_id NULLS FIRST
   LIMIT 1
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'equity account not found: %', EQUITY_NAME;
  END IF;

  INSERT INTO journals (journal_dt, store_name, user_id)
  VALUES (journal_date, v_card_name, create_opening_revolving_balance_journal.user_id)
  RETURNING id INTO v_new_journal_id;

  INSERT INTO debits (journal_id, element_type, account_id, item_name, amount, user_id)
  VALUES (
    v_new_journal_id, ELEMENT_EQUITY, v_equity_account_id, OPENING_ITEM_NAME, amount,
    create_opening_revolving_balance_journal.user_id
  );

  INSERT INTO credits (journal_id, element_type, payment_method_type, account_id, amount, user_id, revolving)
  VALUES (
    v_new_journal_id, ELEMENT_LIABILITIES, PAYMENT_METHOD_CREDIT_CARD, liability_account_id, amount,
    create_opening_revolving_balance_journal.user_id, TRUE
  );

  RETURN v_new_journal_id;
END;
$$;
