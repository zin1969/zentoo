CREATE OR REPLACE FUNCTION credits_after_insert_fn()
RETURNS trigger AS $$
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
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS credits_after_insert ON credits;

CREATE TRIGGER credits_after_insert
AFTER INSERT ON credits
FOR EACH ROW
EXECUTE FUNCTION credits_after_insert_fn();
