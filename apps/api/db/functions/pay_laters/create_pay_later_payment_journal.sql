CREATE OR REPLACE FUNCTION create_pay_later_payment_journal(
  credit_ids BIGINT[],
  payment_date DATE,
  asset_account_id INT,
  fee INT,
  late_fee INT,
  user_id INT
)
RETURNS INTEGER
LANGUAGE plpgsql AS $$
DECLARE
  v_account_ids BIGINT[];
  v_count INT;
  v_amount BIGINT;
  v_service_name TEXT;
  v_asset_type INT;
  v_fee_account_id BIGINT;
  v_new_journal_id INT;
  PRINCIPAL_ITEM_NAME CONSTANT TEXT := '後払い';
  FEE_ITEM_NAME CONSTANT TEXT := '後払いの手数料';
  LATE_FEE_ITEM_NAME CONSTANT TEXT := '後払いの延滞金';
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ELEMENT_EXPENSES CONSTANT INT := 5;
  PAYMENT_METHOD_PAY_LATER CONSTANT INT := 4;
  -- 払うのに使える口座: 現金・預金・電子マネー
  SPENDABLE_ASSET_TYPES CONSTANT INT[] := ARRAY[1, 2, 3];
BEGIN
  -- 請求書で払う後払い（M52）の、1 つの請求を払った登録。請求は、まだ払っていない後払いの貸方の集まり（1 回で全部払う）。
  -- 借方 後払い（請求の額）と費用「手数料」（コンビニの手数料・延滞金）/ 貸方 払った口座
  IF fee < 0 OR late_fee < 0 THEN
    RAISE EXCEPTION 'invalid pay later fee: fee=%, late_fee=%', fee, late_fee;
  END IF;

  -- 本人の、まだ払っていない後払いの貸方で、1 つのサービスのものだけ。同時に払われないよう、行をロックする
  PERFORM 1
     FROM credits c
    WHERE c.id = ANY(credit_ids)
      FOR UPDATE
  ;

  SELECT ARRAY_AGG(DISTINCT c.account_id), COUNT(*), SUM(c.amount)
    INTO v_account_ids, v_count, v_amount
    FROM credits c
   WHERE c.id = ANY(credit_ids)
     AND c.user_id = create_pay_later_payment_journal.user_id
     AND c.element_type = ELEMENT_LIABILITIES
     AND c.payment_method_type = PAYMENT_METHOD_PAY_LATER
     AND c.pay_later_paid_journal_id IS NULL
  ;

  IF COALESCE(CARDINALITY(credit_ids), 0) = 0
     OR v_count <> (SELECT COUNT(DISTINCT x) FROM UNNEST(credit_ids) AS x)
     OR CARDINALITY(v_account_ids) <> 1 THEN
    RAISE EXCEPTION 'pay later bill not found';
  END IF;

  SELECT la.name INTO v_service_name FROM liability_accounts la WHERE la.id = v_account_ids[1];

  SELECT aa.asset_type
    INTO v_asset_type
    FROM asset_accounts aa
   WHERE aa.id = create_pay_later_payment_journal.asset_account_id
     AND aa.user_id = create_pay_later_payment_journal.user_id
     AND aa.asset_type = ANY(SPENDABLE_ASSET_TYPES)
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'asset_account not found: %', asset_account_id;
  END IF;

  IF fee + late_fee > 0 THEN
    v_fee_account_id := get_fee_expense_account_id(create_pay_later_payment_journal.user_id);

    IF v_fee_account_id IS NULL THEN
      RAISE EXCEPTION 'pay later fee expense account not found';
    END IF;
  END IF;

  INSERT INTO journals (journal_dt, store_name, user_id)
  VALUES (payment_date, v_service_name, create_pay_later_payment_journal.user_id)
  RETURNING id INTO v_new_journal_id;

  INSERT INTO debits (journal_id, element_type, account_id, item_name, amount, user_id)
  VALUES (
    v_new_journal_id, ELEMENT_LIABILITIES, v_account_ids[1], PRINCIPAL_ITEM_NAME, v_amount,
    create_pay_later_payment_journal.user_id
  );

  IF fee > 0 THEN
    INSERT INTO debits (journal_id, element_type, account_id, item_name, amount, user_id)
    VALUES (v_new_journal_id, ELEMENT_EXPENSES, v_fee_account_id, FEE_ITEM_NAME, fee, create_pay_later_payment_journal.user_id);
  END IF;

  IF late_fee > 0 THEN
    INSERT INTO debits (journal_id, element_type, account_id, item_name, amount, user_id)
    VALUES (
      v_new_journal_id, ELEMENT_EXPENSES, v_fee_account_id, LATE_FEE_ITEM_NAME, late_fee,
      create_pay_later_payment_journal.user_id
    );
  END IF;

  INSERT INTO credits (journal_id, element_type, payment_method_type, account_id, amount, user_id)
  VALUES (
    v_new_journal_id, ELEMENT_ASSETS, v_asset_type, asset_account_id, v_amount + fee + late_fee,
    create_pay_later_payment_journal.user_id
  );

  UPDATE credits c SET pay_later_paid_journal_id = v_new_journal_id WHERE c.id = ANY(credit_ids);

  RETURN v_new_journal_id;
END;
$$;
