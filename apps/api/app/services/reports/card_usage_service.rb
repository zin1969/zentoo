# frozen_string_literal: true

module Reports
  # 週（月曜〜日曜）ごとのカードの使用額と、その週の分の取り分け（M23）。
  # カードは引き落とし口座ごとにまとめ、取り分けは入れた預金口座ごとに数える
  class CardUsageService
    def initialize(repository: CardUsages.new)
      @repository = repository
    end

    # @param date [Date] 週の中の日付（その週の月曜から日曜を見る）
    def call(user:, date:)
      week_start = date.beginning_of_week(:monday)
      week_end = week_start + 6
      cards = @repository.list(user_id: user.id, from: week_start, to: week_end)
      previous_cards = @repository.list(user_id: user.id, from: nil, to: week_start - 1)
      set_asides = user_set_asides(user).where(week_start: week_start).includes(journal: %i[debits credits]).order(:id).to_a
      previous_set_asides = set_aside_sums_by_bank(user_set_asides(user).where(week_start: ...week_start))

      bank_of_card = user.credit_cards.pluck(:liability_account_id, :bank_account_id).to_h
      banks = banks(user, cards, previous_cards, set_asides, previous_set_asides, bank_of_card)

      usage_total = cards.sum(&:amount)
      set_aside_total = set_asides.sum { |set_aside| set_aside_amount(set_aside) }

      {
        week_start: week_start,
        week_end: week_end,
        banks: banks,
        cards: cards.map { |card| present_card(card, bank_of_card) },
        usage_total: usage_total,
        set_asides: set_asides.map { |set_aside| present_set_aside(set_aside) },
        set_aside_total: set_aside_total,
        remaining: usage_total - set_aside_total,
        # 前の週までの残り: 前の週までの使用額 − 前の週までの取り分け（取り分けすぎならマイナス）
        previous_remaining: banks.sum { |bank| bank[:previous_remaining] },
        defaults: defaults(user, banks)
      }
    end

    private

    def user_set_asides(user)
      CardSetAside.where(user_id: user.id)
    end

    # 引き落とし口座ごとに、カードの使用額と、その口座に入れた取り分けをまとめる。
    # 引き落とし設定の無いカードは、口座なし（account_id が nil）にまとめる。取り分けだけがある口座も出す
    def banks(user, cards, previous_cards, set_asides, previous_set_asides, bank_of_card)
      bank_ids = (cards.map { |card| bank_of_card[card.account_id] } +
                  set_asides.map { |set_aside| set_aside_bank_id(set_aside) } +
                  previous_set_asides.keys).uniq
      names = AssetAccount.where(user_id: user.id, id: bank_ids.compact).pluck(:id, :name).to_h

      bank_ids.sort_by { |id| id || Float::INFINITY }.map do |bank_id|
        bank_cards = cards.select { |card| bank_of_card[card.account_id] == bank_id }
        usage = bank_cards.sum(&:amount)
        set_aside = set_asides.select { |s| set_aside_bank_id(s) == bank_id }.sum { |s| set_aside_amount(s) }
        previous_usage = previous_cards.select { |card| bank_of_card[card.account_id] == bank_id }.sum(&:amount)

        {
          account_id: bank_id,
          account_name: bank_id ? names[bank_id] : nil,
          usage: usage,
          set_aside: set_aside,
          remaining: usage - set_aside,
          previous_remaining: previous_usage - previous_set_asides.fetch(bank_id, 0),
          cards: bank_cards.map { |card| present_card(card, bank_of_card) }
        }
      end
    end

    # 取り分けの振替の金額（借方の入れる先の明細）
    def set_aside_amount(set_aside)
      set_aside.journal.debits.sum { |debit| debit.amount.to_i }
    end

    # 取り分けを入れた預金口座（振替の借方）
    def set_aside_bank_id(set_aside)
      set_aside.journal.debits.first&.account_id
    end

    # { 入れた預金口座の ID => 取り分けの合計 }
    def set_aside_sums_by_bank(scope)
      scope.joins(journal: :debits).group("debits.account_id")
           .pluck(Arel.sql("debits.account_id"), Arel.sql("COALESCE(SUM(debits.amount), 0)"))
           .to_h { |id, amount| [ id, amount.to_i ] }
    end

    def present_card(card, bank_of_card)
      { account_id: card.account_id, account_name: card.account_name, amount: card.amount,
        bank_account_id: bank_of_card[card.account_id] }
    end

    def present_set_aside(set_aside)
      journal = set_aside.journal

      {
        journal_id: journal.id,
        journal_date: journal.journal_dt,
        amount: set_aside_amount(set_aside),
        from_account_name: AssetAccount.find_by(id: journal.credits.first&.account_id)&.name,
        to_account_id: set_aside_bank_id(set_aside),
        to_account_name: AssetAccount.find_by(id: set_aside_bank_id(set_aside))&.name
      }
    end

    # 取り分けの画面の初期値。出す元は前回と同じ（はじめは現金）。
    # 入れる先は、まだ取り分けていない額がいちばん多い引き落とし口座。どこも残っていなければ前回と同じ口座
    def defaults(user, banks)
      last = user_set_asides(user).includes(journal: %i[debits credits]).order(:id).last&.journal
      from_account_id = last ? last.credits.first&.account_id : user.asset_accounts.cash.order(:id).first&.id

      bank = banks.select { |b| b[:account_id] && b[:remaining].positive? }.max_by { |b| b[:remaining] }
      to_account_id = bank&.dig(:account_id) || last&.debits&.first&.account_id ||
                      user.credit_cards.order(:id).first&.bank_account_id

      { from_account_id: from_account_id, to_account_id: to_account_id }
    end
  end
end
