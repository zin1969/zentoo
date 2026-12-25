CREATE OR REPLACE FUNCTION delete_journal(journal_id INT, user_id INT)
RETURNS INT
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
