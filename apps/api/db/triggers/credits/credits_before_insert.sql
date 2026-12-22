CREATE OR REPLACE FUNCTION credits_before_insert_fn()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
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

DROP TRIGGER IF EXISTS credits_before_insert ON credits;

CREATE TRIGGER credits_before_insert
BEFORE INSERT ON credits
FOR EACH ROW
EXECUTE FUNCTION credits_before_insert_fn();
