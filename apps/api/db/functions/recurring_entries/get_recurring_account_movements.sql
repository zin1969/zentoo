CREATE OR REPLACE FUNCTION get_recurring_account_movements(
  user_id INT,
  asset_account_id INT,
  today DATE,
  to_date DATE
)
RETURNS TABLE (
  movement_date DATE,
  recurring_entry_id BIGINT,
  card_account_id BIGINT,
  description TEXT,
  deposit BIGINT,
  withdrawal BIGINT
)
LANGUAGE plpgsql AS $$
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
