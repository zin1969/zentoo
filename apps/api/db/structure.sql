SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: create_cash_deposit_journal(date, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_cash_deposit_journal(journal_date date, bank_account_id integer, amount integer, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  bank_account_record asset_accounts%ROWTYPE;
  v_cash_account_count INT;
  v_cash_account_id BIGINT;
  new_journal_id INT;
  DEPOSIT_ITEM_NAME CONSTANT TEXT := '預入';
  ELEMENT_ASSETS CONSTANT INT := 1;
  ASSET_TYPE_CASH CONSTANT INT := 1;
  ASSET_TYPE_DEPOSIT CONSTANT INT := 2;
  PAYMENT_METHOD_CASH CONSTANT INT := 1;
BEGIN
  IF amount <= 0 THEN
    RAISE EXCEPTION 'amount must be greater than 0';
  END IF;

  -- 預け入れ先の預金口座を取得（親仕訳の店名に使う）
  -- 存在しない科目、他ユーザーの科目、預金口座ではない科目は区別しない
  SELECT *
    INTO bank_account_record
    FROM asset_accounts
   WHERE id = bank_account_id
     AND asset_accounts.user_id = create_cash_deposit_journal.user_id
     AND asset_accounts.asset_type = ASSET_TYPE_DEPOSIT
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'asset_account not found: %', bank_account_id;
  END IF;

  -- 貸方の現金科目は、ユーザーの現金科目が 1 つだけのときに限って、それを使う
  SELECT COUNT(*), MIN(aa.id)
    INTO v_cash_account_count, v_cash_account_id
    FROM asset_accounts aa
   WHERE aa.user_id = create_cash_deposit_journal.user_id
     AND aa.asset_type = ASSET_TYPE_CASH
  ;

  IF v_cash_account_count <> 1 THEN
    RAISE EXCEPTION 'cash account not determined: count=%', v_cash_account_count;
  END IF;

  -- 親仕訳データを作成
  INSERT INTO journals (
    journal_dt, store_name, user_id
  ) VALUES (
    journal_date,
    bank_account_record.name,
    user_id
  )
  RETURNING id INTO new_journal_id;

  -- 借方: 預け入れ先の預金口座
  INSERT INTO debits (
    journal_id, element_type, account_id, item_name, amount, user_id
  ) VALUES (
    new_journal_id,
    ELEMENT_ASSETS,
    bank_account_id,
    DEPOSIT_ITEM_NAME,
    amount,
    user_id
  );

  -- 貸方: 現金
  INSERT INTO credits (
    journal_id, element_type, payment_method_type, account_id, amount, user_id
  ) VALUES (
    new_journal_id,
    ELEMENT_ASSETS,
    PAYMENT_METHOD_CASH,
    v_cash_account_id,
    amount,
    user_id
  );

  RETURN new_journal_id;
END;
$$;


--
-- Name: create_income_journal(date, integer, integer, integer, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_income_journal(journal_date date, asset_account_id integer, revenue_account_id integer, amount integer, description text, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_revenue_name TEXT;
  new_journal_id INT;
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_REVENUE CONSTANT INT := 4;
  NO_PAYMENT_METHOD CONSTANT INT := 0;
BEGIN
  IF amount <= 0 THEN
    RAISE EXCEPTION 'amount must be greater than 0';
  END IF;

  -- 入金先は本人の口座ならどれでもよい（預金・現金・電子マネー）。他人の口座と存在しない口座は区別しない
  IF NOT EXISTS (
    SELECT 1
      FROM asset_accounts aa
     WHERE aa.id = create_income_journal.asset_account_id
       AND aa.user_id = create_income_journal.user_id
  ) THEN
    RAISE EXCEPTION 'asset_account not found: %', asset_account_id;
  END IF;

  -- 収益科目は共通科目か本人の科目
  SELECT ra.name
    INTO v_revenue_name
    FROM revenue_accounts ra
   WHERE ra.id = create_income_journal.revenue_account_id
     AND (ra.user_id IS NULL OR ra.user_id = create_income_journal.user_id)
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'revenue_account not found: %', revenue_account_id;
  END IF;

  -- 摘要（支払元など）は通帳の摘要に出るので、空なら収益科目の名前を入れる
  INSERT INTO journals (
    journal_dt, store_name, user_id
  ) VALUES (
    journal_date,
    COALESCE(NULLIF(BTRIM(description), ''), v_revenue_name),
    user_id
  )
  RETURNING id INTO new_journal_id;

  -- 借方: 入金先の口座
  INSERT INTO debits (
    journal_id, element_type, account_id, item_name, amount, user_id
  ) VALUES (
    new_journal_id,
    ELEMENT_ASSETS,
    asset_account_id,
    NULL,
    amount,
    user_id
  );

  -- 貸方: 収益科目（資産・負債以外の貸方は、支払方法を持たない）
  INSERT INTO credits (
    journal_id, element_type, payment_method_type, account_id, amount, user_id
  ) VALUES (
    new_journal_id,
    ELEMENT_REVENUE,
    NO_PAYMENT_METHOD,
    revenue_account_id,
    amount,
    user_id
  );

  RETURN new_journal_id;
END;
$$;


--
-- Name: create_loan_opening_journal(date, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_loan_opening_journal(journal_date date, liability_account_id integer, amount integer, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: create_loan_payment_journal(bigint, date, date, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_loan_payment_journal(loan_id bigint, payment_month date, payment_date date, principal integer, interest integer, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: create_opening_asset_balance_journal(date, integer, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_opening_asset_balance_journal(journal_date date, asset_type integer, asset_account_id integer, amount integer, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  journal_record journals%ROWTYPE;
  asset_account_record asset_accounts%ROWTYPE;
  equity_account_record equity_accounts%ROWTYPE;
  new_journal_id INT;
  OPENING_ITEM_NAME CONSTANT TEXT := '開始残高';
  EQUITY_NAME CONSTANT TEXT := '元入金';
  EQUITY_ELEMENT_NO CONSTANT INT := 3;
BEGIN
  -- 開始資産額が 0 円未満はエラー
  IF amount <= 0 THEN
    RAISE EXCEPTION 'amount must be greater than 0';
  END IF;

  -- 開始資産科目を取得
  SELECT *
    INTO asset_account_record
    FROM asset_accounts
   WHERE id = asset_account_id
     AND asset_accounts.user_id = create_opening_asset_balance_journal.user_id
  ;

  -- 資産科目が存在しない、または他ユーザーの科目の場合のガードコード（存在有無を区別しない）
  IF NOT FOUND THEN
    RAISE EXCEPTION 'asset_account not found: %', asset_account_id;
  END IF;

  -- 同じ資産科目の開始残高が既に登録されている場合はエラー
  IF EXISTS (
    SELECT 1
      FROM debits d
     WHERE d.element_type = asset_type
       AND d.account_id = asset_account_id
       AND d.item_name = OPENING_ITEM_NAME
  ) THEN
    RAISE EXCEPTION 'opening asset already exists: %', asset_account_id;
  END IF;

  -- 元入金科目を取得
  -- 預入貸方データの科目に設定するため（共通科目を優先し、無ければ本人の科目を使う）
  SELECT *
    INTO equity_account_record
    FROM equity_accounts
   WHERE name = EQUITY_NAME
     AND (equity_accounts.user_id IS NULL
          OR equity_accounts.user_id = create_opening_asset_balance_journal.user_id)
   ORDER BY equity_accounts.user_id NULLS FIRST
   LIMIT 1
  ;

  -- 元入金科目が存在しない場合のガードコード
  IF NOT FOUND THEN
    RAISE EXCEPTION 'equity account not found: %', EQUITY_NAME;
  END IF;

  -- 親仕訳データを作成
  INSERT INTO journals (
    journal_dt, store_name, user_id
  ) VALUES (
    journal_date,
    asset_account_record.name,
    user_id
  )
  RETURNING id INTO new_journal_id;

  -- 預入借方データを作成
  INSERT INTO debits (
    journal_id, element_type, account_id, item_name, amount, user_id
  ) VALUES (
    new_journal_id,
    asset_type,
    asset_account_id,
    OPENING_ITEM_NAME,
    amount,
    user_id
  );

  -- 預入貸方データを作成
  -- 元入金固定
  INSERT INTO credits (
    journal_id, element_type, payment_method_type, account_id, amount, user_id
  ) VALUES (
    new_journal_id,
    EQUITY_ELEMENT_NO,
    0,
    equity_account_record.id,
    amount,
    user_id
  );

  -- 親仕訳データの id を返却
  RETURN new_journal_id;
END;
$$;


--
-- Name: create_opening_liability_balance_journal(date, integer, integer, date, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_opening_liability_balance_journal(journal_date date, liability_account_id integer, amount integer, payment_date date, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  liability_account_record liability_accounts%ROWTYPE;
  equity_account_record equity_accounts%ROWTYPE;
  new_journal_id INT;
  OPENING_ITEM_NAME CONSTANT TEXT := '開始残高';
  EQUITY_NAME CONSTANT TEXT := '元入金';
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ELEMENT_EQUITY CONSTANT INT := 3;
  LIABILITY_TYPE_CREDIT_CARD CONSTANT INT := 3;
  PAYMENT_METHOD_CREDIT_CARD CONSTANT INT := 3;
  DIRECT_DEBIT_PAYMENT_DATE_SETTING CONSTANT TEXT := 'app.direct_debit_payment_date';
BEGIN
  IF amount <= 0 THEN
    RAISE EXCEPTION 'amount must be greater than 0';
  END IF;

  -- 引き落とし日が開始日より前のものは、すでに支払い済みで未払いではない
  IF payment_date < journal_date THEN
    RAISE EXCEPTION 'payment date must not be before journal date: payment_date=%, journal_date=%', payment_date, journal_date;
  END IF;

  -- カード（負債科目）を取得
  -- 存在しない科目、他ユーザーの科目、カードではない科目は区別しない
  SELECT *
    INTO liability_account_record
    FROM liability_accounts
   WHERE id = liability_account_id
     AND liability_accounts.user_id = create_opening_liability_balance_journal.user_id
     AND liability_accounts.liability_type = LIABILITY_TYPE_CREDIT_CARD
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'liability_account not found: %', liability_account_id;
  END IF;

  -- 同じカード・同じ引き落とし日の開始負債が既に登録されている場合はエラー
  IF EXISTS (
    SELECT 1
      FROM debits od
      JOIN credits oc ON oc.journal_id = od.journal_id
      JOIN direct_debit_journals ddj ON ddj.original_id = od.journal_id
      JOIN journals dj ON dj.id = ddj.direct_debit_id
     WHERE od.element_type = ELEMENT_EQUITY
       AND od.item_name = OPENING_ITEM_NAME
       AND od.user_id = create_opening_liability_balance_journal.user_id
       AND oc.element_type = ELEMENT_LIABILITIES
       AND oc.account_id = liability_account_id
       AND dj.journal_dt = payment_date
  ) THEN
    RAISE EXCEPTION 'opening liability already exists: liability_account_id=%, payment_date=%', liability_account_id, payment_date;
  END IF;

  -- 元入金科目を取得（共通科目を優先し、無ければ本人の科目を使う）
  SELECT *
    INTO equity_account_record
    FROM equity_accounts
   WHERE name = EQUITY_NAME
     AND (equity_accounts.user_id IS NULL
          OR equity_accounts.user_id = create_opening_liability_balance_journal.user_id)
   ORDER BY equity_accounts.user_id NULLS FIRST
   LIMIT 1
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'equity account not found: %', EQUITY_NAME;
  END IF;

  -- 親仕訳データを作成
  INSERT INTO journals (
    journal_dt, store_name, user_id
  ) VALUES (
    journal_date,
    liability_account_record.name,
    user_id
  )
  RETURNING id INTO new_journal_id;

  -- 借方: 元入金（開始資産の貸方の逆）
  INSERT INTO debits (
    journal_id, element_type, account_id, item_name, amount, user_id
  ) VALUES (
    new_journal_id,
    ELEMENT_EQUITY,
    equity_account_record.id,
    OPENING_ITEM_NAME,
    amount,
    user_id
  );

  -- 貸方: カード（負債）
  -- credits_after_insert トリガーが引き落とし仕訳を作る。その日付に、指定された引き落とし日を使わせる
  PERFORM set_config(DIRECT_DEBIT_PAYMENT_DATE_SETTING, payment_date::TEXT, TRUE);

  INSERT INTO credits (
    journal_id, element_type, payment_method_type, account_id, amount, user_id
  ) VALUES (
    new_journal_id,
    ELEMENT_LIABILITIES,
    PAYMENT_METHOD_CREDIT_CARD,
    liability_account_id,
    amount,
    user_id
  );

  -- 同じトランザクションの後続の仕訳に影響しないよう、指定を消す
  PERFORM set_config(DIRECT_DEBIT_PAYMENT_DATE_SETTING, '', TRUE);

  RETURN new_journal_id;
END;
$$;


--
-- Name: create_opening_revolving_balance_journal(date, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_opening_revolving_balance_journal(journal_date date, liability_account_id integer, amount integer, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: create_opening_stock_balance_journal(date, integer, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_opening_stock_balance_journal(journal_date date, stock_account_id integer, shares integer, amount integer, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  new_journal_id INT;
  ELEMENT_ASSETS CONSTANT INT := 1;
  ASSET_TYPE_INVESTMENT CONSTANT INT := 5;
  INVESTMENT_KIND_STOCK CONSTANT INT := 1;
BEGIN
  IF shares <= 0 THEN
    RAISE EXCEPTION 'shares must be greater than 0';
  END IF;

  -- 株数を持てるのは銘柄（本人の種別「投資」で区分「株式」の口座）だけ。投資信託・年金は金額だけで管理する。
  -- 他ユーザーの口座と存在しない口座は、開始資産と同じく区別しない
  IF NOT EXISTS (
    SELECT 1
      FROM asset_accounts aa
     WHERE aa.id = create_opening_stock_balance_journal.stock_account_id
       AND aa.user_id = create_opening_stock_balance_journal.user_id
  ) THEN
    RAISE EXCEPTION 'asset_account not found: %', stock_account_id;
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM asset_accounts aa
     WHERE aa.id = create_opening_stock_balance_journal.stock_account_id
       AND aa.asset_type = ASSET_TYPE_INVESTMENT
       AND aa.investment_kind = INVESTMENT_KIND_STOCK
  ) THEN
    RAISE EXCEPTION 'shares require an investment account: %', stock_account_id;
  END IF;

  -- 後の日付の売りがあると、その売りの取得額（移動平均）が合わなくなる
  IF get_last_stock_sale_date(stock_account_id) > journal_date THEN
    RAISE EXCEPTION 'later stock sale exists: %', stock_account_id;
  END IF;

  -- 金額（株数 × 平均取得単価）の確認・重複の確認・元入金は、開始資産の登録と同じ
  new_journal_id := create_opening_asset_balance_journal(
    journal_date, ELEMENT_ASSETS, stock_account_id, amount, user_id
  );

  UPDATE debits d
     SET shares = create_opening_stock_balance_journal.shares
   WHERE d.journal_id = new_journal_id
     AND d.element_type = ELEMENT_ASSETS
  ;

  RETURN new_journal_id;
END;
$$;


--
-- Name: create_pay_later_payment_journal(bigint[], date, integer, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_pay_later_payment_journal(credit_ids bigint[], payment_date date, asset_account_id integer, fee integer, late_fee integer, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: create_revolving_payment_journal(integer, date, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_revolving_payment_journal(liability_account_id integer, payment_date date, principal integer, interest integer, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: create_settlement_journal(date, integer, integer, integer, integer, integer, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_settlement_journal(journal_date date, receivable_account_id integer, settled_amount integer, received_amount integer, to_account_id integer, difference_account_id integer, description text, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_receivable_name TEXT;
  v_to_type INT;
  v_difference INT;
  new_journal_id INT;
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_REVENUE CONSTANT INT := 4;
  ELEMENT_EXPENSES CONSTANT INT := 5;
  ASSET_TYPE_RECEIVABLE CONSTANT INT := 6;
BEGIN
  -- 消し込む額（立替金から減らす額）
  IF settled_amount <= 0 THEN
    RAISE EXCEPTION 'settled amount must be greater than 0';
  END IF;

  -- 受け取った額。全額おごりになったときは 0
  IF received_amount < 0 THEN
    RAISE EXCEPTION 'received amount must not be negative';
  END IF;

  -- 立替金は本人の種別「立替金」の口座。他ユーザーの口座と存在しない口座は区別しない
  SELECT aa.name
    INTO v_receivable_name
    FROM asset_accounts aa
   WHERE aa.id = create_settlement_journal.receivable_account_id
     AND aa.user_id = create_settlement_journal.user_id
     AND aa.asset_type = ASSET_TYPE_RECEIVABLE
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'receivable account not found: %', receivable_account_id;
  END IF;

  -- 入金先は本人の口座（立替金の口座は除く）。受け取りが無ければ要らない
  IF received_amount > 0 THEN
    SELECT aa.asset_type
      INTO v_to_type
      FROM asset_accounts aa
     WHERE aa.id = create_settlement_journal.to_account_id
       AND aa.user_id = create_settlement_journal.user_id
       AND aa.asset_type <> ASSET_TYPE_RECEIVABLE
    ;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'to account not found: %', to_account_id;
    END IF;
  END IF;

  -- 差額 = 消し込む額 - 受け取った額。少なく受け取ったら費用、多く受け取ったら収益にする
  v_difference := settled_amount - received_amount;

  IF v_difference > 0 AND NOT EXISTS (
    SELECT 1
      FROM expense_accounts ea
     WHERE ea.id = create_settlement_journal.difference_account_id
       AND (ea.user_id IS NULL OR ea.user_id = create_settlement_journal.user_id)
  ) THEN
    RAISE EXCEPTION 'difference account not found: %', difference_account_id;
  END IF;

  IF v_difference < 0 AND NOT EXISTS (
    SELECT 1
      FROM revenue_accounts ra
     WHERE ra.id = create_settlement_journal.difference_account_id
       AND (ra.user_id IS NULL OR ra.user_id = create_settlement_journal.user_id)
  ) THEN
    RAISE EXCEPTION 'difference account not found: %', difference_account_id;
  END IF;

  INSERT INTO journals (
    journal_dt, store_name, user_id
  ) VALUES (
    journal_date,
    COALESCE(NULLIF(BTRIM(description), ''), '精算 ' || v_receivable_name),
    user_id
  )
  RETURNING id INTO new_journal_id;

  -- 借方: 入金先（受け取った額）
  IF received_amount > 0 THEN
    INSERT INTO debits (
      journal_id, element_type, account_id, item_name, amount, user_id
    ) VALUES (
      new_journal_id, ELEMENT_ASSETS, to_account_id, NULL, received_amount, user_id
    );
  END IF;

  -- 借方: 費用（少なく受け取った分。会社に認められない分・おごり）
  IF v_difference > 0 THEN
    INSERT INTO debits (
      journal_id, element_type, account_id, item_name, amount, user_id
    ) VALUES (
      new_journal_id, ELEMENT_EXPENSES, difference_account_id, NULL, v_difference, user_id
    );
  END IF;

  -- 貸方: 立替金（消し込む額）。支払い方法は口座の種別
  INSERT INTO credits (
    journal_id, element_type, payment_method_type, account_id, amount, user_id
  ) VALUES (
    new_journal_id, ELEMENT_ASSETS, ASSET_TYPE_RECEIVABLE, receivable_account_id, settled_amount, user_id
  );

  -- 貸方: 収益（多く受け取った分）
  IF v_difference < 0 THEN
    INSERT INTO credits (
      journal_id, element_type, payment_method_type, account_id, amount, user_id
    ) VALUES (
      new_journal_id, ELEMENT_REVENUE, 0, difference_account_id, -v_difference, user_id
    );
  END IF;

  RETURN new_journal_id;
END;
$$;


--
-- Name: create_stock_buy_journal(date, integer, integer, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_stock_buy_journal(journal_date date, stock_account_id integer, securities_account_id integer, shares integer, amount integer, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_stock_name TEXT;
  new_journal_id INT;
  ELEMENT_ASSETS CONSTANT INT := 1;
  ASSET_TYPE_SECURITIES CONSTANT INT := 4;
  ASSET_TYPE_INVESTMENT CONSTANT INT := 5;
  INVESTMENT_KIND_STOCK CONSTANT INT := 1;
BEGIN
  IF shares <= 0 THEN
    RAISE EXCEPTION 'shares must be greater than 0';
  END IF;

  -- 手数料も取得額に含めるので、金額は証券口座から出ていった額
  IF amount <= 0 THEN
    RAISE EXCEPTION 'amount must be greater than 0';
  END IF;

  -- 銘柄は本人の種別「投資」で区分「株式」の口座。他ユーザーの口座・存在しない口座・投資信託の口座は区別しない
  SELECT aa.name
    INTO v_stock_name
    FROM asset_accounts aa
   WHERE aa.id = create_stock_buy_journal.stock_account_id
     AND aa.user_id = create_stock_buy_journal.user_id
     AND aa.asset_type = ASSET_TYPE_INVESTMENT
     AND aa.investment_kind = INVESTMENT_KIND_STOCK
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'stock account not found: %', stock_account_id;
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM asset_accounts aa
     WHERE aa.id = create_stock_buy_journal.securities_account_id
       AND aa.user_id = create_stock_buy_journal.user_id
       AND aa.asset_type = ASSET_TYPE_SECURITIES
  ) THEN
    RAISE EXCEPTION 'securities account not found: %', securities_account_id;
  END IF;

  -- 売りの取得額（移動平均）は、売った日までの売買から決まる。
  -- 後の日付の売りがあるところに前の日付で登録すると、その売りの取得額が合わなくなる
  IF get_last_stock_sale_date(stock_account_id) > journal_date THEN
    RAISE EXCEPTION 'later stock sale exists: %', stock_account_id;
  END IF;

  INSERT INTO journals (
    journal_dt, store_name, user_id
  ) VALUES (
    journal_date,
    '買い ' || v_stock_name,
    user_id
  )
  RETURNING id INTO new_journal_id;

  -- 借方: 銘柄（株数が増える）
  INSERT INTO debits (
    journal_id, element_type, account_id, item_name, amount, shares, user_id
  ) VALUES (
    new_journal_id,
    ELEMENT_ASSETS,
    stock_account_id,
    NULL,
    amount,
    shares,
    user_id
  );

  -- 貸方: 証券口座（預り金）
  INSERT INTO credits (
    journal_id, element_type, payment_method_type, account_id, amount, user_id
  ) VALUES (
    new_journal_id,
    ELEMENT_ASSETS,
    ASSET_TYPE_SECURITIES,
    securities_account_id,
    amount,
    user_id
  );

  RETURN new_journal_id;
END;
$$;


--
-- Name: create_stock_sell_journal(date, integer, integer, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_stock_sell_journal(journal_date date, stock_account_id integer, securities_account_id integer, shares integer, amount integer, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_stock_name TEXT;
  v_held_shares BIGINT;
  v_held_cost BIGINT;
  v_cost INT;
  v_gain_account_id BIGINT;
  v_loss_account_id BIGINT;
  new_journal_id INT;
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_REVENUE CONSTANT INT := 4;
  ELEMENT_EXPENSES CONSTANT INT := 5;
  ASSET_TYPE_SECURITIES CONSTANT INT := 4;
  ASSET_TYPE_INVESTMENT CONSTANT INT := 5;
  INVESTMENT_KIND_STOCK CONSTANT INT := 1;
  GAIN_ACCOUNT_NAME CONSTANT TEXT := '株式売却益';
  LOSS_ACCOUNT_NAME CONSTANT TEXT := '株式売却損';
BEGIN
  IF shares <= 0 THEN
    RAISE EXCEPTION 'shares must be greater than 0';
  END IF;

  -- 金額は証券口座に入った額（手数料・税金を引いたあと）
  IF amount <= 0 THEN
    RAISE EXCEPTION 'amount must be greater than 0';
  END IF;

  -- 銘柄は本人の種別「投資」で区分「株式」の口座。他ユーザーの口座・存在しない口座・投資信託の口座は区別しない
  SELECT aa.name
    INTO v_stock_name
    FROM asset_accounts aa
   WHERE aa.id = create_stock_sell_journal.stock_account_id
     AND aa.user_id = create_stock_sell_journal.user_id
     AND aa.asset_type = ASSET_TYPE_INVESTMENT
     AND aa.investment_kind = INVESTMENT_KIND_STOCK
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'stock account not found: %', stock_account_id;
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM asset_accounts aa
     WHERE aa.id = create_stock_sell_journal.securities_account_id
       AND aa.user_id = create_stock_sell_journal.user_id
       AND aa.asset_type = ASSET_TYPE_SECURITIES
  ) THEN
    RAISE EXCEPTION 'securities account not found: %', securities_account_id;
  END IF;

  -- 後の日付の売りがあると、その売りの取得額（移動平均）が合わなくなる
  IF get_last_stock_sale_date(stock_account_id) > journal_date THEN
    RAISE EXCEPTION 'later stock sale exists: %', stock_account_id;
  END IF;

  -- 売った日（含む）までの株数と取得額
  SELECT h.shares, h.cost
    INTO v_held_shares, v_held_cost
    FROM get_stock_holdings(create_stock_sell_journal.user_id, journal_date) h
   WHERE h.account_id = create_stock_sell_journal.stock_account_id
  ;

  IF NOT FOUND OR v_held_shares < shares THEN
    RAISE EXCEPTION 'insufficient shares: %', stock_account_id;
  END IF;

  -- 減らす取得額は移動平均（取得額 ÷ 株数）× 売った株数。全部売るときは端数を残さないよう取得額をそのまま減らす
  v_cost := CASE
    WHEN shares = v_held_shares THEN v_held_cost
    ELSE ROUND(v_held_cost::NUMERIC * shares / v_held_shares)
  END;

  IF v_cost <= 0 THEN
    RAISE EXCEPTION 'stock cost must be greater than 0: %', stock_account_id;
  END IF;

  -- 売却益・売却損の科目は元入金と同じく名前で探す（共通科目を優先し、無ければ本人の科目を使う）
  IF amount > v_cost THEN
    SELECT ra.id
      INTO v_gain_account_id
      FROM revenue_accounts ra
     WHERE ra.name = GAIN_ACCOUNT_NAME
       AND (ra.user_id IS NULL OR ra.user_id = create_stock_sell_journal.user_id)
     ORDER BY ra.user_id NULLS FIRST, ra.id
     LIMIT 1
    ;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'stock gain account not found: %', GAIN_ACCOUNT_NAME;
    END IF;
  ELSIF amount < v_cost THEN
    SELECT ea.id
      INTO v_loss_account_id
      FROM expense_accounts ea
     WHERE ea.name = LOSS_ACCOUNT_NAME
       AND (ea.user_id IS NULL OR ea.user_id = create_stock_sell_journal.user_id)
     ORDER BY ea.user_id NULLS FIRST, ea.id
     LIMIT 1
    ;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'stock loss account not found: %', LOSS_ACCOUNT_NAME;
    END IF;
  END IF;

  INSERT INTO journals (
    journal_dt, store_name, user_id
  ) VALUES (
    journal_date,
    '売り ' || v_stock_name,
    user_id
  )
  RETURNING id INTO new_journal_id;

  -- 借方: 証券口座（預り金）に入った額
  INSERT INTO debits (
    journal_id, element_type, account_id, item_name, amount, user_id
  ) VALUES (
    new_journal_id,
    ELEMENT_ASSETS,
    securities_account_id,
    NULL,
    amount,
    user_id
  );

  -- 借方: 売却損（取得額より安く売ったとき）
  IF v_loss_account_id IS NOT NULL THEN
    INSERT INTO debits (
      journal_id, element_type, account_id, item_name, amount, user_id
    ) VALUES (
      new_journal_id,
      ELEMENT_EXPENSES,
      v_loss_account_id,
      NULL,
      v_cost - amount,
      user_id
    );
  END IF;

  -- 貸方: 銘柄（株数と取得額が減る）
  INSERT INTO credits (
    journal_id, element_type, payment_method_type, account_id, amount, shares, user_id
  ) VALUES (
    new_journal_id,
    ELEMENT_ASSETS,
    ASSET_TYPE_INVESTMENT,
    stock_account_id,
    v_cost,
    shares,
    user_id
  );

  -- 貸方: 売却益（取得額より高く売ったとき）
  IF v_gain_account_id IS NOT NULL THEN
    INSERT INTO credits (
      journal_id, element_type, payment_method_type, account_id, amount, user_id
    ) VALUES (
      new_journal_id,
      ELEMENT_REVENUE,
      0,
      v_gain_account_id,
      amount - v_cost,
      user_id
    );
  END IF;

  RETURN new_journal_id;
END;
$$;


--
-- Name: create_transfer_journal(date, integer, integer, integer, integer, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.create_transfer_journal(journal_date date, from_element_type integer, from_account_id integer, to_account_id integer, amount integer, description text, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_to_type INT;
  v_from_type INT;
  v_payment_method INT;
  v_label TEXT;
  new_journal_id INT;
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ASSET_TYPE_CASH CONSTANT INT := 1;
  ASSET_TYPE_DEPOSIT CONSTANT INT := 2;
  ASSET_TYPE_E_MONEY CONSTANT INT := 3;
  ASSET_TYPE_RECEIVABLE CONSTANT INT := 6;
  LIABILITY_TYPE_CREDIT_CARD CONSTANT INT := 3;
  PAYMENT_METHOD_CREDIT_CARD CONSTANT INT := 3;
BEGIN
  IF amount <= 0 THEN
    RAISE EXCEPTION 'amount must be greater than 0';
  END IF;

  -- 入れる先は本人の口座。他ユーザーの口座と存在しない口座は区別しない
  SELECT aa.asset_type
    INTO v_to_type
    FROM asset_accounts aa
   WHERE aa.id = create_transfer_journal.to_account_id
     AND aa.user_id = create_transfer_journal.user_id
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'to account not found: %', to_account_id;
  END IF;

  IF from_element_type = ELEMENT_ASSETS THEN
    -- 口座から: 支払方法は口座の種別（現金・預金・電子マネー）
    SELECT aa.asset_type
      INTO v_from_type
      FROM asset_accounts aa
     WHERE aa.id = create_transfer_journal.from_account_id
       AND aa.user_id = create_transfer_journal.user_id
    ;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'from account not found: %', from_account_id;
    END IF;

    -- 立替金から返してもらうのは精算（create_settlement_journal）で登録する。差額を費用・収益にできるようにするため
    IF v_from_type = ASSET_TYPE_RECEIVABLE THEN
      RAISE EXCEPTION 'receivable must be settled: %', from_account_id;
    END IF;

    IF from_account_id = to_account_id THEN
      RAISE EXCEPTION 'from and to accounts must differ: %', from_account_id;
    END IF;

    v_payment_method := v_from_type;
  ELSIF from_element_type = ELEMENT_LIABILITIES THEN
    -- クレジットカードから: 入れられるのは電子マネーだけ（チャージ）
    IF NOT EXISTS (
      SELECT 1
        FROM liability_accounts la
       WHERE la.id = create_transfer_journal.from_account_id
         AND la.user_id = create_transfer_journal.user_id
         AND la.liability_type = LIABILITY_TYPE_CREDIT_CARD
    ) THEN
      RAISE EXCEPTION 'from account not found: %', from_account_id;
    END IF;

    IF v_to_type <> ASSET_TYPE_E_MONEY THEN
      RAISE EXCEPTION 'credit card can only charge e-money: %', to_account_id;
    END IF;

    v_payment_method := PAYMENT_METHOD_CREDIT_CARD;
  ELSE
    RAISE EXCEPTION 'from account not found: %', from_account_id;
  END IF;

  -- 摘要は通帳に出るので、空なら組み合わせから決める
  v_label := CASE
    WHEN v_to_type = ASSET_TYPE_E_MONEY THEN 'チャージ'
    WHEN v_from_type = ASSET_TYPE_DEPOSIT AND v_to_type = ASSET_TYPE_CASH THEN '引き出し'
    WHEN v_from_type = ASSET_TYPE_CASH AND v_to_type = ASSET_TYPE_DEPOSIT THEN '預入'
    ELSE '振替'
  END;

  INSERT INTO journals (
    journal_dt, store_name, user_id
  ) VALUES (
    journal_date,
    COALESCE(NULLIF(BTRIM(description), ''), v_label),
    user_id
  )
  RETURNING id INTO new_journal_id;

  -- 借方: 入れる先の口座
  INSERT INTO debits (
    journal_id, element_type, account_id, item_name, amount, user_id
  ) VALUES (
    new_journal_id,
    ELEMENT_ASSETS,
    to_account_id,
    NULL,
    amount,
    user_id
  );

  -- 貸方: 出す元。カードからのチャージは、credits_after_insert トリガーが引き落とし仕訳を作る
  INSERT INTO credits (
    journal_id, element_type, payment_method_type, account_id, amount, user_id
  ) VALUES (
    new_journal_id,
    from_element_type,
    v_payment_method,
    from_account_id,
    amount,
    user_id
  );

  RETURN new_journal_id;
END;
$$;


--
-- Name: credits_after_insert_fn(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.credits_after_insert_fn() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_credit_card credit_cards%ROWTYPE;
  v_original_journal journals%ROWTYPE;
  v_bank_asset_type INT;
  v_payment_date DATE;
  v_direct_debit_journal_id BIGINT;
  v_item_names TEXT;
  v_count INT;
  v_fee INT;
  v_fee_account_id BIGINT;
  v_number INT;
  v_principal INT;
  v_fee_amount INT;
  v_given_payment_date TEXT;
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ELEMENT_EXPENSES CONSTANT INT := 5;
  FEE_EXPENSE_ACCOUNT_NAME CONSTANT TEXT := '手数料';
  FEE_ITEM_NAME CONSTANT TEXT := '分割払いの手数料';
  PAYMENT_METHOD_CREDIT_CARD CONSTANT INT := 3;
  DIRECT_DEBIT_PAYMENT_DATE_SETTING CONSTANT TEXT := 'app.direct_debit_payment_date';
BEGIN
  -- カード払い以外は何もしない
  IF NOT (NEW.element_type = ELEMENT_LIABILITIES AND NEW.payment_method_type = PAYMENT_METHOD_CREDIT_CARD) THEN
    RETURN NEW;
  END IF;

  -- 締日・支払日・引き落とし口座を持つカード設定を取得する
  SELECT cc.*
    INTO v_credit_card
    FROM credit_cards cc
   WHERE cc.liability_account_id = NEW.account_id
     AND cc.user_id = NEW.user_id
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'credit_card setting not found: liability_account_id=%', NEW.account_id;
  END IF;

  -- 引き落とし先がカードのカード（M53。キャリア決済など）は、分割払いにしない
  IF v_credit_card.payment_card_id IS NOT NULL AND COALESCE(NEW.installment_count, 1) > 1 THEN
    RAISE EXCEPTION 'card paid by card cannot be installments: liability_account_id=%', NEW.account_id;
  END IF;

  -- 引き落とし口座の種別を、貸方の支払方法にそのまま使うため取得する（引き落とし先がカードなら要らない）
  IF v_credit_card.payment_card_id IS NULL THEN
    SELECT aa.asset_type
      INTO v_bank_asset_type
      FROM asset_accounts aa
     WHERE aa.id = v_credit_card.bank_account_id
    ;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'credit_card setting not found: bank_account_id=%', v_credit_card.bank_account_id;
    END IF;
  END IF;

  -- リボ払い（M50）の分は、引き落とし仕訳を作らずカードのリボの残高に積む。リボの設定のあるカードだけ
  IF NEW.revolving THEN
    IF v_credit_card.revolving_method IS NULL THEN
      RAISE EXCEPTION 'revolving not set for card: liability_account_id=%', NEW.account_id;
    END IF;

    RETURN NEW;
  END IF;

  SELECT j.*
    INTO v_original_journal
    FROM journals j
   WHERE j.id = NEW.journal_id
  ;

  -- 分割払い（M49）の回数と手数料の合計。1 回払いは回数 1・手数料 0
  v_count := COALESCE(NEW.installment_count, 1);
  v_fee := COALESCE(NEW.installment_fee, 0);

  -- 手数料は、引き落としの日の費用「手数料」にする（本人が使える科目から名前で探す）
  IF v_fee > 0 THEN
    v_fee_account_id := get_fee_expense_account_id(NEW.user_id::INT);

    IF v_fee_account_id IS NULL THEN
      RAISE EXCEPTION 'installment fee expense account not found: %', FEE_EXPENSE_ACCOUNT_NAME;
    END IF;
  END IF;

  -- 元の仕訳の項目名を集約して、借方の項目名にする
  SELECT STRING_AGG(d.item_name, ',' ORDER BY d.id)
    INTO v_item_names
    FROM debits d
   WHERE d.journal_id = v_original_journal.id
  ;

  FOR v_number IN 1..v_count LOOP
    -- 引き落とし日が呼び出し元（開始負債の登録・お買い物の修正）から指定されていれば、それを使う（1 回払いだけ）。
    -- 指定がなければ、カードの締日・支払日と仕訳日から計算する
    v_payment_date := NULL;

    IF v_count = 1 THEN
      v_payment_date := NULLIF(current_setting(DIRECT_DEBIT_PAYMENT_DATE_SETTING, TRUE), '')::DATE;
    END IF;

    -- 引き落とし先がカードなら、そのカードに請求される日（土日・祝日でずらさない）
    IF v_payment_date IS NULL AND v_credit_card.payment_card_id IS NOT NULL THEN
      v_payment_date := get_card_charge_date(
        v_credit_card.cutoff_day,
        v_credit_card.payment_day,
        v_original_journal.journal_dt
      );
    END IF;

    IF v_payment_date IS NULL THEN
      v_payment_date := get_installment_payment_date(
        v_credit_card.cutoff_day,
        v_credit_card.payment_day,
        v_original_journal.journal_dt,
        v_number
      );
    END IF;

    -- 元金と手数料は回数で等分し、割り切れない端数は 1 回目に入れる
    v_principal := NEW.amount / v_count + CASE WHEN v_number = 1 THEN NEW.amount % v_count ELSE 0 END;
    v_fee_amount := v_fee / v_count + CASE WHEN v_number = 1 THEN v_fee % v_count ELSE 0 END;

    -- 引き落とし仕訳を作成する
    INSERT INTO journals (
      journal_dt, store_name, user_id
    ) VALUES (
      v_payment_date,
      v_original_journal.store_name,
      v_original_journal.user_id
    )
    RETURNING id INTO v_direct_debit_journal_id;

    -- カード払いの仕訳と引き落とし仕訳を紐付ける。分割払いのときは何回目か・何回払いかも持つ
    INSERT INTO direct_debit_journals (
      original_id, direct_debit_id, user_id, installment_number, installment_count
    ) VALUES (
      v_original_journal.id,
      v_direct_debit_journal_id,
      v_original_journal.user_id,
      CASE WHEN v_count > 1 THEN v_number END,
      CASE WHEN v_count > 1 THEN v_count END
    );

    -- 借方: カード（負債）の支払い（元金）。貸方より先に入れる（貸方が払うカードなら、そこから次の引き落とし仕訳ができる）
    INSERT INTO debits (
      journal_id, element_type, account_id, item_name, amount, user_id
    ) VALUES (
      v_direct_debit_journal_id,
      ELEMENT_LIABILITIES,
      NEW.account_id,
      v_item_names,
      v_principal,
      v_original_journal.user_id
    );

    -- 借方: 分割の手数料（この回の分が 0 なら作らない）
    IF v_fee_amount > 0 THEN
      INSERT INTO debits (
        journal_id, element_type, account_id, item_name, amount, user_id
      ) VALUES (
        v_direct_debit_journal_id,
        ELEMENT_EXPENSES,
        v_fee_account_id,
        FEE_ITEM_NAME,
        v_fee_amount,
        v_original_journal.user_id
      );
    END IF;

    IF v_credit_card.payment_card_id IS NULL THEN
      -- 貸方: 引き落とし口座（元金 + 手数料）
      INSERT INTO credits (
        journal_id, element_type, payment_method_type, account_id, amount, user_id
      ) VALUES (
        v_direct_debit_journal_id,
        ELEMENT_ASSETS,
        v_bank_asset_type,
        v_credit_card.bank_account_id,
        v_principal + v_fee_amount,
        v_original_journal.user_id
      );
    ELSE
      -- 貸方: 払うカードの 1 回払い（M53）。このトリガーが続けて、払うカードの締め日・支払日で口座の引き落とし仕訳を作る。
      -- 呼び出し元が指定した引き落とし日は、この段（請求される日）で使ったので、次の段には渡さない
      v_given_payment_date := current_setting(DIRECT_DEBIT_PAYMENT_DATE_SETTING, TRUE);
      PERFORM set_config(DIRECT_DEBIT_PAYMENT_DATE_SETTING, '', TRUE);

      INSERT INTO credits (
        journal_id, element_type, payment_method_type, account_id, amount, user_id
      ) VALUES (
        v_direct_debit_journal_id,
        ELEMENT_LIABILITIES,
        PAYMENT_METHOD_CREDIT_CARD,
        v_credit_card.payment_card_id,
        v_principal + v_fee_amount,
        v_original_journal.user_id
      );

      PERFORM set_config(DIRECT_DEBIT_PAYMENT_DATE_SETTING, COALESCE(v_given_payment_date, ''), TRUE);
    END IF;
  END LOOP;

  RETURN NEW;
END;
$$;


--
-- Name: credits_before_insert_fn(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.credits_before_insert_fn() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_setting pay_later_settings%ROWTYPE;
  v_journal_date DATE;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  PAYMENT_METHOD_PAY_LATER CONSTANT INT := 4;
  BILLING_MONTHLY CONSTANT INT := 1;
BEGIN
  -- 請求書で払う後払い（M52）の貸方に、払う期日を入れる。
  -- 月ごとにまとめて請求するサービスは、締め日と期日から決める（渡された期日は使わない）。
  -- 買うごとに請求するサービスは、渡された期日（請求書の期日）。無ければ買った日 + 目安の日数
  IF NOT (NEW.element_type = ELEMENT_LIABILITIES AND NEW.payment_method_type = PAYMENT_METHOD_PAY_LATER) THEN
    RETURN NEW;
  END IF;

  SELECT s.*
    INTO v_setting
    FROM pay_later_settings s
   WHERE s.liability_account_id = NEW.account_id
     AND s.user_id = NEW.user_id
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'pay_later setting not found: liability_account_id=%', NEW.account_id;
  END IF;

  SELECT j.journal_dt INTO v_journal_date FROM journals j WHERE j.id = NEW.journal_id;

  IF v_setting.billing_type = BILLING_MONTHLY THEN
    NEW.due_date := get_pay_later_due_date(v_setting.cutoff_day, v_setting.due_day, v_journal_date);
  ELSE
    NEW.due_date := COALESCE(NEW.due_date, v_journal_date + v_setting.due_days);
  END IF;

  IF NEW.due_date < v_journal_date THEN
    RAISE EXCEPTION 'pay later due date before journal date: due_date=%', NEW.due_date;
  END IF;

  RETURN NEW;
END;
$$;


--
-- Name: delete_journal(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_journal(journal_id integer, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_journal_ids BIGINT[];
  v_deleted_count INT;
BEGIN
  -- 他ユーザーの仕訳と存在しない仕訳は区別しない。
  -- 同時に修正・削除されないよう、行をロックする
  PERFORM 1
     FROM journals j
    WHERE j.id = delete_journal.journal_id
      AND j.user_id = delete_journal.user_id
      FOR UPDATE
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'journal not found: %', journal_id;
  END IF;

  -- 引き落とし仕訳はカード払いから自動で作られたもの。単独で消すと、カードの負債だけが残ってしまう
  IF EXISTS (
    SELECT 1
      FROM direct_debit_journals ddj
     WHERE ddj.direct_debit_id = delete_journal.journal_id
  ) THEN
    RAISE EXCEPTION 'direct debit journal cannot be deleted: %', journal_id;
  END IF;

  -- 払った登録のある後払い（M52）のお買い物は、消すと払った額だけが残ってしまう。先に払った登録を消す
  IF EXISTS (
    SELECT 1
      FROM credits c
     WHERE c.journal_id = delete_journal.journal_id
       AND c.pay_later_paid_journal_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'pay later already paid: %', journal_id;
  END IF;

  -- ローン（M54）の開始残高は、消すと残りの元金が分からなくなる。額はローンの設定で直し、やめるならローンごと消す
  IF EXISTS (
    SELECT 1
      FROM loans l
     WHERE l.opening_journal_id = delete_journal.journal_id
  ) THEN
    RAISE EXCEPTION 'loan opening journal cannot be deleted: %', journal_id;
  END IF;

  -- 元の仕訳と、そのカード払いで自動で作られた引き落とし仕訳をまとめて消す。
  -- 引き落とし先がカードのカード（M53）では、引き落とし仕訳（払うカードへの請求）から、さらに口座の引き落とし仕訳ができている
  WITH RECURSIVE chain(id) AS (
    SELECT delete_journal.journal_id::BIGINT
    UNION
    SELECT ddj.direct_debit_id
      FROM direct_debit_journals ddj
      JOIN chain ON ddj.original_id = chain.id
  )
  SELECT ARRAY_AGG(chain.id) INTO v_journal_ids FROM chain;

  DELETE FROM direct_debit_journals ddj
   WHERE ddj.original_id = ANY(v_journal_ids)
  ;

  DELETE FROM debits d
   WHERE d.journal_id = ANY(v_journal_ids)
  ;

  DELETE FROM credits c
   WHERE c.journal_id = ANY(v_journal_ids)
  ;

  DELETE FROM journals j
   WHERE j.id = ANY(v_journal_ids)
  ;

  GET DIAGNOSTICS v_deleted_count = ROW_COUNT;

  RETURN v_deleted_count;
END;
$$;


--
-- Name: get_account_balances(integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_account_balances(user_id integer, as_of_date date) RETURNS TABLE(element_type integer, account_id bigint, account_name text, balance bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
BEGIN
  -- 指定日（含む）までの仕訳から、資産・負債科目ごとの借方合計・貸方合計を求める
  -- 資産の残高は「借方 - 貸方」、負債の残高（未払いの額）は「貸方 - 借方」
  RETURN QUERY
  WITH movements AS (
    SELECT d.element_type, d.account_id, d.amount::BIGINT AS debit_amount, 0::BIGINT AS credit_amount
      FROM debits d
      JOIN journals j ON j.id = d.journal_id
     WHERE j.user_id = get_account_balances.user_id
       AND j.journal_dt <= as_of_date
       AND d.element_type IN (ELEMENT_ASSETS, ELEMENT_LIABILITIES)
    UNION ALL
    SELECT c.element_type, c.account_id, 0::BIGINT, c.amount::BIGINT
      FROM credits c
      JOIN journals j ON j.id = c.journal_id
     WHERE j.user_id = get_account_balances.user_id
       AND j.journal_dt <= as_of_date
       AND c.element_type IN (ELEMENT_ASSETS, ELEMENT_LIABILITIES)
  ), totals AS (
    SELECT m.element_type, m.account_id,
           SUM(m.debit_amount) AS debit_total,
           SUM(m.credit_amount) AS credit_total
      FROM movements m
     GROUP BY m.element_type, m.account_id
  )
  SELECT ELEMENT_ASSETS, aa.id::BIGINT, aa.name,
         (COALESCE(t.debit_total, 0) - COALESCE(t.credit_total, 0))::BIGINT
    FROM asset_accounts aa
    LEFT JOIN totals t ON t.element_type = ELEMENT_ASSETS AND t.account_id = aa.id
   WHERE aa.user_id = get_account_balances.user_id
  UNION ALL
  SELECT ELEMENT_LIABILITIES, la.id::BIGINT, la.name,
         (COALESCE(t.credit_total, 0) - COALESCE(t.debit_total, 0))::BIGINT
    FROM liability_accounts la
    LEFT JOIN totals t ON t.element_type = ELEMENT_LIABILITIES AND t.account_id = la.id
   WHERE la.user_id = get_account_balances.user_id
  ORDER BY 1, 2;
END;
$$;


--
-- Name: get_bank_account_ledger(integer, integer, date, date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_bank_account_ledger(user_id integer, asset_account_id integer, from_date date, to_date date, today date) RETURNS TABLE(row_type text, entry_date date, card_account_id bigint, description text, deposit bigint, withdrawal bigint, balance bigint, journal_ids bigint[], recurring_entry_id bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_carried_over BIGINT;
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ASSET_TYPE_DEPOSIT CONSTANT INT := 2;
  ROW_CARRIED_OVER CONSTANT TEXT := 'carried_over';
  ROW_JOURNAL CONSTANT TEXT := 'journal';
  ROW_CARD_PAYMENT CONSTANT TEXT := 'card_payment';
  ROW_RECURRING CONSTANT TEXT := 'recurring';
BEGIN
  -- 通帳を見られるのは本人の預金口座だけ。他ユーザーの口座、預金ではない口座は区別しない
  IF NOT EXISTS (
    SELECT 1
      FROM asset_accounts aa
     WHERE aa.id = get_bank_account_ledger.asset_account_id
       AND aa.user_id = get_bank_account_ledger.user_id
       AND aa.asset_type = ASSET_TYPE_DEPOSIT
  ) THEN
    RAISE EXCEPTION 'asset_account not found: %', asset_account_id;
  END IF;

  -- 期間の初日の前日までの残高（繰越）。資産なので「借方 - 貸方」
  SELECT COALESCE(SUM(mv.mv_deposit - mv.mv_withdrawal), 0)::BIGINT
    INTO v_carried_over
    FROM (
      SELECT d.amount::BIGINT AS mv_deposit, 0::BIGINT AS mv_withdrawal
        FROM debits d
        JOIN journals j ON j.id = d.journal_id
       WHERE j.user_id = get_bank_account_ledger.user_id
         AND j.journal_dt < from_date
         AND d.element_type = ELEMENT_ASSETS
         AND d.account_id = get_bank_account_ledger.asset_account_id
      UNION ALL
      SELECT 0::BIGINT, c.amount::BIGINT
        FROM credits c
        JOIN journals j ON j.id = c.journal_id
       WHERE j.user_id = get_bank_account_ledger.user_id
         AND j.journal_dt < from_date
         AND c.element_type = ELEMENT_ASSETS
         AND c.account_id = get_bank_account_ledger.asset_account_id
      UNION ALL
      -- 決まった収支の予定（M40）のうち、期間の初日より前の分（期間を今日より先から見るとき）
      SELECT r.deposit, r.withdrawal
        FROM get_recurring_account_movements(
          get_bank_account_ledger.user_id, get_bank_account_ledger.asset_account_id,
          get_bank_account_ledger.today, to_date
        ) r
       WHERE r.movement_date < from_date
    ) mv;

  RETURN QUERY
  WITH movements AS (
    -- 借方（入金）。摘要は明細の項目名（開始残高・預入など）、無ければ店舗名
    SELECT j.id AS mv_journal_id, j.journal_dt AS mv_date,
           COALESCE(NULLIF(d.item_name, ''), j.store_name) AS mv_description,
           d.amount::BIGINT AS mv_deposit, 0::BIGINT AS mv_withdrawal
      FROM debits d
      JOIN journals j ON j.id = d.journal_id
     WHERE j.user_id = get_bank_account_ledger.user_id
       AND j.journal_dt BETWEEN from_date AND to_date
       AND d.element_type = ELEMENT_ASSETS
       AND d.account_id = get_bank_account_ledger.asset_account_id
    UNION ALL
    -- 貸方（出金）
    SELECT j.id, j.journal_dt, j.store_name, 0::BIGINT, c.amount::BIGINT
      FROM credits c
      JOIN journals j ON j.id = c.journal_id
     WHERE j.user_id = get_bank_account_ledger.user_id
       AND j.journal_dt BETWEEN from_date AND to_date
       AND c.element_type = ELEMENT_ASSETS
       AND c.account_id = get_bank_account_ledger.asset_account_id
  ), tagged AS (
    -- カードの引き落とし仕訳には、どのカードの引き落としかと、元のお買い物の仕訳を付ける
    SELECT mv.*, card.card_id AS mv_card_id, ddj.original_id AS mv_original_id
      FROM movements mv
      LEFT JOIN direct_debit_journals ddj ON ddj.direct_debit_id = mv.mv_journal_id
      LEFT JOIN LATERAL (
        SELECT dd.account_id::BIGINT AS card_id
          FROM debits dd
         WHERE dd.journal_id = mv.mv_journal_id
           AND dd.element_type = ELEMENT_LIABILITIES
         LIMIT 1
      ) card ON ddj.id IS NOT NULL
  ), grouped AS (
    -- 本物の通帳と同じく、カードの引き落としは同じ日・同じカードの分を 1 行にまとめる
    SELECT CASE WHEN t.mv_card_id IS NULL THEN ROW_JOURNAL ELSE ROW_CARD_PAYMENT END AS g_row_type,
           t.mv_date AS g_date,
           t.mv_card_id AS g_card_id,
           CASE WHEN t.mv_card_id IS NULL THEN MIN(t.mv_description) ELSE MIN(la.name) END AS g_description,
           SUM(t.mv_deposit)::BIGINT AS g_deposit,
           SUM(t.mv_withdrawal)::BIGINT AS g_withdrawal,
           MIN(t.mv_journal_id) AS g_first_id,
           -- カードの行は元のお買い物の仕訳、それ以外はその仕訳
           ARRAY_AGG(COALESCE(t.mv_original_id, t.mv_journal_id)::BIGINT ORDER BY t.mv_journal_id) AS g_journal_ids,
           NULL::BIGINT AS g_recurring_entry_id,
           0 AS g_kind
      FROM tagged t
      LEFT JOIN liability_accounts la ON la.id = t.mv_card_id
     GROUP BY t.mv_date, t.mv_card_id, CASE WHEN t.mv_card_id IS NULL THEN t.mv_journal_id END
    UNION ALL
    -- 決まった収支の予定（M40）。まだ登録していない今日以降の回を、1 回 1 行で入れる（同じ日は登録済みの行の後）。
    -- カード払いの予定は、カードの名前を添える
    SELECT ROW_RECURRING,
           r.movement_date,
           r.card_account_id,
           CASE WHEN la.name IS NULL THEN r.description ELSE r.description || '（' || la.name || '）' END,
           r.deposit,
           r.withdrawal,
           r.recurring_entry_id,
           ARRAY[]::BIGINT[],
           r.recurring_entry_id,
           1
      FROM get_recurring_account_movements(
        get_bank_account_ledger.user_id, get_bank_account_ledger.asset_account_id,
        get_bank_account_ledger.today, to_date
      ) r
      LEFT JOIN liability_accounts la ON la.id = r.card_account_id
     WHERE r.movement_date >= from_date
  )
  -- 1 行目は繰越。続けて日付順（同じ日は仕訳の登録順）に、残高を積み上げる
  SELECT r.r_row_type, r.r_date, r.r_card_id, r.r_description, r.r_deposit, r.r_withdrawal, r.r_balance,
         r.r_journal_ids, r.r_recurring_entry_id
    FROM (
      SELECT ROW_CARRIED_OVER AS r_row_type, from_date - 1 AS r_date, NULL::BIGINT AS r_card_id,
             '繰越'::TEXT AS r_description, 0::BIGINT AS r_deposit, 0::BIGINT AS r_withdrawal,
             v_carried_over AS r_balance, ARRAY[]::BIGINT[] AS r_journal_ids, NULL::BIGINT AS r_recurring_entry_id,
             0 AS r_order, 0 AS r_kind, 0::BIGINT AS r_first_id
      UNION ALL
      SELECT g.g_row_type, g.g_date, g.g_card_id, g.g_description, g.g_deposit, g.g_withdrawal,
             (v_carried_over + SUM(g.g_deposit - g.g_withdrawal)
               OVER (ORDER BY g.g_date, g.g_kind, g.g_first_id))::BIGINT,
             g.g_journal_ids, g.g_recurring_entry_id,
             1, g.g_kind, g.g_first_id::BIGINT
        FROM grouped g
    ) r
   ORDER BY r.r_order, r.r_date, r.r_kind, r.r_first_id;
END;
$$;


--
-- Name: get_budget_cumulative(integer, date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_budget_cumulative(user_id integer, as_of_date date, today date) RETURNS TABLE(budget_id bigint, from_date date, to_date date, period_count integer, budget_amount bigint, used_amount bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
  PERIOD_YEAR CONSTANT INT := 3;
BEGIN
  -- 週・月の予算ごとに、指定日を含む期間の年の初めから、その期間までの予算額と使った額の累計を返す（M26）。
  -- 年が変わったら 0 から数える（年をまたぐ週は月曜の年）。繰り越しはしない。
  -- 予算の開始日より前の期間と、まだ終わっていない期間（終わりが today 以降）は数えない。
  -- 年の予算は 1 年に 1 期間なので返さない。数える期間が無い予算は、件数 0・額 0 で返す
  RETURN QUERY
  SELECT b.id::BIGINT,
         MIN(p.period_start),
         MAX(p.period_end),
         COUNT(p.period_start)::INT,
         COALESCE(SUM(p.budget_amount), 0)::BIGINT,
         COALESCE(SUM(p.used_amount), 0)::BIGINT
    FROM budgets b
    LEFT JOIN LATERAL get_budget_periods(
      get_budget_cumulative.user_id,
      GREATEST(
        DATE_TRUNC('year', get_budget_period_start(b.period_type, as_of_date))::DATE,
        b.start_date
      ),
      get_budget_period_start(b.period_type, as_of_date),
      b.id
    ) p ON p.period_end < today
   WHERE b.user_id = get_budget_cumulative.user_id
     AND b.period_type <> PERIOD_YEAR
   GROUP BY b.id, b.period_type
   ORDER BY b.period_type, b.id;
END;
$$;


--
-- Name: get_budget_period_start(integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_budget_period_start(period_type integer, target_date date) RETURNS date
    LANGUAGE plpgsql IMMUTABLE
    AS $$
DECLARE
  PERIOD_WEEK CONSTANT INT := 1;
  PERIOD_MONTH CONSTANT INT := 2;
BEGIN
  -- 予算の期間の初日。週は月曜〜日曜、月は 1 日から、年は 1 月 1 日から。
  -- 予算の画面・累計・推移・開始日で、同じ区切りを使うために 1 か所にまとめる
  RETURN CASE period_type
    WHEN PERIOD_WEEK THEN target_date - (EXTRACT(ISODOW FROM target_date)::INT - 1)
    WHEN PERIOD_MONTH THEN DATE_TRUNC('month', target_date)::DATE
    ELSE DATE_TRUNC('year', target_date)::DATE
  END;
END;
$$;


--
-- Name: get_budget_periods(integer, date, date, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_budget_periods(user_id integer, from_date date, to_date date, target_budget_id bigint DEFAULT NULL::bigint) RETURNS TABLE(budget_id bigint, period_start date, period_end date, budget_amount bigint, used_amount bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
  ELEMENT_EXPENSES CONSTANT INT := 5;
  TARGET_EXPENSE_ACCOUNT CONSTANT INT := 1;
  TARGET_TAG CONSTANT INT := 2;
  PERIOD_WEEK CONSTANT INT := 1;
  PERIOD_MONTH CONSTANT INT := 2;
BEGIN
  -- 予算ごとに、初日が from_date〜to_date（どちらも含む）に入る期間を並べ、期間ごとの予算額と使った額を返す。
  -- target_budget_id を指定すると、その予算だけ（ユーザーの予算でなければ何も返さない）。
  -- 週は初日（月曜）で数えるので、年をまたぐ週は月曜の年に入る。
  -- 予算額は、期間の初日までに効いている額の履歴（budget_amounts）。初日より前の履歴が無ければ、いちばん古い額を使う。
  -- 使った額は、期間の中の日付（買った日）の費用の明細の合計。立替金の明細は費用ではないので入らない
  RETURN QUERY
  WITH periods AS (
    SELECT b.id AS p_budget_id,
           b.period_type AS p_period_type,
           b.target_type AS p_target_type,
           b.expense_account_id AS p_expense_account_id,
           b.tag_id AS p_tag_id,
           s.p_start
      FROM budgets b
      CROSS JOIN LATERAL (
        SELECT gs::DATE AS p_start
          FROM generate_series(
                 get_budget_period_start(b.period_type, from_date),
                 to_date,
                 CASE b.period_type
                   WHEN PERIOD_WEEK THEN INTERVAL '1 week'
                   WHEN PERIOD_MONTH THEN INTERVAL '1 month'
                   ELSE INTERVAL '1 year'
                 END
               ) AS gs
      ) s
     WHERE b.user_id = get_budget_periods.user_id
       AND (target_budget_id IS NULL OR b.id = target_budget_id)
       AND s.p_start >= from_date
  ), ranges AS (
    SELECT p.*,
           CASE p.p_period_type
             WHEN PERIOD_WEEK THEN p.p_start + 6
             WHEN PERIOD_MONTH THEN (p.p_start + INTERVAL '1 month')::DATE - 1
             ELSE (p.p_start + INTERVAL '1 year')::DATE - 1
           END AS p_end,
           (
             SELECT ba
               FROM budget_amounts ba
              WHERE ba.budget_id = p.p_budget_id
              -- 初日までに効いている額を先に、無ければいちばん古い額
              ORDER BY (ba.effective_from <= p.p_start) DESC,
                       CASE WHEN ba.effective_from <= p.p_start THEN ba.effective_from END DESC,
                       ba.effective_from
              LIMIT 1
           ) AS p_amounts
      FROM periods p
  )
  SELECT r.p_budget_id::BIGINT,
         r.p_start,
         r.p_end,
         -- 月ごとに決めた額があれば、その月の額
         COALESCE((r.p_amounts).monthly_amounts[EXTRACT(MONTH FROM r.p_start)::INT], (r.p_amounts).amount, 0)::BIGINT,
         COALESCE((
           SELECT SUM(d.amount)
             FROM debits d
             JOIN journals j ON j.id = d.journal_id
            WHERE j.user_id = get_budget_periods.user_id
              AND j.journal_dt BETWEEN r.p_start AND r.p_end
              AND d.element_type = ELEMENT_EXPENSES
              AND (
                -- 費用科目: その科目と子科目。除くタグの付いた明細は外す
                (
                  r.p_target_type = TARGET_EXPENSE_ACCOUNT
                  AND (
                    d.account_id = r.p_expense_account_id
                    OR d.account_id IN (
                      SELECT ea.id FROM expense_accounts ea WHERE ea.parent_id = r.p_expense_account_id
                    )
                  )
                  AND NOT EXISTS (
                    SELECT 1
                      FROM debit_tags dt
                      JOIN budget_excluded_tags bet ON bet.tag_id = dt.tag_id
                     WHERE dt.debit_id = d.id
                       AND bet.budget_id = r.p_budget_id
                  )
                )
                -- タグ: そのタグが付いた明細
                OR (
                  r.p_target_type = TARGET_TAG
                  AND EXISTS (
                    SELECT 1
                      FROM debit_tags dt
                     WHERE dt.debit_id = d.id
                       AND dt.tag_id = r.p_tag_id
                  )
                )
              )
         ), 0)::BIGINT
    FROM ranges r
   ORDER BY r.p_period_type, r.p_budget_id, r.p_start;
END;
$$;


--
-- Name: get_budget_report(integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_budget_report(user_id integer, as_of_date date) RETURNS TABLE(budget_id bigint, period_start date, period_end date, budget_amount bigint, used_amount bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
BEGIN
  -- 予算ごとに、指定日を含む期間（週は月曜〜日曜、月、年は 1 月〜12 月）の予算額と使った額を返す。
  -- 期間の数え方・予算額・使った額は、累計・推移と同じ get_budget_periods に任せる（M26）
  RETURN QUERY
  SELECT p.budget_id, p.period_start, p.period_end, p.budget_amount, p.used_amount
    FROM budgets b
    CROSS JOIN LATERAL get_budget_periods(
      get_budget_report.user_id,
      get_budget_period_start(b.period_type, as_of_date),
      as_of_date,
      b.id
    ) p
   WHERE b.user_id = get_budget_report.user_id
   ORDER BY b.period_type, b.id;
END;
$$;


--
-- Name: get_card_charge_date(integer, integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_card_charge_date(cutoff_day integer, payment_day integer, journal_date date) RETURNS date
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: get_card_usage(integer, date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_card_usage(user_id integer, from_date date, to_date date) RETURNS TABLE(account_id bigint, account_name text, amount bigint)
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: get_fee_expense_account_id(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_fee_expense_account_id(user_id integer) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_account_id BIGINT;
  FEE_EXPENSE_ACCOUNT_NAME CONSTANT TEXT := '手数料';
BEGIN
  -- 分割払い（M49）・リボ払い（M50）の手数料を入れる費用「手数料」。本人が使える科目（共通と本人だけの科目）から名前で探す。
  -- 管理画面で足した科目は本人だけの科目になるので、本人の科目も探す。
  -- 同じ名前が複数あれば、トップレベル → 本人だけの科目 → 古い科目 の順に選ぶ。無ければ NULL
  SELECT ea.id
    INTO v_account_id
    FROM expense_accounts ea
   WHERE (ea.user_id IS NULL OR ea.user_id = get_fee_expense_account_id.user_id)
     AND ea.name = FEE_EXPENSE_ACCOUNT_NAME
   ORDER BY (ea.parent_id IS NOT NULL), (ea.user_id IS NULL), ea.id
   LIMIT 1
  ;

  RETURN v_account_id;
END;
$$;


--
-- Name: get_installment_payment_date(integer, integer, date, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_installment_payment_date(cutoff_day integer, payment_day integer, journal_date date, installment_number integer) RETURNS date
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: get_last_date_of_month(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_last_date_of_month(y integer, m integer) RETURNS date
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_first_date_of_next_month DATE;
BEGIN
  v_first_date_of_next_month := (MAKE_DATE(y, m, 1) + INTERVAL '1 month')::DATE;

  RETURN v_first_date_of_next_month - 1;
END;
$$;


--
-- Name: get_last_stock_sale_date(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_last_stock_sale_date(stock_account_id integer) RETURNS date
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_last_date DATE;
  ELEMENT_ASSETS CONSTANT INT := 1;
BEGIN
  -- 売りは、銘柄が貸方で株数を持つ明細。売りが無ければ NULL
  SELECT MAX(j.journal_dt)
    INTO v_last_date
    FROM credits c
    JOIN journals j ON j.id = c.journal_id
   WHERE c.element_type = ELEMENT_ASSETS
     AND c.account_id = get_last_stock_sale_date.stock_account_id
     AND c.shares IS NOT NULL
  ;

  RETURN v_last_date;
END;
$$;


--
-- Name: get_loan_balance(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_loan_balance(loan_id bigint) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: get_monthly_expenses(integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_monthly_expenses(user_id integer, target_month date) RETURNS TABLE(account_id bigint, account_name text, amount bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_month_start DATE;
  ELEMENT_EXPENSES CONSTANT INT := 5;
BEGIN
  -- target_month は月内のどの日付でもよい
  v_month_start := DATE_TRUNC('month', target_month)::DATE;

  -- 仕訳日が当月の費用科目の借方を、科目ごとに合計する（金額の大きい順）
  RETURN QUERY
  SELECT ea.id::BIGINT, ea.name, SUM(d.amount)::BIGINT
    FROM debits d
    JOIN journals j ON j.id = d.journal_id
    JOIN expense_accounts ea ON ea.id = d.account_id
   WHERE d.element_type = ELEMENT_EXPENSES
     AND j.user_id = get_monthly_expenses.user_id
     AND j.journal_dt >= v_month_start
     AND j.journal_dt < (v_month_start + INTERVAL '1 month')::DATE
   GROUP BY ea.id, ea.name
   ORDER BY SUM(d.amount) DESC, ea.id;
END;
$$;


--
-- Name: get_monthly_incomes(integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_monthly_incomes(user_id integer, target_month date) RETURNS TABLE(account_id bigint, account_name text, amount bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_month_start DATE;
  ELEMENT_REVENUE CONSTANT INT := 4;
BEGIN
  -- target_month は月内のどの日付でもよい
  v_month_start := DATE_TRUNC('month', target_month)::DATE;

  -- 仕訳日が当月の収益科目の貸方を、科目ごとに合計する（金額の大きい順）
  RETURN QUERY
  SELECT ra.id::BIGINT, ra.name, SUM(c.amount)::BIGINT
    FROM credits c
    JOIN journals j ON j.id = c.journal_id
    JOIN revenue_accounts ra ON ra.id = c.account_id
   WHERE c.element_type = ELEMENT_REVENUE
     AND j.user_id = get_monthly_incomes.user_id
     AND j.journal_dt >= v_month_start
     AND j.journal_dt < (v_month_start + INTERVAL '1 month')::DATE
   GROUP BY ra.id, ra.name
   ORDER BY SUM(c.amount) DESC, ra.id;
END;
$$;


--
-- Name: get_next_business_day(date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_next_business_day(p_date date) RETURNS date
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_date DATE := p_date;
  SUNDAY CONSTANT INT := 0;
  SATURDAY CONSTANT INT := 6;
BEGIN
  LOOP
    -- 土日なら翌日へ
    IF EXTRACT(DOW FROM v_date) IN (SUNDAY, SATURDAY) THEN
      v_date := v_date + 1;
      CONTINUE;
    END IF;

    -- 祝日・銀行休日なら翌日へ（holidays に未登録の期間は土日のみで判定される）
    IF EXISTS (SELECT 1 FROM holidays h WHERE h.holiday = v_date) THEN
      v_date := v_date + 1;
      CONTINUE;
    END IF;

    EXIT;
  END LOOP;

  RETURN v_date;
END;
$$;


--
-- Name: get_pay_later_due_date(integer, integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_pay_later_due_date(cutoff_day integer, due_day integer, journal_date date) RETURNS date
    LANGUAGE plpgsql IMMUTABLE
    AS $$
DECLARE
  v_month DATE := date_trunc('month', journal_date)::DATE;
  v_due_month DATE;
BEGIN
  -- 月ごとにまとめて請求する後払い（M52）の期日。締め日で区切り、締めた月の翌月の期日。
  -- 月に無い日（31 日など）は月末として扱う。後払いは自分で払うので、土日・祝日はずらさない
  IF EXTRACT(DAY FROM journal_date)
       > LEAST(cutoff_day, EXTRACT(DAY FROM (v_month + INTERVAL '1 month' - INTERVAL '1 day'))::INT) THEN
    v_month := (v_month + INTERVAL '1 month')::DATE;
  END IF;

  v_due_month := (v_month + INTERVAL '1 month')::DATE;

  RETURN v_due_month
         + LEAST(due_day, EXTRACT(DAY FROM (v_due_month + INTERVAL '1 month' - INTERVAL '1 day'))::INT) - 1;
END;
$$;


--
-- Name: get_payment_date(integer, integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_payment_date(cutoff_day integer, payment_day integer, journal_date date) RETURNS date
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_first_date_of_month DATE;
  v_cutoff_date DATE;
  v_months_ahead INT;
  v_payment_month DATE;
  v_payment_date DATE;
BEGIN
  v_first_date_of_month := DATE_TRUNC('month', journal_date)::DATE;

  -- 30・31 日締めのように月に存在しない日は、その月の末日に丸める
  v_cutoff_date := LEAST(
    v_first_date_of_month + (cutoff_day - 1),
    get_last_date_of_month(
      EXTRACT(YEAR FROM journal_date)::INT,
      EXTRACT(MONTH FROM journal_date)::INT
    )
  );

  -- 締日が支払日より前なら当月払い・翌月払い、締日が支払日以降なら翌月払い・翌々月払い
  IF cutoff_day < payment_day THEN
    v_months_ahead := CASE WHEN journal_date <= v_cutoff_date THEN 0 ELSE 1 END;
  ELSE
    v_months_ahead := CASE WHEN journal_date <= v_cutoff_date THEN 1 ELSE 2 END;
  END IF;

  v_payment_month := (v_first_date_of_month + (v_months_ahead * INTERVAL '1 month'))::DATE;

  -- 支払日も月に存在しない日（2 月 30 日など）は末日に丸める
  v_payment_date := LEAST(
    v_payment_month + (payment_day - 1),
    get_last_date_of_month(
      EXTRACT(YEAR FROM v_payment_month)::INT,
      EXTRACT(MONTH FROM v_payment_month)::INT
    )
  );

  RETURN get_next_business_day(v_payment_date);
END;
$$;


--
-- Name: get_pending_recurring_dates(integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_pending_recurring_dates(user_id integer, to_date date) RETURNS TABLE(recurring_entry_id bigint, scheduled_date date)
    LANGUAGE plpgsql
    AS $$
DECLARE
BEGIN
  -- 開始日から to_date までの予定日のうち、登録も飛ばしもしていない回。
  -- 取り残し（先月以前の未登録の回）も出すため、開始日から数える
  RETURN QUERY
  SELECT re.id, d.d_date
    FROM recurring_entries re
   CROSS JOIN LATERAL get_recurring_dates(
     re.interval_unit, re.interval_count, re.day_of_month, re.weekday,
     re.start_date, re.end_date, re.start_date, get_pending_recurring_dates.to_date
   ) AS d(d_date)
   WHERE re.user_id = get_pending_recurring_dates.user_id
     AND NOT EXISTS (
       SELECT 1
         FROM recurring_entry_occurrences o
        WHERE o.recurring_entry_id = re.id
          AND o.scheduled_date = d.d_date
     )
   ORDER BY d.d_date, re.id;
END;
$$;


--
-- Name: get_recurring_account_movements(integer, integer, date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_recurring_account_movements(user_id integer, asset_account_id integer, today date, to_date date) RETURNS TABLE(movement_date date, recurring_entry_id bigint, card_account_id bigint, description text, deposit bigint, withdrawal bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  KIND_INCOME CONSTANT INT := 2;
  KIND_TRANSFER CONSTANT INT := 3;
BEGIN
  -- 決まった収支（M13・M17）で、まだ登録も飛ばしもしていない今日以降の回が、口座をどう動かすか（M40）。
  -- 通帳と残高不足の警告で、予定として残高に入れるために使う。今日より前の取り残しは入れない。
  -- 支出・振替の貸方がこの口座なら出金、収入・振替の借方がこの口座なら入金。
  -- 貸方がクレジットカードなら、カードの締日・支払日から引き落とし日を出し、カードの引き落とし口座の出金にする
  -- （登録したときに作られる引き落とし仕訳と同じ日）
  RETURN QUERY
  WITH pending AS (
    SELECT re.*, d.d_date AS scheduled_date
      FROM recurring_entries re
     CROSS JOIN LATERAL get_recurring_dates(
       re.interval_unit, re.interval_count, re.day_of_month, re.weekday,
       re.start_date, re.end_date, get_recurring_account_movements.today, get_recurring_account_movements.to_date
     ) AS d(d_date)
     WHERE re.user_id = get_recurring_account_movements.user_id
       AND NOT EXISTS (
         SELECT 1
           FROM recurring_entry_occurrences o
          WHERE o.recurring_entry_id = re.id
            AND o.scheduled_date = d.d_date
       )
  )
  -- 口座から出る（支出・振替の貸方がこの口座）
  SELECT p.scheduled_date, p.id, NULL::BIGINT, p.name, 0::BIGINT, p.amount::BIGINT
    FROM pending p
   WHERE p.credit_element_type = ELEMENT_ASSETS
     AND p.credit_account_id = get_recurring_account_movements.asset_account_id
  UNION ALL
  -- 口座に入る（収入・振替の借方がこの口座）。支出の借方は費用科目なので見ない
  SELECT p.scheduled_date, p.id, NULL::BIGINT, p.name, p.amount::BIGINT, 0::BIGINT
    FROM pending p
   WHERE p.kind IN (KIND_INCOME, KIND_TRANSFER)
     AND p.debit_account_id = get_recurring_account_movements.asset_account_id
  UNION ALL
  -- カード払い: 引き落とし日に、カードの引き落とし口座から出る
  SELECT pay.payment_date, p.id, p.credit_account_id::BIGINT, p.name, 0::BIGINT, p.amount::BIGINT
    FROM pending p
    JOIN credit_cards cc
      ON cc.liability_account_id = p.credit_account_id
     AND cc.user_id = p.user_id
   CROSS JOIN LATERAL (
     SELECT get_payment_date(cc.cutoff_day, cc.payment_day, p.scheduled_date) AS payment_date
   ) pay
   WHERE p.credit_element_type = ELEMENT_LIABILITIES
     AND cc.bank_account_id = get_recurring_account_movements.asset_account_id
     AND pay.payment_date <= get_recurring_account_movements.to_date
  UNION ALL
  -- 引き落とし先がカードのカード（M53。キャリア決済など）: 請求される日に払うカードの払いになり、
  -- 払うカードの締め日・支払日に、その引き落とし口座から出る
  SELECT pay.payment_date, p.id, p.credit_account_id::BIGINT, p.name, 0::BIGINT, p.amount::BIGINT
    FROM pending p
    JOIN credit_cards cc
      ON cc.liability_account_id = p.credit_account_id
     AND cc.user_id = p.user_id
    JOIN credit_cards pc
      ON pc.liability_account_id = cc.payment_card_id
     AND pc.user_id = p.user_id
   CROSS JOIN LATERAL (
     SELECT get_payment_date(
       pc.cutoff_day, pc.payment_day, get_card_charge_date(cc.cutoff_day, cc.payment_day, p.scheduled_date)
     ) AS payment_date
   ) pay
   WHERE p.credit_element_type = ELEMENT_LIABILITIES
     AND pc.bank_account_id = get_recurring_account_movements.asset_account_id
     AND pay.payment_date <= get_recurring_account_movements.to_date;
END;
$$;


--
-- Name: get_recurring_dates(integer, integer, integer, integer, date, date, date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_recurring_dates(interval_unit integer, interval_count integer, day_of_month integer, weekday integer, start_date date, end_date date, from_date date, to_date date) RETURNS SETOF date
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_from DATE;
  v_to DATE;
  v_start_month INT;
  v_first_step INT;
  v_last_step INT;
  v_first_date DATE;
  v_step_days INT;
  INTERVAL_UNIT_MONTH CONSTANT INT := 1;
  INTERVAL_UNIT_WEEK CONSTANT INT := 2;
  DAYS_PER_WEEK CONSTANT INT := 7;
BEGIN
  IF interval_unit NOT IN (INTERVAL_UNIT_MONTH, INTERVAL_UNIT_WEEK) THEN
    RAISE EXCEPTION 'interval_unit not supported: %', interval_unit;
  END IF;

  -- 開始日より前・終了日より後の回は出さない
  v_from := GREATEST(from_date, start_date);
  v_to := LEAST(to_date, COALESCE(end_date, to_date));

  IF v_from > v_to THEN
    RETURN;
  END IF;

  -- 週単位は、開始日から最初の weekday 曜日（0 = 日曜。開始日がその曜日なら開始日）から、interval_count 週ごと
  IF interval_unit = INTERVAL_UNIT_WEEK THEN
    v_first_date := start_date + ((weekday - EXTRACT(DOW FROM start_date)::INT + DAYS_PER_WEEK) % DAYS_PER_WEEK);
    v_step_days := interval_count * DAYS_PER_WEEK;

    RETURN QUERY
    SELECT v_first_date + s.step * v_step_days
      FROM GENERATE_SERIES(
             GREATEST(0, CEIL((v_from - v_first_date)::NUMERIC / v_step_days)::INT),
             FLOOR((v_to - v_first_date)::NUMERIC / v_step_days)::INT
           ) AS s(step)
     ORDER BY 1;
    RETURN;
  END IF;

  -- 予定のある月は、開始日の月から interval_count ヶ月ごと。月を「年 × 12 + 月」の通し番号で数え、
  -- 期間にかかる回（step）だけを作る。月に無い日（2 月 30 日など）は月末にするので、31 日は月末になる
  v_start_month := EXTRACT(YEAR FROM start_date)::INT * 12 + EXTRACT(MONTH FROM start_date)::INT - 1;
  v_first_step := GREATEST(
    0,
    (EXTRACT(YEAR FROM v_from)::INT * 12 + EXTRACT(MONTH FROM v_from)::INT - 1 - v_start_month) / interval_count
  );
  v_last_step :=
    (EXTRACT(YEAR FROM v_to)::INT * 12 + EXTRACT(MONTH FROM v_to)::INT - 1 - v_start_month) / interval_count;

  RETURN QUERY
  SELECT d.d_date
    FROM GENERATE_SERIES(v_first_step, v_last_step) AS s(step)
   CROSS JOIN LATERAL (
     SELECT (v_start_month + s.step * interval_count) / 12 AS m_year,
            (v_start_month + s.step * interval_count) % 12 + 1 AS m_month
   ) m
   CROSS JOIN LATERAL (
     SELECT LEAST(
              MAKE_DATE(m.m_year, m.m_month, 1) + (day_of_month - 1),
              get_last_date_of_month(m.m_year, m.m_month)
            ) AS d_date
   ) d
   WHERE d.d_date BETWEEN v_from AND v_to
   ORDER BY d.d_date;
END;
$$;


--
-- Name: get_revolving_balance(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_revolving_balance(user_id integer, liability_account_id integer) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: get_stock_holdings(integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_stock_holdings(user_id integer, as_of_date date) RETURNS TABLE(account_id bigint, account_name text, shares bigint, cost bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
  ELEMENT_ASSETS CONSTANT INT := 1;
  ASSET_TYPE_INVESTMENT CONSTANT INT := 5;
  INVESTMENT_KIND_STOCK CONSTANT INT := 1;
BEGIN
  -- 銘柄は種別「投資」で区分「株式」の口座。指定日（含む）までの仕訳から、株数（借方 - 貸方）と取得額（口座の残高）を求める。
  -- iDeCo・NISA のファンド（区分「投資信託・年金」）は金額だけで管理するので出さない
  RETURN QUERY
  WITH movements AS (
    SELECT d.account_id AS account_id, d.shares::BIGINT AS shares, d.amount::BIGINT AS amount
      FROM debits d
      JOIN journals j ON j.id = d.journal_id
     WHERE j.user_id = get_stock_holdings.user_id
       AND j.journal_dt <= as_of_date
       AND d.element_type = ELEMENT_ASSETS
    UNION ALL
    SELECT c.account_id, -c.shares::BIGINT, -c.amount::BIGINT
      FROM credits c
      JOIN journals j ON j.id = c.journal_id
     WHERE j.user_id = get_stock_holdings.user_id
       AND j.journal_dt <= as_of_date
       AND c.element_type = ELEMENT_ASSETS
  )
  SELECT aa.id::BIGINT,
         aa.name,
         COALESCE(SUM(m.shares), 0)::BIGINT,
         COALESCE(SUM(m.amount), 0)::BIGINT
    FROM asset_accounts aa
    JOIN movements m ON m.account_id = aa.id
   WHERE aa.user_id = get_stock_holdings.user_id
     AND aa.asset_type = ASSET_TYPE_INVESTMENT
     AND aa.investment_kind = INVESTMENT_KIND_STOCK
   GROUP BY aa.id, aa.name
  HAVING COUNT(m.shares) > 0
   ORDER BY aa.id;
END;
$$;


--
-- Name: get_tag_items(integer, integer, date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_tag_items(user_id integer, tag_id integer, from_date date, to_date date) RETURNS TABLE(journal_id bigint, journal_date date, store_name text, item_name text, account_id bigint, account_name text, amount bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
  ELEMENT_EXPENSES CONSTANT INT := 5;
BEGIN
  -- タグは本人のものだけ。他ユーザーのタグと存在しないタグは区別しない
  IF NOT EXISTS (
    SELECT 1
      FROM tags tg
     WHERE tg.id = get_tag_items.tag_id
       AND tg.user_id = get_tag_items.user_id
  ) THEN
    RAISE EXCEPTION 'tag not found: %', tag_id;
  END IF;

  -- 期間内に、タグが付いた費用の明細を、仕訳日・明細の順に返す
  RETURN QUERY
  SELECT j.id::BIGINT, j.journal_dt, j.store_name, d.item_name, d.account_id::BIGINT, ea.name, d.amount::BIGINT
    FROM debit_tags dt
    JOIN debits d ON d.id = dt.debit_id
    JOIN journals j ON j.id = d.journal_id
    LEFT JOIN expense_accounts ea ON ea.id = d.account_id
   WHERE dt.tag_id = get_tag_items.tag_id
     AND d.element_type = ELEMENT_EXPENSES
     AND j.user_id = get_tag_items.user_id
     AND j.journal_dt BETWEEN from_date AND to_date
   ORDER BY j.journal_dt, d.id;
END;
$$;


--
-- Name: get_tag_monthly_totals(integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_tag_monthly_totals(user_id integer, tag_id integer, target_year integer) RETURNS TABLE(month integer, amount bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_year_start DATE;
  ELEMENT_EXPENSES CONSTANT INT := 5;
BEGIN
  -- タグは本人のものだけ。他ユーザーのタグと存在しないタグは区別しない
  IF NOT EXISTS (
    SELECT 1
      FROM tags tg
     WHERE tg.id = get_tag_monthly_totals.tag_id
       AND tg.user_id = get_tag_monthly_totals.user_id
  ) THEN
    RAISE EXCEPTION 'tag not found: %', tag_id;
  END IF;

  v_year_start := MAKE_DATE(target_year, 1, 1);

  -- タグが付いた費用の明細を、仕訳日（買った日）の月ごとに合計する。明細の無い月も 0 で返す
  RETURN QUERY
  SELECT m.m_month::INT, COALESCE(SUM(t.t_amount), 0)::BIGINT
    FROM GENERATE_SERIES(1, 12) AS m(m_month)
    LEFT JOIN (
      SELECT EXTRACT(MONTH FROM j.journal_dt)::INT AS t_month, d.amount::BIGINT AS t_amount
        FROM debit_tags dt
        JOIN debits d ON d.id = dt.debit_id
        JOIN journals j ON j.id = d.journal_id
       WHERE dt.tag_id = get_tag_monthly_totals.tag_id
         AND d.element_type = ELEMENT_EXPENSES
         AND j.user_id = get_tag_monthly_totals.user_id
         AND j.journal_dt >= v_year_start
         AND j.journal_dt < (v_year_start + INTERVAL '1 year')::DATE
    ) t ON t.t_month = m.m_month
   GROUP BY m.m_month
   ORDER BY m.m_month;
END;
$$;


--
-- Name: insert_journal_entry(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.insert_journal_entry(journal_data jsonb) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  new_journal_id INT;
  v_journal_date DATE;
  v_store_name TEXT;
  v_user_id INT;
  v_sum_debit INT := 0;
  v_sum_credit INT := 0;
  v_entry RECORD;
  v_available BOOLEAN;
  v_debit RECORD;
  v_debit_id BIGINT;
  v_sum_point_debit INT := 0;
  v_sum_revenue_credit INT := 0;
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ELEMENT_EQUITY CONSTANT INT := 3;
  ELEMENT_REVENUE CONSTANT INT := 4;
  ELEMENT_EXPENSES CONSTANT INT := 5;
  ASSET_TYPE_POINT CONSTANT INT := 7;
BEGIN
  -- 1. 借方の合計金額を計算
  SELECT COALESCE(SUM(amount), 0) INTO v_sum_debit
  FROM jsonb_to_recordset(journal_data->'debits') AS x(amount INT);

  -- 2. 貸方の合計金額を計算
  SELECT COALESCE(SUM(amount), 0) INTO v_sum_credit
  FROM jsonb_to_recordset(journal_data->'credits') AS x(amount INT);

  -- 3. 貸借不一致のバリデーション（金額が合わなければエラーを投げる）
  IF v_sum_debit <> v_sum_credit THEN
    RAISE EXCEPTION 'unbalance debit and credit. debit: %, credit: %', v_sum_debit, v_sum_credit
      USING ERRCODE = 'P0001'; -- Check Violation のエラーコードを指定
  END IF;

  -- 金額が一致している場合のみ、以降のインサート処理が実行されます
  -- 4. 親情報の抽出
  v_journal_date := (journal_data->>'date')::DATE;
  v_store_name   := (journal_data->>'store_name')::TEXT;
  v_user_id      := (journal_data->>'user_id')::INT;

  -- 4.5 借方・貸方の科目が使えるか確認する
  -- 資産・負債科目は本人のもののみ。費用・収益・資本科目は共通科目（user_id IS NULL）も使える。
  -- 他人の科目と存在しない科目は区別しない
  FOR v_entry IN
    SELECT d.element_type, d.account_id
      FROM jsonb_to_recordset(journal_data->'debits') AS d(element_type INT, account_id INT)
    UNION ALL
    SELECT c.element_type, c.account_id
      FROM jsonb_to_recordset(journal_data->'credits') AS c(element_type INT, account_id INT)
  LOOP
    v_available := CASE v_entry.element_type
      WHEN ELEMENT_ASSETS THEN EXISTS (
        SELECT 1 FROM asset_accounts a
         WHERE a.id = v_entry.account_id AND a.user_id = v_user_id
      )
      WHEN ELEMENT_LIABILITIES THEN EXISTS (
        SELECT 1 FROM liability_accounts a
         WHERE a.id = v_entry.account_id AND a.user_id = v_user_id
      )
      WHEN ELEMENT_EQUITY THEN EXISTS (
        SELECT 1 FROM equity_accounts a
         WHERE a.id = v_entry.account_id AND (a.user_id IS NULL OR a.user_id = v_user_id)
      )
      WHEN ELEMENT_REVENUE THEN EXISTS (
        SELECT 1 FROM revenue_accounts a
         WHERE a.id = v_entry.account_id AND (a.user_id IS NULL OR a.user_id = v_user_id)
      )
      WHEN ELEMENT_EXPENSES THEN EXISTS (
        SELECT 1 FROM expense_accounts a
         WHERE a.id = v_entry.account_id AND (a.user_id IS NULL OR a.user_id = v_user_id)
      )
      ELSE FALSE
    END;

    IF NOT v_available THEN
      RAISE EXCEPTION 'account not found: element_type=%, account_id=%', v_entry.element_type, v_entry.account_id;
    END IF;
  END LOOP;

  -- 4.55 お買い物でもらったポイント（M33）。借方「ポイントの口座」と貸方「収益科目」を同じ仕訳に入れる。
  -- 収益の貸方は、もらったポイントのためだけに使えるので、ポイントの口座の借方の合計と同じ額にする
  -- （収入は収入登録で入れる。ポイントの口座へ移すのは振替で入れる）
  SELECT COALESCE(SUM(d.amount), 0)
    INTO v_sum_point_debit
    FROM jsonb_to_recordset(journal_data->'debits') AS d(element_type INT, account_id INT, amount INT)
    JOIN asset_accounts aa ON aa.id = d.account_id
   WHERE d.element_type = ELEMENT_ASSETS
     AND aa.asset_type = ASSET_TYPE_POINT
  ;

  SELECT COALESCE(SUM(c.amount), 0)
    INTO v_sum_revenue_credit
    FROM jsonb_to_recordset(journal_data->'credits') AS c(element_type INT, amount INT)
   WHERE c.element_type = ELEMENT_REVENUE
  ;

  IF v_sum_point_debit <> v_sum_revenue_credit THEN
    RAISE EXCEPTION 'earned points must match revenue. points: %, revenue: %', v_sum_point_debit, v_sum_revenue_credit;
  END IF;

  -- 4.6 明細ごとのタグ（tag_ids）を確認する。タグは本人のものだけ、費用の明細にだけ付けられる。
  -- 他人のタグと存在しないタグは区別しない
  IF EXISTS (
    SELECT 1
      FROM jsonb_array_elements(journal_data->'debits') AS e(value)
     CROSS JOIN LATERAL jsonb_array_elements_text(
       CASE WHEN jsonb_typeof(e.value->'tag_ids') = 'array' THEN e.value->'tag_ids' ELSE '[]'::JSONB END
     ) AS t(tag_id)
     WHERE NOT EXISTS (
       SELECT 1 FROM tags tg WHERE tg.id = t.tag_id::BIGINT AND tg.user_id = v_user_id
     )
  ) THEN
    RAISE EXCEPTION 'tag not found';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM jsonb_array_elements(journal_data->'debits') AS e(value)
     WHERE jsonb_typeof(e.value->'tag_ids') = 'array'
       AND jsonb_array_length(e.value->'tag_ids') > 0
       AND (e.value->>'element_type')::INT IS DISTINCT FROM ELEMENT_EXPENSES
  ) THEN
    RAISE EXCEPTION 'tags are only for expense debits';
  END IF;

  -- 4.7 外税で登録した明細の税率・税抜の金額は、お買い物の費用の明細にだけ持たせる（表示のため。金額は amount の税込）
  IF EXISTS (
    SELECT 1
      FROM jsonb_array_elements(journal_data->'debits') AS e(value)
     WHERE e.value->>'tax_rate' IS NOT NULL
       AND (e.value->>'element_type')::INT IS DISTINCT FROM ELEMENT_EXPENSES
  ) THEN
    RAISE EXCEPTION 'tax is only for expense debits';
  END IF;

  -- 4.8 お買い物登録で入れた値引き（M37）。修正・コピーで元の通りに開くための記録で、金額は amount（値引きのあと）。
  -- 明細ごとの値引きと入れた金額（値引きの前）は費用の明細にだけ、レシート全体の値引きは費用の明細のある仕訳にだけ持たせる
  IF EXISTS (
    SELECT 1
      FROM jsonb_array_elements(journal_data->'debits') AS e(value)
     WHERE (e.value->>'discount_value' IS NOT NULL OR e.value->>'entered_amount' IS NOT NULL)
       AND (e.value->>'element_type')::INT IS DISTINCT FROM ELEMENT_EXPENSES
  ) OR (
    (journal_data->>'subtotal_discount_value' IS NOT NULL OR journal_data->>'total_discount' IS NOT NULL)
    AND NOT EXISTS (
      SELECT 1
        FROM jsonb_array_elements(journal_data->'debits') AS e(value)
       WHERE (e.value->>'element_type')::INT = ELEMENT_EXPENSES
    )
  ) THEN
    RAISE EXCEPTION 'discounts are only for expense debits';
  END IF;

  -- 5. 親仕訳データを作成
  INSERT INTO journals (
    journal_dt, store_name, user_id, subtotal_discount_value, subtotal_discount_unit, total_discount
  ) VALUES (
    v_journal_date,
    v_store_name,
    v_user_id,
    (journal_data->>'subtotal_discount_value')::INT,
    journal_data->>'subtotal_discount_unit',
    (journal_data->>'total_discount')::INT
  )
  RETURNING id INTO new_journal_id;

  -- 6. 借方（debits）のインサート。明細ごとのタグも入れるので、1 行ずつ送られた順に入れる
  FOR v_debit IN
    SELECT e.value
      FROM jsonb_array_elements(journal_data->'debits') WITH ORDINALITY AS e(value, ord)
     ORDER BY e.ord
  LOOP
    INSERT INTO debits (
      journal_id, element_type, account_id, item_name, amount, tax_rate, tax_excluded_amount,
      discount_value, discount_unit, entered_amount, user_id
    ) VALUES (
      new_journal_id,
      (v_debit.value->>'element_type')::INT,
      (v_debit.value->>'account_id')::INT,
      v_debit.value->>'item_name',
      (v_debit.value->>'amount')::INT,
      (v_debit.value->>'tax_rate')::INT,
      (v_debit.value->>'tax_excluded_amount')::INT,
      (v_debit.value->>'discount_value')::INT,
      v_debit.value->>'discount_unit',
      (v_debit.value->>'entered_amount')::INT,
      v_user_id
    )
    RETURNING id INTO v_debit_id;

    INSERT INTO debit_tags (debit_id, tag_id)
    SELECT DISTINCT v_debit_id, t.tag_id::BIGINT
      FROM jsonb_array_elements_text(
        CASE WHEN jsonb_typeof(v_debit.value->'tag_ids') = 'array' THEN v_debit.value->'tag_ids' ELSE '[]'::JSONB END
      ) AS t(tag_id);
  END LOOP;

  -- 7. 貸方（credits）のインサート
  -- 分割払い（M49）の回数と手数料の合計は、カード払いの貸方だけが持てる（列の制約でも確かめる）。
  -- 省略したら 1 回払い。引き落とし仕訳は credits_after_insert トリガーが回数分作る。
  -- リボ払い（M50）の印（revolving）は、修正で作り直すときにそのまま受け渡す（リボにするのは set_journal_revolving）。
  -- 請求書の後払い（M52）の期日（due_date）は、買うごとに請求するサービスだけが使う（credits_before_insert トリガーが決める）
  INSERT INTO credits (
    journal_id, element_type, payment_method_type, account_id, amount, user_id,
    installment_count, installment_fee, revolving, due_date
  )
  SELECT
    new_journal_id,
    element_type,
    payment_method_type,
    account_id,
    amount,
    v_user_id,
    COALESCE(installment_count, 1),
    COALESCE(installment_fee, 0),
    COALESCE(revolving, FALSE),
    due_date
  FROM jsonb_to_recordset(journal_data->'credits')
    AS credits(
         element_type INT,
         payment_method_type INT,
         account_id INT,
         amount INT,
         installment_count INT,
         installment_fee INT,
         revolving BOOLEAN,
         due_date DATE
       );

  RETURN new_journal_id;
END;
$$;


--
-- Name: replace_income_journal(integer, date, integer, integer, integer, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.replace_income_journal(journal_id integer, journal_date date, asset_account_id integer, revenue_account_id integer, amount integer, description text, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_new_journal_id INT;
  v_occurrence_entry_ids BIGINT[];
  v_occurrence_dates DATE[];
  ELEMENT_REVENUE CONSTANT INT := 4;
BEGIN
  -- 他ユーザーの仕訳と存在しない仕訳は区別しない。
  -- 同時に修正・削除されないよう、行をロックする
  PERFORM 1
     FROM journals j
    WHERE j.id = replace_income_journal.journal_id
      AND j.user_id = replace_income_journal.user_id
      FOR UPDATE
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'journal not found: %', journal_id;
  END IF;

  -- 修正できるのは収入の仕訳（貸方がすべて収益）だけ
  IF NOT EXISTS (
       SELECT 1
         FROM credits c
        WHERE c.journal_id = replace_income_journal.journal_id
     )
     OR EXISTS (
       SELECT 1
         FROM credits c
        WHERE c.journal_id = replace_income_journal.journal_id
          AND c.element_type <> ELEMENT_REVENUE
     ) THEN
    RAISE EXCEPTION 'journal is not an income journal: %', journal_id;
  END IF;

  -- 決まった支払いから登録した仕訳なら、その回の記録を新しい仕訳に付け替える。
  -- 記録は元の仕訳の削除で一緒に消える（外部キーの ON DELETE CASCADE）ので、先に控えておく
  SELECT ARRAY_AGG(o.recurring_entry_id), ARRAY_AGG(o.scheduled_date)
    INTO v_occurrence_entry_ids, v_occurrence_dates
    FROM recurring_entry_occurrences o
   WHERE o.journal_id = replace_income_journal.journal_id
  ;

  -- 元の仕訳を消して、登録と同じ確認をしながら作り直す。
  -- どちらかで失敗すると、関数全体が取り消されて元の仕訳が残る
  PERFORM delete_journal(replace_income_journal.journal_id, replace_income_journal.user_id);

  v_new_journal_id := create_income_journal(
    journal_date, asset_account_id, revenue_account_id, amount, description, user_id
  );

  IF v_occurrence_entry_ids IS NOT NULL THEN
    INSERT INTO recurring_entry_occurrences (recurring_entry_id, scheduled_date, journal_id)
    SELECT x.entry_id, x.scheduled_date, v_new_journal_id
      FROM UNNEST(v_occurrence_entry_ids, v_occurrence_dates) AS x(entry_id, scheduled_date)
    ;
  END IF;

  RETURN v_new_journal_id;
END;
$$;


--
-- Name: replace_journal_entry(integer, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.replace_journal_entry(journal_id integer, journal_data jsonb) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_user_id INT;
  v_new_journal_id INT;
  v_carry_payment_date DATE;
  v_carry_card_id INT;
  v_occurrence_entry_ids BIGINT[];
  v_occurrence_dates DATE[];
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ELEMENT_REVENUE CONSTANT INT := 4;
  ELEMENT_EXPENSES CONSTANT INT := 5;
  ASSET_TYPE_RECEIVABLE CONSTANT INT := 6;
  ASSET_TYPE_POINT CONSTANT INT := 7;
  PAYMENT_METHOD_CREDIT_CARD CONSTANT INT := 3;
  DIRECT_DEBIT_PAYMENT_DATE_SETTING CONSTANT TEXT := 'app.direct_debit_payment_date';
BEGIN
  v_user_id := (journal_data->>'user_id')::INT;

  -- 他ユーザーの仕訳と存在しない仕訳は区別しない。
  -- 同時に修正・削除されないよう、行をロックする
  PERFORM 1
     FROM journals j
    WHERE j.id = replace_journal_entry.journal_id
      AND j.user_id = v_user_id
      FOR UPDATE
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'journal not found: %', journal_id;
  END IF;

  -- 引き落とし仕訳はカード払いから自動で作られたもの。元のカード払いの仕訳を直せば作り直される
  IF EXISTS (
    SELECT 1
      FROM direct_debit_journals ddj
     WHERE ddj.direct_debit_id = replace_journal_entry.journal_id
  ) THEN
    RAISE EXCEPTION 'direct debit journal cannot be updated: %', journal_id;
  END IF;

  -- 修正できるのはお買い物の仕訳（借方がすべて費用か立替金。もらったポイントの明細は除く）だけ。
  -- 立て替えた分は立替金の口座の明細になり、全額を立て替えたときは費用の明細が無い。
  -- もらったポイント（M33）はポイントの口座の明細で、同じ仕訳の貸方に収益がある。
  -- ポイントの明細だけの仕訳（収入登録でポイントの口座に入れた収入、ポイントの口座への振替）はお買い物ではない。
  -- 開始残高や預け入れは画面の項目が違うので、削除して登録し直す
  IF NOT EXISTS (
       SELECT 1
         FROM debits d
         LEFT JOIN asset_accounts aa
           ON d.element_type = ELEMENT_ASSETS
          AND aa.id = d.account_id
        WHERE d.journal_id = replace_journal_entry.journal_id
          AND (
            d.element_type = ELEMENT_EXPENSES
            OR (d.shares IS NULL AND aa.asset_type = ASSET_TYPE_RECEIVABLE)
          )
     )
     OR EXISTS (
       SELECT 1
         FROM debits d
        WHERE d.journal_id = replace_journal_entry.journal_id
          AND d.element_type <> ELEMENT_EXPENSES
          AND NOT (
            d.element_type = ELEMENT_ASSETS
            AND d.shares IS NULL
            AND EXISTS (
              SELECT 1
                FROM asset_accounts aa
               WHERE aa.id = d.account_id
                 AND aa.asset_type = ASSET_TYPE_RECEIVABLE
            )
          )
          AND NOT (
            d.element_type = ELEMENT_ASSETS
            AND d.shares IS NULL
            AND EXISTS (
              SELECT 1
                FROM asset_accounts aa
               WHERE aa.id = d.account_id
                 AND aa.asset_type = ASSET_TYPE_POINT
            )
            AND EXISTS (
              SELECT 1
                FROM credits c
               WHERE c.journal_id = replace_journal_entry.journal_id
                 AND c.element_type = ELEMENT_REVENUE
            )
          )
     )
     -- 全額おごりの精算（借方が費用だけ、貸方が立替金）は、精算の画面で直す
     OR EXISTS (
       SELECT 1
         FROM credits c
        WHERE c.journal_id = replace_journal_entry.journal_id
          AND c.element_type = ELEMENT_ASSETS
          AND c.payment_method_type = ASSET_TYPE_RECEIVABLE
     )
     -- ローンの返済（M54）は、利息だけの回だと借方が費用だけになる。直すとどの回の返済か分からなくなるので、消して登録し直す
     OR EXISTS (
       SELECT 1
         FROM loan_payments lp
        WHERE lp.journal_id = replace_journal_entry.journal_id
     ) THEN
    RAISE EXCEPTION 'journal is not a shopping journal: %', journal_id;
  END IF;

  -- 修正後も、お買い物の仕訳（借方が費用か本人の立替金。もらったポイントの明細も持てる）のままにする。
  -- ポイントの明細と収益の貸方の額がそろっているかは insert_journal_entry が確かめる
  IF NOT EXISTS (
       SELECT 1
         FROM jsonb_to_recordset(journal_data->'debits') AS x(element_type INT, account_id INT)
        WHERE x.element_type = ELEMENT_EXPENSES
           OR (
             x.element_type = ELEMENT_ASSETS
             AND EXISTS (
               SELECT 1
                 FROM asset_accounts aa
                WHERE aa.id = x.account_id
                  AND aa.user_id = v_user_id
                  AND aa.asset_type = ASSET_TYPE_RECEIVABLE
             )
           )
     )
     OR EXISTS (
       SELECT 1
         FROM jsonb_to_recordset(journal_data->'debits') AS x(element_type INT, account_id INT)
        WHERE x.element_type IS DISTINCT FROM ELEMENT_EXPENSES
          AND NOT (
            x.element_type = ELEMENT_ASSETS
            AND EXISTS (
              SELECT 1
                FROM asset_accounts aa
               WHERE aa.id = x.account_id
                 AND aa.user_id = v_user_id
                 AND aa.asset_type IN (ASSET_TYPE_RECEIVABLE, ASSET_TYPE_POINT)
            )
          )
     ) THEN
    RAISE EXCEPTION 'shopping journal must debit expenses or receivables only';
  END IF;

  -- 引き落とし日を手で変えていたら、その日とカードを覚えておく。
  -- カード払いが 1 つだけの仕訳に限る（複数あると、どの引き落としの日付か決められない）
  SELECT dj.journal_dt, dd.account_id
    INTO v_carry_payment_date, v_carry_card_id
    FROM direct_debit_journals ddj
    JOIN journals dj ON dj.id = ddj.direct_debit_id
    JOIN debits dd ON dd.journal_id = dj.id
   WHERE ddj.original_id = replace_journal_entry.journal_id
     AND ddj.payment_date_overridden
     AND (
       SELECT COUNT(*)
         FROM direct_debit_journals other
        WHERE other.original_id = replace_journal_entry.journal_id
     ) = 1
  ;

  -- 修正後も同じカード 1 枚での 1 回払いで、買った日が引き落とし日より後にならないときだけ引き継ぐ。
  -- それ以外（分割払いにしたときも）は、締め日・支払日からの自動の計算に戻す
  IF v_carry_payment_date IS NOT NULL AND NOT (
    (journal_data->>'date')::DATE <= v_carry_payment_date
    AND (
      SELECT COUNT(*) = 1
             AND BOOL_AND(x.account_id = v_carry_card_id)
             AND BOOL_AND(COALESCE(x.installment_count, 1) = 1)
        FROM jsonb_to_recordset(journal_data->'credits')
          AS x(element_type INT, payment_method_type INT, account_id INT, installment_count INT)
       WHERE x.element_type = ELEMENT_LIABILITIES
         AND x.payment_method_type = PAYMENT_METHOD_CREDIT_CARD
    )
  ) THEN
    v_carry_payment_date := NULL;
  END IF;

  -- 決まった支払いから登録した仕訳なら、その回の記録を新しい仕訳に付け替える。
  -- 記録は元の仕訳の削除で一緒に消える（外部キーの ON DELETE CASCADE）ので、先に控えておく
  SELECT ARRAY_AGG(o.recurring_entry_id), ARRAY_AGG(o.scheduled_date)
    INTO v_occurrence_entry_ids, v_occurrence_dates
    FROM recurring_entry_occurrences o
   WHERE o.journal_id = replace_journal_entry.journal_id
  ;

  -- 元の仕訳（と引き落とし仕訳）を消して、登録と同じ確認をしながら作り直す。
  -- どちらかで失敗すると、関数全体が取り消されて元の仕訳が残る
  PERFORM delete_journal(replace_journal_entry.journal_id, v_user_id);

  IF v_carry_payment_date IS NOT NULL THEN
    -- credits_after_insert トリガーに、引き落とし日として使わせる
    PERFORM set_config(DIRECT_DEBIT_PAYMENT_DATE_SETTING, v_carry_payment_date::TEXT, TRUE);
  END IF;

  v_new_journal_id := insert_journal_entry(journal_data);

  IF v_occurrence_entry_ids IS NOT NULL THEN
    INSERT INTO recurring_entry_occurrences (recurring_entry_id, scheduled_date, journal_id)
    SELECT x.entry_id, x.scheduled_date, v_new_journal_id
      FROM UNNEST(v_occurrence_entry_ids, v_occurrence_dates) AS x(entry_id, scheduled_date)
    ;
  END IF;

  IF v_carry_payment_date IS NOT NULL THEN
    -- 同じトランザクションの後続の仕訳に影響しないよう、指定を消す
    PERFORM set_config(DIRECT_DEBIT_PAYMENT_DATE_SETTING, '', TRUE);

    -- 引き継いだ日も手で変えた日なので、次に修正したときも引き継ぐ
    UPDATE direct_debit_journals ddj
       SET payment_date_overridden = TRUE
     WHERE ddj.original_id = v_new_journal_id
    ;
  END IF;

  RETURN v_new_journal_id;
END;
$$;


--
-- Name: replace_settlement_journal(integer, date, integer, integer, integer, integer, integer, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.replace_settlement_journal(journal_id integer, journal_date date, receivable_account_id integer, settled_amount integer, received_amount integer, to_account_id integer, difference_account_id integer, description text, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_new_journal_id INT;
  ELEMENT_ASSETS CONSTANT INT := 1;
  ASSET_TYPE_RECEIVABLE CONSTANT INT := 6;
BEGIN
  -- 他ユーザーの仕訳と存在しない仕訳は区別しない。
  -- 同時に修正・削除されないよう、行をロックする
  PERFORM 1
     FROM journals j
    WHERE j.id = replace_settlement_journal.journal_id
      AND j.user_id = replace_settlement_journal.user_id
      FOR UPDATE
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'journal not found: %', journal_id;
  END IF;

  -- 修正できるのは精算の仕訳だけ: 貸方に立替金が 1 つある。
  -- 立替金が貸方に来るのは精算だけ（振替では立替金から出せず、お買い物の支払い方法にも出さない）
  IF (
       SELECT COUNT(*)
         FROM credits c
        WHERE c.journal_id = replace_settlement_journal.journal_id
          AND c.element_type = ELEMENT_ASSETS
          AND c.payment_method_type = ASSET_TYPE_RECEIVABLE
     ) <> 1 THEN
    RAISE EXCEPTION 'journal is not a settlement journal: %', journal_id;
  END IF;

  -- 元の仕訳を消して、登録と同じ確認をしながら作り直す。
  -- どちらかで失敗すると、関数全体が取り消されて元の仕訳が残る
  PERFORM delete_journal(replace_settlement_journal.journal_id, replace_settlement_journal.user_id);

  v_new_journal_id := create_settlement_journal(
    journal_date, receivable_account_id, settled_amount, received_amount,
    to_account_id, difference_account_id, description, user_id
  );

  RETURN v_new_journal_id;
END;
$$;


--
-- Name: replace_transfer_journal(integer, date, integer, integer, integer, integer, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.replace_transfer_journal(journal_id integer, journal_date date, from_element_type integer, from_account_id integer, to_account_id integer, amount integer, description text, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_new_journal_id INT;
  v_occurrence_entry_ids BIGINT[];
  v_occurrence_dates DATE[];
  ELEMENT_ASSETS CONSTANT INT := 1;
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  PAYMENT_METHOD_CREDIT_CARD CONSTANT INT := 3;
  ASSET_TYPE_RECEIVABLE CONSTANT INT := 6;
BEGIN
  -- 他ユーザーの仕訳と存在しない仕訳は区別しない。
  -- 同時に修正・削除されないよう、行をロックする
  PERFORM 1
     FROM journals j
    WHERE j.id = replace_transfer_journal.journal_id
      AND j.user_id = replace_transfer_journal.user_id
      FOR UPDATE
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'journal not found: %', journal_id;
  END IF;

  -- 修正できるのは振替の仕訳だけ: 借方が口座 1 つ、貸方が口座かクレジットカード 1 つ。
  -- 引き落とし仕訳（借方がカード）は、この形にならないので含まれない
  IF (
       SELECT COUNT(*)
         FROM debits d
        WHERE d.journal_id = replace_transfer_journal.journal_id
     ) <> 1
     OR NOT EXISTS (
       SELECT 1
         FROM debits d
        WHERE d.journal_id = replace_transfer_journal.journal_id
          AND d.element_type = ELEMENT_ASSETS
     )
     OR (
       SELECT COUNT(*)
         FROM credits c
        WHERE c.journal_id = replace_transfer_journal.journal_id
     ) <> 1
     OR NOT EXISTS (
       SELECT 1
         FROM credits c
        WHERE c.journal_id = replace_transfer_journal.journal_id
          AND (
            c.element_type = ELEMENT_ASSETS
            OR (c.element_type = ELEMENT_LIABILITIES AND c.payment_method_type = PAYMENT_METHOD_CREDIT_CARD)
          )
     )
     -- 株の買い（と損益の出ない売り）も同じ形になるが、株数を持つので振替ではない（作り直すと株数が消える）
     OR EXISTS (
       SELECT 1
         FROM debits d
        WHERE d.journal_id = replace_transfer_journal.journal_id
          AND d.shares IS NOT NULL
     )
     OR EXISTS (
       SELECT 1
         FROM credits c
        WHERE c.journal_id = replace_transfer_journal.journal_id
          AND c.shares IS NOT NULL
     )
     -- 差額の無い精算（借方が入金先、貸方が立替金）も同じ形になるが、精算の画面で直す
     OR EXISTS (
       SELECT 1
         FROM credits c
        WHERE c.journal_id = replace_transfer_journal.journal_id
          AND c.element_type = ELEMENT_ASSETS
          AND c.payment_method_type = ASSET_TYPE_RECEIVABLE
     ) THEN
    RAISE EXCEPTION 'journal is not a transfer journal: %', journal_id;
  END IF;

  -- 決まった振替の回の記録は、仕訳を消すと一緒に消える（ON DELETE CASCADE）ので、先に控えて新しい仕訳に付け直す
  SELECT ARRAY_AGG(o.recurring_entry_id), ARRAY_AGG(o.scheduled_date)
    INTO v_occurrence_entry_ids, v_occurrence_dates
    FROM recurring_entry_occurrences o
   WHERE o.journal_id = replace_transfer_journal.journal_id
  ;

  -- 元の仕訳（とカードからのチャージの引き落とし仕訳）を消して、登録と同じ確認をしながら作り直す。
  -- どちらかで失敗すると、関数全体が取り消されて元の仕訳が残る
  PERFORM delete_journal(replace_transfer_journal.journal_id, replace_transfer_journal.user_id);

  v_new_journal_id := create_transfer_journal(
    journal_date, from_element_type, from_account_id, to_account_id, amount, description, user_id
  );

  IF v_occurrence_entry_ids IS NOT NULL THEN
    INSERT INTO recurring_entry_occurrences (recurring_entry_id, scheduled_date, journal_id)
    SELECT x.entry_id, x.scheduled_date, v_new_journal_id
      FROM UNNEST(v_occurrence_entry_ids, v_occurrence_dates) AS x(entry_id, scheduled_date)
    ;
  END IF;

  RETURN v_new_journal_id;
END;
$$;


--
-- Name: set_journal_revolving(integer, boolean, date, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.set_journal_revolving(journal_id integer, revolving boolean, today date, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_journal journals%ROWTYPE;
  v_credit credits%ROWTYPE;
  v_card_count INT;
  v_direct_debit_ids BIGINT[];
  ELEMENT_LIABILITIES CONSTANT INT := 2;
  ELEMENT_EQUITY CONSTANT INT := 3;
  PAYMENT_METHOD_CREDIT_CARD CONSTANT INT := 3;
BEGIN
  -- あとからリボ（M50）。1 回払いのカード払いの仕訳をリボにする（revolving = TRUE）か、1 回払いに戻す（FALSE）。
  -- 他ユーザーの仕訳と存在しない仕訳は区別しない。同時に修正・削除されないよう、行をロックする
  SELECT j.*
    INTO v_journal
    FROM journals j
   WHERE j.id = set_journal_revolving.journal_id
     AND j.user_id = set_journal_revolving.user_id
     FOR UPDATE
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'journal not found: %', journal_id;
  END IF;

  -- カード払いがちょうど 1 つの仕訳だけ（引き落とし仕訳・リボの毎月の引き落としは、カード払いの貸方を持たない）
  SELECT COUNT(*)
    INTO v_card_count
    FROM credits c
   WHERE c.journal_id = set_journal_revolving.journal_id
     AND c.element_type = ELEMENT_LIABILITIES
     AND c.payment_method_type = PAYMENT_METHOD_CREDIT_CARD
  ;

  -- 払うカードへの請求（M53。引き落とし仕訳）は、1 回払いのまま扱う
  IF v_card_count <> 1 OR EXISTS (
    SELECT 1 FROM direct_debit_journals ddj WHERE ddj.direct_debit_id = set_journal_revolving.journal_id
  ) THEN
    RAISE EXCEPTION 'journal must have one card payment: %', journal_id;
  END IF;

  SELECT c.*
    INTO v_credit
    FROM credits c
   WHERE c.journal_id = set_journal_revolving.journal_id
     AND c.element_type = ELEMENT_LIABILITIES
     AND c.payment_method_type = PAYMENT_METHOD_CREDIT_CARD
  ;

  -- 開始負債（借方が元入金）は変えない。リボの開始残高は create_opening_revolving_balance_journal で入れる
  IF EXISTS (
    SELECT 1 FROM debits d WHERE d.journal_id = set_journal_revolving.journal_id AND d.element_type = ELEMENT_EQUITY
  ) THEN
    RAISE EXCEPTION 'opening balance cannot change revolving: %', journal_id;
  END IF;

  -- 分割払いはリボにしない
  IF v_credit.installment_count > 1 THEN
    RAISE EXCEPTION 'installments cannot be revolving: %', journal_id;
  END IF;

  -- すでにそうなっていれば何もしない
  IF v_credit.revolving = set_journal_revolving.revolving THEN
    RETURN journal_id;
  END IF;

  IF set_journal_revolving.revolving THEN
    IF NOT EXISTS (
      SELECT 1
        FROM credit_cards cc
       WHERE cc.liability_account_id = v_credit.account_id
         AND cc.user_id = set_journal_revolving.user_id
         AND cc.revolving_method IS NOT NULL
    ) THEN
      RAISE EXCEPTION 'revolving not set for card: liability_account_id=%', v_credit.account_id;
    END IF;

    -- 引き落とされた後（引き落とし日が今日以前）は変えられない
    IF EXISTS (
      SELECT 1
        FROM direct_debit_journals ddj
        JOIN journals dj ON dj.id = ddj.direct_debit_id
       WHERE ddj.original_id = set_journal_revolving.journal_id
         AND dj.journal_dt <= today
    ) THEN
      RAISE EXCEPTION 'direct debit already paid: %', journal_id;
    END IF;

    -- 引き落とし仕訳を消して、リボの印を付ける
    v_direct_debit_ids := ARRAY(
      SELECT ddj.direct_debit_id FROM direct_debit_journals ddj WHERE ddj.original_id = set_journal_revolving.journal_id
    );

    DELETE FROM direct_debit_journals ddj WHERE ddj.original_id = set_journal_revolving.journal_id;
    DELETE FROM debits d WHERE d.journal_id = ANY(v_direct_debit_ids);
    DELETE FROM credits c WHERE c.journal_id = ANY(v_direct_debit_ids);
    DELETE FROM journals j WHERE j.id = ANY(v_direct_debit_ids);

    UPDATE credits c SET revolving = TRUE WHERE c.id = v_credit.id;
  ELSE
    -- 1 回払いに戻せるのは、買った日以降の毎月の引き落としを、まだ登録していないときだけ
    -- （登録した引き落としで、この分の元金を払ったかもしれない）
    IF EXISTS (
      SELECT 1
        FROM revolving_payments rp
        JOIN journals pj ON pj.id = rp.journal_id
       WHERE rp.user_id = set_journal_revolving.user_id
         AND rp.liability_account_id = v_credit.account_id
         AND pj.journal_dt >= v_journal.journal_dt
    ) THEN
      RAISE EXCEPTION 'revolving payment already registered: %', journal_id;
    END IF;

    -- 貸方を入れ直して、credits_after_insert トリガーに締め日・支払日から引き落とし仕訳を作らせる
    DELETE FROM credits c WHERE c.id = v_credit.id;

    INSERT INTO credits (
      journal_id, element_type, payment_method_type, account_id, amount, user_id, shares,
      installment_count, installment_fee, revolving
    ) VALUES (
      v_credit.journal_id, v_credit.element_type, v_credit.payment_method_type, v_credit.account_id, v_credit.amount,
      v_credit.user_id, v_credit.shares, 1, 0, FALSE
    );
  END IF;

  RETURN journal_id;
END;
$$;


--
-- Name: update_direct_debit_date(integer, date, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.update_direct_debit_date(journal_id integer, payment_date date, user_id integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_original_date DATE;
BEGIN
  -- 他ユーザーの仕訳と存在しない仕訳は区別しない。
  -- 同時に修正・削除されないよう、行をロックする
  PERFORM 1
     FROM journals j
    WHERE j.id = update_direct_debit_date.journal_id
      AND j.user_id = update_direct_debit_date.user_id
      FOR UPDATE
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'journal not found: %', journal_id;
  END IF;

  -- 日付だけを変えられるのは、カード払いから自動で作られた引き落とし仕訳だけ
  SELECT oj.journal_dt
    INTO v_original_date
    FROM direct_debit_journals ddj
    JOIN journals oj ON oj.id = ddj.original_id
   WHERE ddj.direct_debit_id = update_direct_debit_date.journal_id
  ;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'journal is not a direct debit journal: %', journal_id;
  END IF;

  -- 払うカードへの請求（M53。貸方がカード）の日は変えない。変えると、そこから作った口座の引き落としとずれる
  IF EXISTS (
    SELECT 1
      FROM credits c
     WHERE c.journal_id = update_direct_debit_date.journal_id
       AND c.element_type = 2
  ) THEN
    RAISE EXCEPTION 'card charge date cannot be changed: %', journal_id;
  END IF;

  -- 買う前（開始負債なら開始日より前）に引き落とされることはない。
  -- それ以外は明細の日付をそのまま使い、営業日にはずらさない
  IF payment_date < v_original_date THEN
    RAISE EXCEPTION 'payment date must not be before journal date: payment_date=%, journal_date=%', payment_date, v_original_date;
  END IF;

  UPDATE journals j
     SET journal_dt = update_direct_debit_date.payment_date
   WHERE j.id = update_direct_debit_date.journal_id
  ;

  -- 元のお買い物を修正したときに、この日付を引き継げるよう記録する
  UPDATE direct_debit_journals ddj
     SET payment_date_overridden = TRUE
   WHERE ddj.direct_debit_id = update_direct_debit_date.journal_id
  ;

  RETURN journal_id;
END;
$$;


--
-- Name: update_updated_at_with_current_timestamp(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.update_updated_at_with_current_timestamp() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  NEW.updated_at = CURRENT_TIMESTAMP;
  RETURN NEW;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: ar_internal_metadata; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ar_internal_metadata (
    key character varying NOT NULL,
    value character varying,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: asset_accounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.asset_accounts (
    id bigint NOT NULL,
    asset_type integer NOT NULL,
    name text NOT NULL,
    user_id bigint NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    investment_kind integer,
    reserved_amount integer DEFAULT 0 NOT NULL,
    CONSTRAINT asset_account_asset_type CHECK ((asset_type = ANY (ARRAY[1, 2, 3, 4, 5, 6, 7]))),
    CONSTRAINT asset_account_investment_kind CHECK ((((asset_type = 5) AND (investment_kind = ANY (ARRAY[1, 2]))) OR ((asset_type <> 5) AND (investment_kind IS NULL)))),
    CONSTRAINT asset_account_reserved_amount CHECK (((reserved_amount >= 0) AND ((asset_type = ANY (ARRAY[1, 2, 3])) OR (reserved_amount = 0))))
);


--
-- Name: asset_accounts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.asset_accounts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: asset_accounts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.asset_accounts_id_seq OWNED BY public.asset_accounts.id;


--
-- Name: budget_amounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.budget_amounts (
    id bigint NOT NULL,
    budget_id bigint NOT NULL,
    effective_from date NOT NULL,
    amount integer NOT NULL,
    monthly_amounts integer[],
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT budget_amount_amount CHECK ((amount >= 0)),
    CONSTRAINT budget_amount_monthly_amounts CHECK (((monthly_amounts IS NULL) OR ((cardinality(monthly_amounts) = 12) AND (0 <= ALL (monthly_amounts)) AND (array_position(monthly_amounts, NULL::integer) IS NULL))))
);


--
-- Name: budget_amounts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.budget_amounts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: budget_amounts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.budget_amounts_id_seq OWNED BY public.budget_amounts.id;


--
-- Name: budget_excluded_tags; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.budget_excluded_tags (
    id bigint NOT NULL,
    budget_id bigint NOT NULL,
    tag_id bigint NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: budget_excluded_tags_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.budget_excluded_tags_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: budget_excluded_tags_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.budget_excluded_tags_id_seq OWNED BY public.budget_excluded_tags.id;


--
-- Name: budgets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.budgets (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    name text NOT NULL,
    target_type integer NOT NULL,
    expense_account_id bigint,
    tag_id bigint,
    period_type integer NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    start_date date NOT NULL,
    CONSTRAINT budget_period_type CHECK ((period_type = ANY (ARRAY[1, 2, 3]))),
    CONSTRAINT budget_target CHECK ((((target_type = 1) AND (expense_account_id IS NOT NULL) AND (tag_id IS NULL)) OR ((target_type = 2) AND (tag_id IS NOT NULL) AND (expense_account_id IS NULL))))
);


--
-- Name: budgets_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.budgets_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: budgets_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.budgets_id_seq OWNED BY public.budgets.id;


--
-- Name: credit_cards; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.credit_cards (
    id bigint NOT NULL,
    liability_account_id bigint,
    bank_account_id bigint,
    cutoff_day integer NOT NULL,
    payment_day integer NOT NULL,
    user_id bigint NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    revolving_method integer,
    revolving_monthly_amount integer,
    revolving_annual_rate numeric(5,2),
    payment_card_id bigint,
    CONSTRAINT credit_card_paid_by_card_revolving CHECK (((payment_card_id IS NULL) OR (revolving_method IS NULL))),
    CONSTRAINT credit_card_payment_card_not_self CHECK (((payment_card_id IS NULL) OR (payment_card_id <> liability_account_id))),
    CONSTRAINT credit_card_payment_destination CHECK (((bank_account_id IS NULL) OR (payment_card_id IS NULL))),
    CONSTRAINT credit_card_revolving CHECK ((((revolving_method IS NULL) AND (revolving_monthly_amount IS NULL) AND (revolving_annual_rate IS NULL)) OR ((revolving_method = ANY (ARRAY[1, 2])) AND (revolving_monthly_amount > 0) AND (revolving_annual_rate >= (0)::numeric) AND (revolving_annual_rate <= (100)::numeric)))),
    CONSTRAINT credit_cards_cutoff_day_check CHECK (((cutoff_day >= 1) AND (cutoff_day <= 31))),
    CONSTRAINT credit_cards_payment_day_check CHECK (((payment_day >= 1) AND (payment_day <= 31)))
);


--
-- Name: credit_cards_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.credit_cards_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: credit_cards_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.credit_cards_id_seq OWNED BY public.credit_cards.id;


--
-- Name: credit_cards_updated_at_triggers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.credit_cards_updated_at_triggers (
    id bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: credit_cards_updated_at_triggers_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.credit_cards_updated_at_triggers_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: credit_cards_updated_at_triggers_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.credit_cards_updated_at_triggers_id_seq OWNED BY public.credit_cards_updated_at_triggers.id;


--
-- Name: credits; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.credits (
    id bigint NOT NULL,
    journal_id bigint,
    element_type integer NOT NULL,
    payment_method_type integer NOT NULL,
    account_id integer NOT NULL,
    amount integer NOT NULL,
    user_id bigint NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    shares integer,
    installment_count integer DEFAULT 1 NOT NULL,
    installment_fee integer DEFAULT 0 NOT NULL,
    revolving boolean DEFAULT false NOT NULL,
    due_date date,
    pay_later_paid_journal_id bigint,
    CONSTRAINT credit_element_type CHECK ((element_type = ANY (ARRAY[1, 2, 3, 4, 5]))),
    CONSTRAINT credit_installment CHECK ((((installment_count >= 1) AND (installment_count <= 60)) AND ((installment_count = 1) OR ((element_type = 2) AND (payment_method_type = 3))) AND (installment_fee >= 0) AND ((installment_count > 1) OR (installment_fee = 0)))),
    CONSTRAINT credit_pay_later CHECK ((((due_date IS NULL) AND (pay_later_paid_journal_id IS NULL)) OR ((element_type = 2) AND (payment_method_type = 4) AND (due_date IS NOT NULL)))),
    CONSTRAINT credit_payment_method_type CHECK ((((element_type = 1) AND (payment_method_type = ANY (ARRAY[1, 2, 3, 4, 5, 6, 7]))) OR ((element_type = 2) AND (payment_method_type = ANY (ARRAY[1, 2, 3, 4]))) OR ((element_type = ANY (ARRAY[3, 4, 5])) AND (payment_method_type = 0)))),
    CONSTRAINT credit_revolving CHECK (((NOT revolving) OR ((element_type = 2) AND (payment_method_type = 3) AND (installment_count = 1)))),
    CONSTRAINT credit_shares CHECK (((shares IS NULL) OR ((shares > 0) AND (element_type = 1))))
);


--
-- Name: credits_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.credits_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: credits_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.credits_id_seq OWNED BY public.credits.id;


--
-- Name: debit_tags; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.debit_tags (
    id bigint NOT NULL,
    debit_id bigint NOT NULL,
    tag_id bigint NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: debit_tags_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.debit_tags_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: debit_tags_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.debit_tags_id_seq OWNED BY public.debit_tags.id;


--
-- Name: debits; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.debits (
    id bigint NOT NULL,
    journal_id bigint,
    element_type integer NOT NULL,
    account_id integer NOT NULL,
    item_name text,
    amount integer NOT NULL,
    user_id bigint NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    tax_rate integer,
    tax_excluded_amount integer,
    shares integer,
    discount_value integer,
    discount_unit text,
    entered_amount integer,
    CONSTRAINT debit_discount_columns_together CHECK (((discount_value IS NULL) = (discount_unit IS NULL))),
    CONSTRAINT debit_discount_unit CHECK (((discount_unit IS NULL) OR (discount_unit = ANY (ARRAY['yen'::text, 'percent'::text])))),
    CONSTRAINT debit_discount_value_range CHECK (((discount_value IS NULL) OR ((discount_value >= 0) AND ((discount_unit = 'yen'::text) OR (discount_value <= 100))))),
    CONSTRAINT debit_element_type CHECK ((element_type = ANY (ARRAY[1, 2, 3, 4, 5]))),
    CONSTRAINT debit_entered_amount_range CHECK (((entered_amount IS NULL) OR (entered_amount >= 0))),
    CONSTRAINT debit_shares CHECK (((shares IS NULL) OR ((shares > 0) AND (element_type = 1)))),
    CONSTRAINT debit_tax_columns_together CHECK (((tax_rate IS NULL) = (tax_excluded_amount IS NULL))),
    CONSTRAINT debit_tax_excluded_amount_range CHECK (((tax_excluded_amount IS NULL) OR ((tax_excluded_amount >= 0) AND (tax_excluded_amount <= amount)))),
    CONSTRAINT debit_tax_rate_range CHECK (((tax_rate IS NULL) OR ((tax_rate >= 0) AND (tax_rate <= 100))))
);


--
-- Name: debits_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.debits_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: debits_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.debits_id_seq OWNED BY public.debits.id;


--
-- Name: direct_debit_journals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.direct_debit_journals (
    id bigint NOT NULL,
    original_id bigint,
    direct_debit_id bigint,
    user_id bigint NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    payment_date_overridden boolean DEFAULT false NOT NULL,
    installment_number integer,
    installment_count integer,
    CONSTRAINT direct_debit_journal_installment CHECK ((((installment_number IS NULL) AND (installment_count IS NULL)) OR (((installment_count >= 2) AND (installment_count <= 60)) AND ((installment_number >= 1) AND (installment_number <= installment_count)))))
);


--
-- Name: direct_debit_journals_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.direct_debit_journals_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: direct_debit_journals_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.direct_debit_journals_id_seq OWNED BY public.direct_debit_journals.id;


--
-- Name: direct_debit_journals_updated_at_triggers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.direct_debit_journals_updated_at_triggers (
    id bigint NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL
);


--
-- Name: direct_debit_journals_updated_at_triggers_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.direct_debit_journals_updated_at_triggers_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: direct_debit_journals_updated_at_triggers_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.direct_debit_journals_updated_at_triggers_id_seq OWNED BY public.direct_debit_journals_updated_at_triggers.id;


--
-- Name: equity_accounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.equity_accounts (
    id bigint NOT NULL,
    name text NOT NULL,
    user_id bigint,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: equity_accounts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.equity_accounts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: equity_accounts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.equity_accounts_id_seq OWNED BY public.equity_accounts.id;


--
-- Name: expense_accounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.expense_accounts (
    id bigint NOT NULL,
    parent_id bigint,
    name text NOT NULL,
    user_id bigint,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: expense_accounts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.expense_accounts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: expense_accounts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.expense_accounts_id_seq OWNED BY public.expense_accounts.id;


--
-- Name: holiday_types; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.holiday_types (
    id bigint NOT NULL,
    name text NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: holiday_types_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.holiday_types_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: holiday_types_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.holiday_types_id_seq OWNED BY public.holiday_types.id;


--
-- Name: holidays; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.holidays (
    id bigint NOT NULL,
    holiday date NOT NULL,
    holiday_type_id bigint,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: holidays_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.holidays_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: holidays_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.holidays_id_seq OWNED BY public.holidays.id;


--
-- Name: journals; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.journals (
    id bigint NOT NULL,
    journal_dt date NOT NULL,
    store_id bigint,
    store_name text,
    user_id bigint NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    subtotal_discount_value integer,
    subtotal_discount_unit text,
    total_discount integer,
    CONSTRAINT journal_subtotal_discount_columns_together CHECK (((subtotal_discount_value IS NULL) = (subtotal_discount_unit IS NULL))),
    CONSTRAINT journal_subtotal_discount_unit CHECK (((subtotal_discount_unit IS NULL) OR (subtotal_discount_unit = ANY (ARRAY['yen'::text, 'percent'::text])))),
    CONSTRAINT journal_subtotal_discount_value_range CHECK (((subtotal_discount_value IS NULL) OR ((subtotal_discount_value >= 0) AND ((subtotal_discount_unit = 'yen'::text) OR (subtotal_discount_value <= 100))))),
    CONSTRAINT journal_total_discount_range CHECK (((total_discount IS NULL) OR (total_discount >= 0)))
);


--
-- Name: journals_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.journals_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: journals_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.journals_id_seq OWNED BY public.journals.id;


--
-- Name: liability_accounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.liability_accounts (
    id bigint NOT NULL,
    liability_type integer NOT NULL,
    name text NOT NULL,
    user_id bigint NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT liability_account_liability_type CHECK ((liability_type = ANY (ARRAY[1, 2, 3, 4])))
);


--
-- Name: liability_accounts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.liability_accounts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: liability_accounts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.liability_accounts_id_seq OWNED BY public.liability_accounts.id;


--
-- Name: loan_payments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.loan_payments (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    loan_id bigint NOT NULL,
    journal_id bigint NOT NULL,
    payment_month date NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT loan_payment_month CHECK ((EXTRACT(day FROM payment_month) = (1)::numeric))
);


--
-- Name: loan_payments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.loan_payments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: loan_payments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.loan_payments_id_seq OWNED BY public.loan_payments.id;


--
-- Name: loan_terms; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.loan_terms (
    id bigint NOT NULL,
    loan_id bigint NOT NULL,
    start_month date NOT NULL,
    annual_rate numeric(6,3) NOT NULL,
    repayment_type integer NOT NULL,
    monthly_amount integer,
    bonus_months integer[] DEFAULT '{}'::integer[] NOT NULL,
    bonus_amount integer DEFAULT 0 NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    rate_fixed_until date,
    CONSTRAINT loan_term_annual_rate CHECK (((annual_rate >= (0)::numeric) AND (annual_rate <= (100)::numeric))),
    CONSTRAINT loan_term_bonus_months CHECK ((bonus_months <@ ARRAY[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12])),
    CONSTRAINT loan_term_rate_fixed_until CHECK (((rate_fixed_until IS NULL) OR ((EXTRACT(day FROM rate_fixed_until) = (1)::numeric) AND (rate_fixed_until >= start_month)))),
    CONSTRAINT loan_term_repayment CHECK ((((repayment_type = 1) AND ((monthly_amount IS NULL) OR (monthly_amount > 0)) AND (bonus_amount >= 0) AND ((bonus_amount > 0) = (cardinality(bonus_months) > 0))) OR ((repayment_type = 2) AND (monthly_amount IS NULL) AND (bonus_amount = 0) AND (cardinality(bonus_months) = 0)))),
    CONSTRAINT loan_term_start_month CHECK ((EXTRACT(day FROM start_month) = (1)::numeric))
);


--
-- Name: loan_terms_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.loan_terms_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: loan_terms_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.loan_terms_id_seq OWNED BY public.loan_terms.id;


--
-- Name: loans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.loans (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    liability_account_id bigint NOT NULL,
    bank_account_id bigint NOT NULL,
    interest_expense_account_id bigint NOT NULL,
    opening_journal_id bigint NOT NULL,
    payment_day integer NOT NULL,
    first_payment_month date NOT NULL,
    payment_count integer NOT NULL,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT loan_first_payment_month CHECK ((EXTRACT(day FROM first_payment_month) = (1)::numeric)),
    CONSTRAINT loan_payment_count CHECK (((payment_count >= 1) AND (payment_count <= 600))),
    CONSTRAINT loan_payment_day CHECK (((payment_day >= 1) AND (payment_day <= 31)))
);


--
-- Name: loans_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.loans_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: loans_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.loans_id_seq OWNED BY public.loans.id;


--
-- Name: pay_later_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pay_later_settings (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    liability_account_id bigint NOT NULL,
    billing_type integer NOT NULL,
    cutoff_day integer,
    due_day integer,
    due_days integer,
    created_at timestamp(6) without time zone NOT NULL,
    updated_at timestamp(6) without time zone NOT NULL,
    CONSTRAINT pay_later_setting_billing CHECK ((((billing_type = 1) AND ((cutoff_day >= 1) AND (cutoff_day <= 31)) AND ((due_day >= 1) AND (due_day <= 31)) AND (due_days IS NULL)) OR ((billing_type = 2) AND ((due_days >= 0) AND (due_days <= 365)) AND (cutoff_day IS NULL) AND (due_day IS NULL))))
);


--
-- Name: pay_later_settings_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.pay_later_settings_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: pay_later_settings_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.pay_later_settings_id_seq OWNED BY public.pay_later_settings.id;


--
-- Name: recurring_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.recurring_entries (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    name text NOT NULL,
    kind integer NOT NULL,
    store_name text,
    item_name text,
    amount integer NOT NULL,
    debit_account_id integer NOT NULL,
    credit_element_type integer NOT NULL,
    credit_account_id integer NOT NULL,
    interval_unit integer NOT NULL,
    interval_count integer NOT NULL,
    day_of_month integer,
    weekday integer,
    start_date date NOT NULL,
    end_date date,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT recurring_entry_amount CHECK ((amount > 0)),
    CONSTRAINT recurring_entry_credit_element_type CHECK ((((kind = 1) AND (credit_element_type = ANY (ARRAY[1, 2]))) OR ((kind = 2) AND (credit_element_type = 4)) OR ((kind = 3) AND (credit_element_type = ANY (ARRAY[1, 2]))))),
    CONSTRAINT recurring_entry_interval_count CHECK (((interval_count >= 1) AND (interval_count <= 12))),
    CONSTRAINT recurring_entry_kind CHECK ((kind = ANY (ARRAY[1, 2, 3]))),
    CONSTRAINT recurring_entry_period CHECK (((end_date IS NULL) OR (end_date >= start_date))),
    CONSTRAINT recurring_entry_schedule CHECK ((((interval_unit = 1) AND ((day_of_month >= 1) AND (day_of_month <= 31)) AND (weekday IS NULL)) OR ((interval_unit = 2) AND ((weekday >= 0) AND (weekday <= 6)) AND (day_of_month IS NULL))))
);


--
-- Name: recurring_entries_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.recurring_entries_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: recurring_entries_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.recurring_entries_id_seq OWNED BY public.recurring_entries.id;


--
-- Name: recurring_entry_occurrences; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.recurring_entry_occurrences (
    id bigint NOT NULL,
    recurring_entry_id bigint NOT NULL,
    scheduled_date date NOT NULL,
    journal_id bigint,
    skipped boolean DEFAULT false NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT recurring_entry_occurrence_journal_or_skipped CHECK (((journal_id IS NOT NULL) <> skipped))
);


--
-- Name: recurring_entry_occurrences_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.recurring_entry_occurrences_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: recurring_entry_occurrences_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.recurring_entry_occurrences_id_seq OWNED BY public.recurring_entry_occurrences.id;


--
-- Name: revenue_accounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.revenue_accounts (
    id bigint NOT NULL,
    parent_id bigint,
    name text NOT NULL,
    user_id bigint,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: revenue_accounts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.revenue_accounts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: revenue_accounts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.revenue_accounts_id_seq OWNED BY public.revenue_accounts.id;


--
-- Name: revolving_payments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.revolving_payments (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    liability_account_id bigint NOT NULL,
    journal_id bigint NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: revolving_payments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.revolving_payments_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: revolving_payments_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.revolving_payments_id_seq OWNED BY public.revolving_payments.id;


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_migrations (
    version character varying NOT NULL
);


--
-- Name: stores; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stores (
    id bigint NOT NULL,
    name text,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: stores_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.stores_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: stores_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.stores_id_seq OWNED BY public.stores.id;


--
-- Name: tags; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tags (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    name text NOT NULL,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


--
-- Name: tags_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tags_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tags_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tags_id_seq OWNED BY public.tags.id;


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    id bigint NOT NULL,
    name text,
    created_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp(6) without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    password_digest text,
    admin boolean DEFAULT false NOT NULL,
    uncategorized_reminder_hidden boolean DEFAULT false NOT NULL
);


--
-- Name: users_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.users_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: users_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.users_id_seq OWNED BY public.users.id;


--
-- Name: asset_accounts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.asset_accounts ALTER COLUMN id SET DEFAULT nextval('public.asset_accounts_id_seq'::regclass);


--
-- Name: budget_amounts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budget_amounts ALTER COLUMN id SET DEFAULT nextval('public.budget_amounts_id_seq'::regclass);


--
-- Name: budget_excluded_tags id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budget_excluded_tags ALTER COLUMN id SET DEFAULT nextval('public.budget_excluded_tags_id_seq'::regclass);


--
-- Name: budgets id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budgets ALTER COLUMN id SET DEFAULT nextval('public.budgets_id_seq'::regclass);


--
-- Name: credit_cards id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_cards ALTER COLUMN id SET DEFAULT nextval('public.credit_cards_id_seq'::regclass);


--
-- Name: credit_cards_updated_at_triggers id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_cards_updated_at_triggers ALTER COLUMN id SET DEFAULT nextval('public.credit_cards_updated_at_triggers_id_seq'::regclass);


--
-- Name: credits id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credits ALTER COLUMN id SET DEFAULT nextval('public.credits_id_seq'::regclass);


--
-- Name: debit_tags id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debit_tags ALTER COLUMN id SET DEFAULT nextval('public.debit_tags_id_seq'::regclass);


--
-- Name: debits id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debits ALTER COLUMN id SET DEFAULT nextval('public.debits_id_seq'::regclass);


--
-- Name: direct_debit_journals id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direct_debit_journals ALTER COLUMN id SET DEFAULT nextval('public.direct_debit_journals_id_seq'::regclass);


--
-- Name: direct_debit_journals_updated_at_triggers id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direct_debit_journals_updated_at_triggers ALTER COLUMN id SET DEFAULT nextval('public.direct_debit_journals_updated_at_triggers_id_seq'::regclass);


--
-- Name: equity_accounts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.equity_accounts ALTER COLUMN id SET DEFAULT nextval('public.equity_accounts_id_seq'::regclass);


--
-- Name: expense_accounts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_accounts ALTER COLUMN id SET DEFAULT nextval('public.expense_accounts_id_seq'::regclass);


--
-- Name: holiday_types id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.holiday_types ALTER COLUMN id SET DEFAULT nextval('public.holiday_types_id_seq'::regclass);


--
-- Name: holidays id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.holidays ALTER COLUMN id SET DEFAULT nextval('public.holidays_id_seq'::regclass);


--
-- Name: journals id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.journals ALTER COLUMN id SET DEFAULT nextval('public.journals_id_seq'::regclass);


--
-- Name: liability_accounts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.liability_accounts ALTER COLUMN id SET DEFAULT nextval('public.liability_accounts_id_seq'::regclass);


--
-- Name: loan_payments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_payments ALTER COLUMN id SET DEFAULT nextval('public.loan_payments_id_seq'::regclass);


--
-- Name: loan_terms id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_terms ALTER COLUMN id SET DEFAULT nextval('public.loan_terms_id_seq'::regclass);


--
-- Name: loans id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans ALTER COLUMN id SET DEFAULT nextval('public.loans_id_seq'::regclass);


--
-- Name: pay_later_settings id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pay_later_settings ALTER COLUMN id SET DEFAULT nextval('public.pay_later_settings_id_seq'::regclass);


--
-- Name: recurring_entries id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recurring_entries ALTER COLUMN id SET DEFAULT nextval('public.recurring_entries_id_seq'::regclass);


--
-- Name: recurring_entry_occurrences id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recurring_entry_occurrences ALTER COLUMN id SET DEFAULT nextval('public.recurring_entry_occurrences_id_seq'::regclass);


--
-- Name: revenue_accounts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.revenue_accounts ALTER COLUMN id SET DEFAULT nextval('public.revenue_accounts_id_seq'::regclass);


--
-- Name: revolving_payments id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.revolving_payments ALTER COLUMN id SET DEFAULT nextval('public.revolving_payments_id_seq'::regclass);


--
-- Name: stores id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stores ALTER COLUMN id SET DEFAULT nextval('public.stores_id_seq'::regclass);


--
-- Name: tags id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags ALTER COLUMN id SET DEFAULT nextval('public.tags_id_seq'::regclass);


--
-- Name: users id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users ALTER COLUMN id SET DEFAULT nextval('public.users_id_seq'::regclass);


--
-- Name: ar_internal_metadata ar_internal_metadata_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ar_internal_metadata
    ADD CONSTRAINT ar_internal_metadata_pkey PRIMARY KEY (key);


--
-- Name: asset_accounts asset_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.asset_accounts
    ADD CONSTRAINT asset_accounts_pkey PRIMARY KEY (id);


--
-- Name: budget_amounts budget_amounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budget_amounts
    ADD CONSTRAINT budget_amounts_pkey PRIMARY KEY (id);


--
-- Name: budget_excluded_tags budget_excluded_tags_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budget_excluded_tags
    ADD CONSTRAINT budget_excluded_tags_pkey PRIMARY KEY (id);


--
-- Name: budgets budgets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budgets
    ADD CONSTRAINT budgets_pkey PRIMARY KEY (id);


--
-- Name: credit_cards credit_cards_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_cards
    ADD CONSTRAINT credit_cards_pkey PRIMARY KEY (id);


--
-- Name: credit_cards_updated_at_triggers credit_cards_updated_at_triggers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_cards_updated_at_triggers
    ADD CONSTRAINT credit_cards_updated_at_triggers_pkey PRIMARY KEY (id);


--
-- Name: credits credits_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credits
    ADD CONSTRAINT credits_pkey PRIMARY KEY (id);


--
-- Name: debit_tags debit_tags_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debit_tags
    ADD CONSTRAINT debit_tags_pkey PRIMARY KEY (id);


--
-- Name: debits debits_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debits
    ADD CONSTRAINT debits_pkey PRIMARY KEY (id);


--
-- Name: direct_debit_journals direct_debit_journals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direct_debit_journals
    ADD CONSTRAINT direct_debit_journals_pkey PRIMARY KEY (id);


--
-- Name: direct_debit_journals_updated_at_triggers direct_debit_journals_updated_at_triggers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direct_debit_journals_updated_at_triggers
    ADD CONSTRAINT direct_debit_journals_updated_at_triggers_pkey PRIMARY KEY (id);


--
-- Name: equity_accounts equity_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.equity_accounts
    ADD CONSTRAINT equity_accounts_pkey PRIMARY KEY (id);


--
-- Name: expense_accounts expense_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_accounts
    ADD CONSTRAINT expense_accounts_pkey PRIMARY KEY (id);


--
-- Name: holiday_types holiday_types_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.holiday_types
    ADD CONSTRAINT holiday_types_pkey PRIMARY KEY (id);


--
-- Name: holidays holidays_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.holidays
    ADD CONSTRAINT holidays_pkey PRIMARY KEY (id);


--
-- Name: journals journals_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.journals
    ADD CONSTRAINT journals_pkey PRIMARY KEY (id);


--
-- Name: liability_accounts liability_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.liability_accounts
    ADD CONSTRAINT liability_accounts_pkey PRIMARY KEY (id);


--
-- Name: loan_payments loan_payments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_payments
    ADD CONSTRAINT loan_payments_pkey PRIMARY KEY (id);


--
-- Name: loan_terms loan_terms_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_terms
    ADD CONSTRAINT loan_terms_pkey PRIMARY KEY (id);


--
-- Name: loans loans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT loans_pkey PRIMARY KEY (id);


--
-- Name: pay_later_settings pay_later_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pay_later_settings
    ADD CONSTRAINT pay_later_settings_pkey PRIMARY KEY (id);


--
-- Name: recurring_entries recurring_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recurring_entries
    ADD CONSTRAINT recurring_entries_pkey PRIMARY KEY (id);


--
-- Name: recurring_entry_occurrences recurring_entry_occurrences_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recurring_entry_occurrences
    ADD CONSTRAINT recurring_entry_occurrences_pkey PRIMARY KEY (id);


--
-- Name: revenue_accounts revenue_accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.revenue_accounts
    ADD CONSTRAINT revenue_accounts_pkey PRIMARY KEY (id);


--
-- Name: revolving_payments revolving_payments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.revolving_payments
    ADD CONSTRAINT revolving_payments_pkey PRIMARY KEY (id);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (version);


--
-- Name: stores stores_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stores
    ADD CONSTRAINT stores_pkey PRIMARY KEY (id);


--
-- Name: tags tags_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags
    ADD CONSTRAINT tags_pkey PRIMARY KEY (id);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: idx_on_recurring_entry_id_scheduled_date_df82a645e3; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_on_recurring_entry_id_scheduled_date_df82a645e3 ON public.recurring_entry_occurrences USING btree (recurring_entry_id, scheduled_date);


--
-- Name: index_asset_accounts_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_asset_accounts_on_user_id ON public.asset_accounts USING btree (user_id);


--
-- Name: index_budget_amounts_on_budget_id_and_effective_from; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_budget_amounts_on_budget_id_and_effective_from ON public.budget_amounts USING btree (budget_id, effective_from);


--
-- Name: index_budget_excluded_tags_on_budget_id_and_tag_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_budget_excluded_tags_on_budget_id_and_tag_id ON public.budget_excluded_tags USING btree (budget_id, tag_id);


--
-- Name: index_budget_excluded_tags_on_tag_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_budget_excluded_tags_on_tag_id ON public.budget_excluded_tags USING btree (tag_id);


--
-- Name: index_budgets_on_expense_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_budgets_on_expense_account_id ON public.budgets USING btree (expense_account_id);


--
-- Name: index_budgets_on_tag_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_budgets_on_tag_id ON public.budgets USING btree (tag_id);


--
-- Name: index_budgets_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_budgets_on_user_id ON public.budgets USING btree (user_id);


--
-- Name: index_credit_cards_on_bank_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_credit_cards_on_bank_account_id ON public.credit_cards USING btree (bank_account_id);


--
-- Name: index_credit_cards_on_liability_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_credit_cards_on_liability_account_id ON public.credit_cards USING btree (liability_account_id);


--
-- Name: index_credit_cards_on_payment_card_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_credit_cards_on_payment_card_id ON public.credit_cards USING btree (payment_card_id);


--
-- Name: index_credit_cards_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_credit_cards_on_user_id ON public.credit_cards USING btree (user_id);


--
-- Name: index_credits_on_journal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_credits_on_journal_id ON public.credits USING btree (journal_id);


--
-- Name: index_credits_on_pay_later_paid_journal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_credits_on_pay_later_paid_journal_id ON public.credits USING btree (pay_later_paid_journal_id);


--
-- Name: index_credits_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_credits_on_user_id ON public.credits USING btree (user_id);


--
-- Name: index_debit_tags_on_debit_id_and_tag_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_debit_tags_on_debit_id_and_tag_id ON public.debit_tags USING btree (debit_id, tag_id);


--
-- Name: index_debit_tags_on_tag_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_debit_tags_on_tag_id ON public.debit_tags USING btree (tag_id);


--
-- Name: index_debits_on_journal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_debits_on_journal_id ON public.debits USING btree (journal_id);


--
-- Name: index_debits_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_debits_on_user_id ON public.debits USING btree (user_id);


--
-- Name: index_direct_debit_journals_on_direct_debit_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_direct_debit_journals_on_direct_debit_id ON public.direct_debit_journals USING btree (direct_debit_id);


--
-- Name: index_direct_debit_journals_on_original_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_direct_debit_journals_on_original_id ON public.direct_debit_journals USING btree (original_id);


--
-- Name: index_direct_debit_journals_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_direct_debit_journals_on_user_id ON public.direct_debit_journals USING btree (user_id);


--
-- Name: index_equity_accounts_on_common_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_equity_accounts_on_common_name ON public.equity_accounts USING btree (name) WHERE (user_id IS NULL);


--
-- Name: index_equity_accounts_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_equity_accounts_on_user_id ON public.equity_accounts USING btree (user_id);


--
-- Name: index_expense_accounts_on_common_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_expense_accounts_on_common_name ON public.expense_accounts USING btree (COALESCE(parent_id, (0)::bigint), name) WHERE (user_id IS NULL);


--
-- Name: index_expense_accounts_on_own_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_expense_accounts_on_own_name ON public.expense_accounts USING btree (user_id, COALESCE(parent_id, (0)::bigint), name) WHERE (user_id IS NOT NULL);


--
-- Name: index_expense_accounts_on_parent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_expense_accounts_on_parent_id ON public.expense_accounts USING btree (parent_id);


--
-- Name: index_expense_accounts_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_expense_accounts_on_user_id ON public.expense_accounts USING btree (user_id);


--
-- Name: index_holidays_on_holiday; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_holidays_on_holiday ON public.holidays USING btree (holiday);


--
-- Name: index_holidays_on_holiday_type_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_holidays_on_holiday_type_id ON public.holidays USING btree (holiday_type_id);


--
-- Name: index_journals_on_store_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_journals_on_store_id ON public.journals USING btree (store_id);


--
-- Name: index_journals_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_journals_on_user_id ON public.journals USING btree (user_id);


--
-- Name: index_liability_accounts_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_liability_accounts_on_user_id ON public.liability_accounts USING btree (user_id);


--
-- Name: index_loan_payments_on_journal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_loan_payments_on_journal_id ON public.loan_payments USING btree (journal_id);


--
-- Name: index_loan_payments_on_loan_id_and_payment_month; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_loan_payments_on_loan_id_and_payment_month ON public.loan_payments USING btree (loan_id, payment_month);


--
-- Name: index_loan_payments_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loan_payments_on_user_id ON public.loan_payments USING btree (user_id);


--
-- Name: index_loan_terms_on_loan_id_and_start_month; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_loan_terms_on_loan_id_and_start_month ON public.loan_terms USING btree (loan_id, start_month);


--
-- Name: index_loans_on_bank_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loans_on_bank_account_id ON public.loans USING btree (bank_account_id);


--
-- Name: index_loans_on_interest_expense_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loans_on_interest_expense_account_id ON public.loans USING btree (interest_expense_account_id);


--
-- Name: index_loans_on_liability_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_loans_on_liability_account_id ON public.loans USING btree (liability_account_id);


--
-- Name: index_loans_on_opening_journal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_loans_on_opening_journal_id ON public.loans USING btree (opening_journal_id);


--
-- Name: index_loans_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_loans_on_user_id ON public.loans USING btree (user_id);


--
-- Name: index_pay_later_settings_on_liability_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_pay_later_settings_on_liability_account_id ON public.pay_later_settings USING btree (liability_account_id);


--
-- Name: index_pay_later_settings_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_pay_later_settings_on_user_id ON public.pay_later_settings USING btree (user_id);


--
-- Name: index_recurring_entries_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_recurring_entries_on_user_id ON public.recurring_entries USING btree (user_id);


--
-- Name: index_recurring_entry_occurrences_on_journal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_recurring_entry_occurrences_on_journal_id ON public.recurring_entry_occurrences USING btree (journal_id);


--
-- Name: index_revenue_accounts_on_common_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_revenue_accounts_on_common_name ON public.revenue_accounts USING btree (COALESCE(parent_id, (0)::bigint), name) WHERE (user_id IS NULL);


--
-- Name: index_revenue_accounts_on_own_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_revenue_accounts_on_own_name ON public.revenue_accounts USING btree (user_id, COALESCE(parent_id, (0)::bigint), name) WHERE (user_id IS NOT NULL);


--
-- Name: index_revenue_accounts_on_parent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_revenue_accounts_on_parent_id ON public.revenue_accounts USING btree (parent_id);


--
-- Name: index_revenue_accounts_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_revenue_accounts_on_user_id ON public.revenue_accounts USING btree (user_id);


--
-- Name: index_revolving_payments_on_journal_id; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_revolving_payments_on_journal_id ON public.revolving_payments USING btree (journal_id);


--
-- Name: index_revolving_payments_on_liability_account_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_revolving_payments_on_liability_account_id ON public.revolving_payments USING btree (liability_account_id);


--
-- Name: index_revolving_payments_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_revolving_payments_on_user_id ON public.revolving_payments USING btree (user_id);


--
-- Name: index_tags_on_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX index_tags_on_user_id ON public.tags USING btree (user_id);


--
-- Name: index_tags_on_user_id_and_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_tags_on_user_id_and_name ON public.tags USING btree (user_id, name);


--
-- Name: index_users_on_name; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX index_users_on_name ON public.users USING btree (name);


--
-- Name: credits credits_after_insert; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER credits_after_insert AFTER INSERT ON public.credits FOR EACH ROW EXECUTE FUNCTION public.credits_after_insert_fn();


--
-- Name: credits credits_before_insert; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER credits_before_insert BEFORE INSERT ON public.credits FOR EACH ROW EXECUTE FUNCTION public.credits_before_insert_fn();


--
-- Name: asset_accounts trigger_update_updated_at_of_asset_accounts; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_asset_accounts BEFORE UPDATE ON public.asset_accounts FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: budgets trigger_update_updated_at_of_budgets; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_budgets BEFORE UPDATE ON public.budgets FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: credits trigger_update_updated_at_of_credits; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_credits BEFORE UPDATE ON public.credits FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: debits trigger_update_updated_at_of_debits; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_debits BEFORE UPDATE ON public.debits FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: equity_accounts trigger_update_updated_at_of_equity_accounts; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_equity_accounts BEFORE UPDATE ON public.equity_accounts FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: expense_accounts trigger_update_updated_at_of_expense_accounts; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_expense_accounts BEFORE UPDATE ON public.expense_accounts FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: holiday_types trigger_update_updated_at_of_holiday_types; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_holiday_types BEFORE UPDATE ON public.holiday_types FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: holidays trigger_update_updated_at_of_holidays; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_holidays BEFORE UPDATE ON public.holidays FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: journals trigger_update_updated_at_of_journals; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_journals BEFORE UPDATE ON public.journals FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: liability_accounts trigger_update_updated_at_of_liability_accounts; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_liability_accounts BEFORE UPDATE ON public.liability_accounts FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: recurring_entries trigger_update_updated_at_of_recurring_entries; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_recurring_entries BEFORE UPDATE ON public.recurring_entries FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: revenue_accounts trigger_update_updated_at_of_revenue_accounts; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_revenue_accounts BEFORE UPDATE ON public.revenue_accounts FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: stores trigger_update_updated_at_of_stores; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_stores BEFORE UPDATE ON public.stores FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: tags trigger_update_updated_at_of_tags; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_tags BEFORE UPDATE ON public.tags FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: users trigger_update_updated_at_of_users; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trigger_update_updated_at_of_users BEFORE UPDATE ON public.users FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_with_current_timestamp();


--
-- Name: revolving_payments fk_rails_03aad62c53; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.revolving_payments
    ADD CONSTRAINT fk_rails_03aad62c53 FOREIGN KEY (liability_account_id) REFERENCES public.liability_accounts(id);


--
-- Name: loan_payments fk_rails_06689dcbdd; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_payments
    ADD CONSTRAINT fk_rails_06689dcbdd FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: credit_cards fk_rails_069bf994f3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_cards
    ADD CONSTRAINT fk_rails_069bf994f3 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: liability_accounts fk_rails_0999c965ca; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.liability_accounts
    ADD CONSTRAINT fk_rails_0999c965ca FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: loan_payments fk_rails_0c8b12ed98; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_payments
    ADD CONSTRAINT fk_rails_0c8b12ed98 FOREIGN KEY (journal_id) REFERENCES public.journals(id) ON DELETE CASCADE;


--
-- Name: budgets fk_rails_0d2829ef81; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budgets
    ADD CONSTRAINT fk_rails_0d2829ef81 FOREIGN KEY (expense_account_id) REFERENCES public.expense_accounts(id);


--
-- Name: revolving_payments fk_rails_1094dbf429; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.revolving_payments
    ADD CONSTRAINT fk_rails_1094dbf429 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: debit_tags fk_rails_15532e74e3; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debit_tags
    ADD CONSTRAINT fk_rails_15532e74e3 FOREIGN KEY (tag_id) REFERENCES public.tags(id) ON DELETE CASCADE;


--
-- Name: journals fk_rails_1f2015adde; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.journals
    ADD CONSTRAINT fk_rails_1f2015adde FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: loans fk_rails_20dac8cb36; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_20dac8cb36 FOREIGN KEY (opening_journal_id) REFERENCES public.journals(id);


--
-- Name: recurring_entry_occurrences fk_rails_230a6fb304; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recurring_entry_occurrences
    ADD CONSTRAINT fk_rails_230a6fb304 FOREIGN KEY (recurring_entry_id) REFERENCES public.recurring_entries(id) ON DELETE CASCADE;


--
-- Name: credit_cards fk_rails_26cf637174; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_cards
    ADD CONSTRAINT fk_rails_26cf637174 FOREIGN KEY (payment_card_id) REFERENCES public.liability_accounts(id);


--
-- Name: direct_debit_journals fk_rails_29f8d7e878; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direct_debit_journals
    ADD CONSTRAINT fk_rails_29f8d7e878 FOREIGN KEY (direct_debit_id) REFERENCES public.journals(id);


--
-- Name: credits fk_rails_30c4be9ef9; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credits
    ADD CONSTRAINT fk_rails_30c4be9ef9 FOREIGN KEY (pay_later_paid_journal_id) REFERENCES public.journals(id) ON DELETE SET NULL;


--
-- Name: debits fk_rails_410320ab9b; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debits
    ADD CONSTRAINT fk_rails_410320ab9b FOREIGN KEY (journal_id) REFERENCES public.journals(id);


--
-- Name: loans fk_rails_41e0f34fa2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_41e0f34fa2 FOREIGN KEY (interest_expense_account_id) REFERENCES public.expense_accounts(id);


--
-- Name: revenue_accounts fk_rails_42c8d73a52; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.revenue_accounts
    ADD CONSTRAINT fk_rails_42c8d73a52 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: budget_excluded_tags fk_rails_49d2c4c43c; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budget_excluded_tags
    ADD CONSTRAINT fk_rails_49d2c4c43c FOREIGN KEY (tag_id) REFERENCES public.tags(id) ON DELETE CASCADE;


--
-- Name: journals fk_rails_4cdc69e25e; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.journals
    ADD CONSTRAINT fk_rails_4cdc69e25e FOREIGN KEY (store_id) REFERENCES public.stores(id);


--
-- Name: loans fk_rails_55edb84327; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_55edb84327 FOREIGN KEY (liability_account_id) REFERENCES public.liability_accounts(id);


--
-- Name: loans fk_rails_602ce30ead; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_602ce30ead FOREIGN KEY (bank_account_id) REFERENCES public.asset_accounts(id);


--
-- Name: budget_amounts fk_rails_6e88d8c634; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budget_amounts
    ADD CONSTRAINT fk_rails_6e88d8c634 FOREIGN KEY (budget_id) REFERENCES public.budgets(id) ON DELETE CASCADE;


--
-- Name: credit_cards fk_rails_6ee196f565; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_cards
    ADD CONSTRAINT fk_rails_6ee196f565 FOREIGN KEY (liability_account_id) REFERENCES public.liability_accounts(id);


--
-- Name: equity_accounts fk_rails_7ac996d2ab; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.equity_accounts
    ADD CONSTRAINT fk_rails_7ac996d2ab FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: revolving_payments fk_rails_7ff42a2610; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.revolving_payments
    ADD CONSTRAINT fk_rails_7ff42a2610 FOREIGN KEY (journal_id) REFERENCES public.journals(id) ON DELETE CASCADE;


--
-- Name: recurring_entries fk_rails_83fbf3e277; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recurring_entries
    ADD CONSTRAINT fk_rails_83fbf3e277 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: revenue_accounts fk_rails_8bdcfe7a56; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.revenue_accounts
    ADD CONSTRAINT fk_rails_8bdcfe7a56 FOREIGN KEY (parent_id) REFERENCES public.revenue_accounts(id);


--
-- Name: budget_excluded_tags fk_rails_8c39cdf18d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budget_excluded_tags
    ADD CONSTRAINT fk_rails_8c39cdf18d FOREIGN KEY (budget_id) REFERENCES public.budgets(id) ON DELETE CASCADE;


--
-- Name: loan_payments fk_rails_8fdc6506ce; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_payments
    ADD CONSTRAINT fk_rails_8fdc6506ce FOREIGN KEY (loan_id) REFERENCES public.loans(id);


--
-- Name: credits fk_rails_9001739776; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credits
    ADD CONSTRAINT fk_rails_9001739776 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: loan_terms fk_rails_a9929d3195; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_terms
    ADD CONSTRAINT fk_rails_a9929d3195 FOREIGN KEY (loan_id) REFERENCES public.loans(id) ON DELETE CASCADE;


--
-- Name: direct_debit_journals fk_rails_b0186ae2fd; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direct_debit_journals
    ADD CONSTRAINT fk_rails_b0186ae2fd FOREIGN KEY (original_id) REFERENCES public.journals(id);


--
-- Name: credits fk_rails_b19f08971f; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credits
    ADD CONSTRAINT fk_rails_b19f08971f FOREIGN KEY (journal_id) REFERENCES public.journals(id);


--
-- Name: expense_accounts fk_rails_b22d405b10; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_accounts
    ADD CONSTRAINT fk_rails_b22d405b10 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: loans fk_rails_c15c911198; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT fk_rails_c15c911198 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: holidays fk_rails_c617b5318d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.holidays
    ADD CONSTRAINT fk_rails_c617b5318d FOREIGN KEY (holiday_type_id) REFERENCES public.holiday_types(id);


--
-- Name: expense_accounts fk_rails_c6921d9c71; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.expense_accounts
    ADD CONSTRAINT fk_rails_c6921d9c71 FOREIGN KEY (parent_id) REFERENCES public.expense_accounts(id);


--
-- Name: credit_cards fk_rails_ccaff89dd6; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.credit_cards
    ADD CONSTRAINT fk_rails_ccaff89dd6 FOREIGN KEY (bank_account_id) REFERENCES public.asset_accounts(id);


--
-- Name: pay_later_settings fk_rails_cef817f06d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pay_later_settings
    ADD CONSTRAINT fk_rails_cef817f06d FOREIGN KEY (liability_account_id) REFERENCES public.liability_accounts(id);


--
-- Name: debit_tags fk_rails_d32bead28a; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debit_tags
    ADD CONSTRAINT fk_rails_d32bead28a FOREIGN KEY (debit_id) REFERENCES public.debits(id) ON DELETE CASCADE;


--
-- Name: asset_accounts fk_rails_d5e7f3287d; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.asset_accounts
    ADD CONSTRAINT fk_rails_d5e7f3287d FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: debits fk_rails_e1ba88eebe; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.debits
    ADD CONSTRAINT fk_rails_e1ba88eebe FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: tags fk_rails_e689f6d0cc; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tags
    ADD CONSTRAINT fk_rails_e689f6d0cc FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: budgets fk_rails_e708f32fd8; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budgets
    ADD CONSTRAINT fk_rails_e708f32fd8 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: recurring_entry_occurrences fk_rails_eb4d853172; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.recurring_entry_occurrences
    ADD CONSTRAINT fk_rails_eb4d853172 FOREIGN KEY (journal_id) REFERENCES public.journals(id) ON DELETE CASCADE;


--
-- Name: pay_later_settings fk_rails_ede0c286b4; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pay_later_settings
    ADD CONSTRAINT fk_rails_ede0c286b4 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- Name: budgets fk_rails_f169ad23c2; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.budgets
    ADD CONSTRAINT fk_rails_f169ad23c2 FOREIGN KEY (tag_id) REFERENCES public.tags(id);


--
-- Name: direct_debit_journals fk_rails_f395144e79; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.direct_debit_journals
    ADD CONSTRAINT fk_rails_f395144e79 FOREIGN KEY (user_id) REFERENCES public.users(id);


--
-- PostgreSQL database dump complete
--

SET search_path TO "$user", public;

INSERT INTO "schema_migrations" (version) VALUES
('20261226150000'),
('20261226140000'),
('20261226130000'),
('20261226120000'),
('20261223120000'),
('20261222130000'),
('20261222120000'),
('20261217120000'),
('20261216140000'),
('20261216130000'),
('20261216120000'),
('20261211120000'),
('20261209140000'),
('20261209130000'),
('20261209120000'),
('20261208130000'),
('20261208121000'),
('20261208120000'),
('20261205000300'),
('20261205000200'),
('20261205000100'),
('20261202130000'),
('20261202120000'),
('20261128150000'),
('20261128140000'),
('20261128130000'),
('20261128120000'),
('20261127120000'),
('20261122124000'),
('20261122123000'),
('20261122122000'),
('20261122121000'),
('20261122120000'),
('20261121127000'),
('20261121126000'),
('20261121125000'),
('20261121124000'),
('20261121123000'),
('20261121122000'),
('20261121121000'),
('20261121120000'),
('20261120150000'),
('20261120142000'),
('20261120141000'),
('20261120140000'),
('20261120130000'),
('20261120120000'),
('20261029065000'),
('20261029064000'),
('20261029063000'),
('20261029062000'),
('20261029061000'),
('20261029060000'),
('20261028120000'),
('20261028090000'),
('20261027120000'),
('20260708223810'),
('20251226065757'),
('20251220053020'),
('20251220025518'),
('20251220025453'),
('20251220025037'),
('20251220025023'),
('20251220024035'),
('20251220024020'),
('20251220021750'),
('20251220021736'),
('20251220015651'),
('20251220015554'),
('20251220014440'),
('20251220014419'),
('20251220013210'),
('20251220013146'),
('20251220011411'),
('20251220011323'),
('20251219051931'),
('20251219051909'),
('20251219045735'),
('20251219045705'),
('20251219045644'),
('20251219045628'),
('20251219044754'),
('20251219044736'),
('20251219044709'),
('20251219044647'),
('20251219041458');

