CREATE OR REPLACE FUNCTION get_fee_expense_account_id(user_id INT)
RETURNS BIGINT
LANGUAGE plpgsql AS $$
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
