# frozen_string_literal: true

module Reports
  # 週（月曜〜日曜）ごとのカードの使用額と、その週の分の取り分け（M23）
  class CardUsageService
    def initialize(repository: CardUsages.new)
      @repository = repository
    end

    # @param date [Date] 週の中の日付（その週の月曜から日曜を見る）
    def call(user:, date:)
      week_start = date.beginning_of_week(:monday)
      week_end = week_start + 6
      cards = @repository.list(user_id: user.id, from: week_start, to: week_end)
      usage_total = cards.sum(&:amount)
      set_asides = user_set_asides(user).where(week_start: week_start).includes(journal: %i[debits credits]).order(:id).to_a
      set_aside_total = set_asides.sum { |set_aside| set_aside_amount(set_aside) }

      # 前の週までの残り: 前の週までの使用額 − 前の週までの取り分け（取り分けすぎならマイナス）
      previous_usage = @repository.list(user_id: user.id, from: nil, to: week_start - 1).sum(&:amount)
      previous_set_aside = set_aside_sum(user_set_asides(user).where(week_start: ...week_start))

      {
        week_start: week_start,
        week_end: week_end,
        cards: cards.map { |card| { account_id: card.account_id, account_name: card.account_name, amount: card.amount } },
        usage_total: usage_total,
        set_asides: set_asides.map { |set_aside| present_set_aside(set_aside) },
        set_aside_total: set_aside_total,
        remaining: usage_total - set_aside_total,
        previous_remaining: previous_usage - previous_set_aside,
        defaults: defaults(user, cards)
      }
    end

    private

    def user_set_asides(user)
      CardSetAside.where(user_id: user.id)
    end

    # 取り分けの振替の金額（借方の入れる先の明細）
    def set_aside_amount(set_aside)
      set_aside.journal.debits.sum { |debit| debit.amount.to_i }
    end

    def set_aside_sum(scope)
      scope.joins(journal: :debits).pick(Arel.sql("COALESCE(SUM(debits.amount), 0)")).to_i
    end

    def present_set_aside(set_aside)
      journal = set_aside.journal

      {
        journal_id: journal.id,
        journal_date: journal.journal_dt,
        amount: set_aside_amount(set_aside),
        from_account_name: AssetAccount.find_by(id: journal.credits.first&.account_id)&.name,
        to_account_name: AssetAccount.find_by(id: journal.debits.first&.account_id)&.name
      }
    end

    # 取り分けの画面の初期値。前回の取り分けと同じ口座。はじめは、出す元が現金、入れる先はカードの引き落とし口座
    def defaults(user, cards)
      last = user_set_asides(user).includes(journal: %i[debits credits]).order(:id).last&.journal
      return { from_account_id: last.credits.first&.account_id, to_account_id: last.debits.first&.account_id } if last

      used_card = cards.max_by(&:amount)
      card_setting = user.credit_cards.find_by(liability_account_id: used_card&.account_id) || user.credit_cards.order(:id).first

      { from_account_id: user.asset_accounts.cash.order(:id).first&.id, to_account_id: card_setting&.bank_account_id }
    end
  end
end
