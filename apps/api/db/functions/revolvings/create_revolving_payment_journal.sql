CREATE OR REPLACE FUNCTION create_revolving_payment_journal(
  liability_account_id INT,
  payment_date DATE,
  principal INT,
  interest INT,
  user_id INT
)
RETURNS INTEGER
LANGUAGE plpgsql AS $$
DECLARE
  v_card_name TEXT;
  v_bank_account_id BIGINT;
  v_bank_asset_type INT;
  v_fee_account_id BIGINT;
  v_new_journal_id INT;
  PRINCIPAL_ITEM_NAME CONSTANT TEXT := 'リボ払い';
  INTEREST_ITEM_NAME CONSTANT TEXT := 'リボ払いの手数料';
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ELEMENT_EXPENSES CONSTANT INT := 5;
BEGIN
  -- リボ払い（M50）の毎月の引き落とし。明細の通りの元金と利息（手数料）で登録する。
  -- 借方 カード（元金）と費用「手数料」（利息）/ 貸方 引き落とし口座（元金 + 利息）
  IF principal < 0 OR interest < 0 OR principal + interest <= 0 THEN
    RAISE EXCEPTION 'invalid revolving payment: principal=%, interest=%', principal, interest;
  END IF;

  -- 本人のカードで、リボの設定があるものだけ。存在しないカード・他ユーザーのカードは区別しない
  SELECT la.name, cc.bank_account_id
    INTO v_card_name, v_bank_account_id
    FROM liability_accounts la
    JOIN credit_cards cc ON cc.liability_account_id = la.id AND cc.user_id = la.user_id
   WHERE la.id = create_revolving_payment_journal.liability_account_id
     AND la.user_id = create_revolving_payment_journal.user_id
     AND cc.revolving_method IS NOT NULL
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'revolving not set for card: liability_account_id=%', liability_account_id;
  END IF;

  SELECT aa.asset_type INTO v_bank_asset_type FROM asset_accounts aa WHERE aa.id = v_bank_account_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'credit_card setting not found: bank_account_id=%', v_bank_account_id;
  END IF;

  -- 元金は、今のリボの残高まで
  IF principal > get_revolving_balance(create_revolving_payment_journal.user_id, liability_account_id) THEN
    RAISE EXCEPTION 'revolving payment exceeds balance: principal=%', principal;
  END IF;

  IF interest > 0 THEN
    v_fee_account_id := get_fee_expense_account_id(create_revolving_payment_journal.user_id);

    IF v_fee_account_id IS NULL THEN
      RAISE EXCEPTION 'revolving fee expense account not found';
    END IF;
  END IF;

  INSERT INTO journals (journal_dt, store_name, user_id)
  VALUES (payment_date, v_card_name, create_revolving_payment_journal.user_id)
  RETURNING id INTO v_new_journal_id;

  IF principal > 0 THEN
    INSERT INTO debits (journal_id, element_type, account_id, item_name, amount, user_id)
    VALUES (
      v_new_journal_id, ELEMENT_LIABILITIES, liability_account_id, PRINCIPAL_ITEM_NAME, principal,
      create_revolving_payment_journal.user_id
    );
  END IF;

  IF interest > 0 THEN
    INSERT INTO debits (journal_id, element_type, account_id, item_name, amount, user_id)
    VALUES (
      v_new_journal_id, ELEMENT_EXPENSES, v_fee_account_id, INTEREST_ITEM_NAME, interest,
      create_revolving_payment_journal.user_id
    );
  END IF;

  INSERT INTO credits (journal_id, element_type, payment_method_type, account_id, amount, user_id)
  VALUES (
    v_new_journal_id, ELEMENT_ASSETS, v_bank_asset_type, v_bank_account_id, principal + interest,
    create_revolving_payment_journal.user_id
  );

  INSERT INTO revolving_payments (user_id, liability_account_id, journal_id)
  VALUES (create_revolving_payment_journal.user_id, liability_account_id, v_new_journal_id);

  RETURN v_new_journal_id;
END;
$$;
