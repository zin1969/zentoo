# frozen_string_literal: true

module Reports
  # 預金口座の通帳の行に、その口座から引き落とすリボ払いの予定（M51）とローンの返済の予定（M55）を差し込み、残高を積み上げ直す。
  # 通帳（M15）と残高不足の警告（M38）が使う。
  #
  # - 予定は、まだ登録していない回の見込み（元金 + 利息。リボは M50、ローンは M54 の予定の計算）。
  # - 引き落とし日を過ぎて、まだ登録していない回は、今日の日付で入れる（口座からはもう引かれているはず。2026-12-22、ユーザーの判断）。
  # - 期間の始まりより前（今日から期間の始まりの前日まで）の予定は、繰越に入れる。期間の終わりより後は入れない。
  # - 同じ日の中では、その日の仕訳・決まった収支の予定のあとに並べる
  class PlannedLedgerRows
    REVOLVING = "revolving"
    LOAN = "loan"
    ROW_TYPES = [ REVOLVING, LOAN ].freeze

    def initialize(revolvings: Revolvings::ScheduleService.new, loans: Loans::OverviewService.new)
      @revolvings = revolvings
      @loans = loans
    end

    # @param rows [Array<BankAccountLedger::Row>] 1 行目が繰越
    # @return [Array<BankAccountLedger::Row>]
    def merge(user:, asset_account_id:, rows:, from:, to:, today:)
      planned = revolving_rows(user, asset_account_id, today) + loan_rows(user, asset_account_id, today)
      return rows if planned.empty?

      carried_over, *movements = rows
      # 期間の終わりが今日より前（過去の通帳）なら、予定は入らない
      before = planned.select { |row| row.entry_date < from }
      inside = planned.select { |row| row.entry_date >= from && row.entry_date <= to }
      return rows if before.empty? && inside.empty?

      balance = carried_over.balance - before.sum(&:withdrawal)
      carried_over = carried_over.dup.tap { |row| row.balance = balance }

      merged = (movements.each_with_index.map { |row, i| [ row, 0, i ] } +
                inside.each_with_index.map { |row, i| [ row, 1, i ] })
               .sort_by { |row, kind, i| [ row.entry_date, kind, i ] }
               .map(&:first)

      [ carried_over ] + merged.map do |row|
        balance += row.deposit.to_i - row.withdrawal.to_i
        row.dup.tap { |copy| copy.balance = balance }
      end
    end

    private

    # この口座から引き落とすカード（リボの設定のあるもの）の、まだ登録していない回
    def revolving_rows(user, asset_account_id, today)
      cards = user.credit_cards.includes(:liability_account)
                  .where(bank_account_id: asset_account_id).where.not(revolving_method: nil)
                  .order(:liability_account_id)

      cards.flat_map do |card|
        @revolvings.card_schedule(user: user, card: card, today: today)[:schedule].map do |plan|
          BankAccountLedger::Row.new(
            row_type: REVOLVING,
            entry_date: [ plan[:payment_date], today ].max,
            card_account_id: card.liability_account_id,
            description: "#{card.liability_account.name}（リボの予定）",
            deposit: 0,
            withdrawal: plan[:payment],
            journal_ids: [],
            recurring_entry_id: nil,
            planned_date: plan[:payment_date],
            overdue: plan[:overdue]
          )
        end
      end
    end

    # この口座から返すローンの、まだ登録していない回。固定金利の期間の後の回は、金利が未定の見込み
    def loan_rows(user, asset_account_id, today)
      @loans.planned_payments(user: user, today: today, bank_account_id: asset_account_id).map do |plan|
        BankAccountLedger::Row.new(
          row_type: LOAN,
          entry_date: [ plan[:payment_date], today ].max,
          card_account_id: nil,
          description: "#{plan[:name]}（ローンの#{plan[:estimated] ? '見込み' : '予定'}）",
          deposit: 0,
          withdrawal: plan[:payment],
          journal_ids: [],
          recurring_entry_id: nil,
          loan_id: plan[:loan_id],
          planned_date: plan[:payment_date],
          overdue: plan[:overdue]
        )
      end
    end
  end
end
