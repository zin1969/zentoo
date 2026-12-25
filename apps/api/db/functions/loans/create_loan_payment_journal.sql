CREATE OR REPLACE FUNCTION create_loan_payment_journal(
  loan_id BIGINT,
  payment_month DATE,
  payment_date DATE,
  principal INT,
  interest INT,
  user_id INT
)
RETURNS INTEGER
LANGUAGE plpgsql AS $$
DECLARE
  v_loan loans%ROWTYPE;
  v_loan_name TEXT;
  v_bank_asset_type INT;
  v_new_journal_id INT;
  PRINCIPAL_ITEM_NAME CONSTANT TEXT := 'ローンの返済';
  INTEREST_ITEM_NAME CONSTANT TEXT := 'ローンの利息';
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ELEMENT_EXPENSES CONSTANT INT := 5;
BEGIN
  -- ローン（M54）の毎月の返済。明細の通りの元金と利息で登録する。
  -- 借方 ローン（元金）と利息の費用科目（利息）/ 貸方 引き落とし口座（元金 + 利息）
  IF principal < 0 OR interest < 0 OR principal::BIGINT + interest <= 0 THEN
    RAISE EXCEPTION 'invalid loan payment: principal=%, interest=%', principal, interest;
  END IF;

  -- 存在しないローン・他ユーザーのローンは区別しない。同時に 2 つ登録して元金を超えないよう、行をロックする
  SELECT l.*
    INTO v_loan
    FROM loans l
   WHERE l.id = create_loan_payment_journal.loan_id
     AND l.user_id = create_loan_payment_journal.user_id
     FOR UPDATE
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'loan not found: %', loan_id;
  END IF;

  IF payment_month < v_loan.first_payment_month
     OR payment_month >= v_loan.first_payment_month + v_loan.payment_count * INTERVAL '1 month' THEN
    RAISE EXCEPTION 'loan payment month out of range: %', payment_month;
  END IF;

  IF EXISTS (
    SELECT 1
      FROM loan_payments lp
     WHERE lp.loan_id = v_loan.id
       AND lp.payment_month = create_loan_payment_journal.payment_month
  ) THEN
    RAISE EXCEPTION 'loan payment already registered: %', payment_month;
  END IF;

  IF principal > get_loan_balance(v_loan.id) THEN
    RAISE EXCEPTION 'loan payment exceeds balance: principal=%', principal;
  END IF;

  SELECT la.name INTO v_loan_name FROM liability_accounts la WHERE la.id = v_loan.liability_account_id;
  SELECT aa.asset_type INTO v_bank_asset_type FROM asset_accounts aa WHERE aa.id = v_loan.bank_account_id;

  INSERT INTO journals (journal_dt, store_name, user_id)
  VALUES (payment_date, v_loan_name, create_loan_payment_journal.user_id)
  RETURNING id INTO v_new_journal_id;

  IF principal > 0 THEN
    INSERT INTO debits (journal_id, element_type, account_id, item_name, amount, user_id)
    VALUES (
      v_new_journal_id, ELEMENT_LIABILITIES, v_loan.liability_account_id, PRINCIPAL_ITEM_NAME, principal,
      create_loan_payment_journal.user_id
    );
  END IF;

  IF interest > 0 THEN
    INSERT INTO debits (journal_id, element_type, account_id, item_name, amount, user_id)
    VALUES (
      v_new_journal_id, ELEMENT_EXPENSES, v_loan.interest_expense_account_id, INTEREST_ITEM_NAME, interest,
      create_loan_payment_journal.user_id
    );
  END IF;

  INSERT INTO credits (journal_id, element_type, payment_method_type, account_id, amount, user_id)
  VALUES (
    v_new_journal_id, ELEMENT_ASSETS, v_bank_asset_type, v_loan.bank_account_id, principal + interest,
    create_loan_payment_journal.user_id
  );

  INSERT INTO loan_payments (user_id, loan_id, journal_id, payment_month)
  VALUES (create_loan_payment_journal.user_id, v_loan.id, v_new_journal_id, create_loan_payment_journal.payment_month);

  RETURN v_new_journal_id;
END;
$$;
