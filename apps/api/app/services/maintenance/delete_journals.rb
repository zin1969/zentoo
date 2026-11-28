# frozen_string_literal: true

module Maintenance
  # 本運用を始める前に、動作確認で登録したテストの仕訳をまとめて消す（M21。一度だけ使う）。
  # 消すのはユーザーの仕訳と、それに付いているもの（明細・明細のタグ・カードの引き落とし仕訳の紐付け）と、
  # 決まった収支の回の記録（飛ばした回も含む）。口座・カード・科目・タグ・予算・決まった収支の設定は残す。
  # rake タスク maintenance:delete_journals から呼ぶ
  class DeleteJournals
    Counts = Struct.new(:journals, :debits, :credits, :debit_tags, :direct_debit_journals, :recurring_entry_occurrences,
                        keyword_init: true)

    # @return [Counts] 消す（dry_run のときは消える）件数
    def call(user:, dry_run: true)
      ActiveRecord::Base.transaction do
        counts = count(user)
        delete!(user) unless dry_run
        counts
      end
    end

    private

    def scopes(user)
      journal_ids = Journal.where(user_id: user.id).select(:id)
      debit_ids = Debit.where(journal_id: journal_ids).select(:id)

      {
        journals: Journal.where(user_id: user.id),
        debits: Debit.where(journal_id: journal_ids),
        credits: Credit.where(journal_id: journal_ids),
        debit_tags: DebitTag.where(debit_id: debit_ids),
        direct_debit_journals: DirectDebitJournal.where(original_id: journal_ids)
                                                 .or(DirectDebitJournal.where(direct_debit_id: journal_ids)),
        recurring_entry_occurrences: RecurringEntryOccurrence.where(recurring_entry_id: user.recurring_entries.select(:id))
      }
    end

    def count(user)
      Counts.new(**scopes(user).transform_values(&:count))
    end

    # 外部キーの順に消す（引き落とし仕訳の紐付け・回の記録・明細のタグ → 明細 → 仕訳）
    def delete!(user)
      scope = scopes(user)

      %i[direct_debit_journals recurring_entry_occurrences debit_tags debits credits journals].each do |name|
        scope.fetch(name).delete_all
      end
    end
  end
end
