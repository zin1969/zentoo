# frozen_string_literal: true

module Journals
  # 仕訳の種類（M57）。仕訳に種類の列は無いので、明細と紐付けから見分ける。1 つの仕訳は、必ずどれか 1 つの種類になる。
  # 考え方は画面の「修正」の振り分け（apps/web/src/lib/journals/journals.ts の isEditableJournal など）と同じ。変えるときは両方を直す
  #
  # - shopping: お買い物（かんたん入力・立て替えも）
  # - income:   収入
  # - transfer: 振替（口座の間の移動・チャージ・立替金への振替・投資信託の購入）
  # - payment:  引き落とし・返済（カード・リボ・請求書の後払い・ローン）
  # - other:    その他（開始残高・株の売買・立て替えの精算）
  module JournalKind
    ALL = %w[shopping income transfer payment other].freeze

    # 上から順に見て、最初に合ったものにする。
    # 1. 引き落とし・返済: 自動の引き落とし仕訳か、払った登録・返済の紐付けがある（ローンの利息は費用なので、お買い物より先に見る）
    # 2. その他: 株数がある、元入金（3）を使う、貸方に立替金（種別 6）がある（精算）
    # 3. お買い物: 借方に費用（5）がある
    # 4. お買い物: 借方に立替金がある。ただし口座から立替金への 1 対 1 の移動は振替
    # 5. 収入: 貸方がすべて収益（4）
    # 6. 振替: 借方に口座（1）があり、貸方が口座かカード（2）
    CONDITION = <<~SQL
      CASE
        WHEN EXISTS (SELECT 1 FROM direct_debit_journals l WHERE l.direct_debit_id = journals.id)
          OR EXISTS (SELECT 1 FROM revolving_payments l WHERE l.journal_id = journals.id)
          OR EXISTS (SELECT 1 FROM loan_payments l WHERE l.journal_id = journals.id)
          OR EXISTS (SELECT 1 FROM credits l WHERE l.pay_later_paid_journal_id = journals.id)
        THEN 'payment'
        WHEN EXISTS (SELECT 1 FROM debits d WHERE d.journal_id = journals.id AND (d.shares IS NOT NULL OR d.element_type = 3))
          OR EXISTS (SELECT 1 FROM credits c WHERE c.journal_id = journals.id AND (c.shares IS NOT NULL OR c.element_type = 3))
          OR EXISTS (SELECT 1 FROM credits c JOIN asset_accounts a ON a.id = c.account_id
                      WHERE c.journal_id = journals.id AND c.element_type = 1 AND a.asset_type = 6)
        THEN 'other'
        WHEN EXISTS (SELECT 1 FROM debits d WHERE d.journal_id = journals.id AND d.element_type = 5)
        THEN 'shopping'
        WHEN EXISTS (SELECT 1 FROM debits d JOIN asset_accounts a ON a.id = d.account_id
                      WHERE d.journal_id = journals.id AND d.element_type = 1 AND a.asset_type = 6)
          AND NOT (
            (SELECT COUNT(*) FROM debits d WHERE d.journal_id = journals.id) = 1
            AND (SELECT COUNT(*) FROM credits c WHERE c.journal_id = journals.id) = 1
            AND EXISTS (SELECT 1 FROM credits c WHERE c.journal_id = journals.id AND c.element_type = 1)
          )
        THEN 'shopping'
        WHEN EXISTS (SELECT 1 FROM credits c WHERE c.journal_id = journals.id AND c.element_type = 4)
          AND NOT EXISTS (SELECT 1 FROM credits c WHERE c.journal_id = journals.id AND c.element_type <> 4)
        THEN 'income'
        WHEN EXISTS (SELECT 1 FROM debits d WHERE d.journal_id = journals.id AND d.element_type = 1)
          AND NOT EXISTS (SELECT 1 FROM credits c WHERE c.journal_id = journals.id AND c.element_type NOT IN (1, 2))
        THEN 'transfer'
        ELSE 'other'
      END = ?
    SQL
  end
end
