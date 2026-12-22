CREATE OR REPLACE FUNCTION set_journal_revolving(journal_id INT, revolving BOOLEAN, today DATE, user_id INT)
RETURNS INT
LANGUAGE plpgsql AS $$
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
