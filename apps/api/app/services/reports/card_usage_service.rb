# frozen_string_literal: true

module Reports
  # 週（月曜〜日曜）ごとのカードの使用額（M24）。カードは引き落とし口座ごとにまとめる
  class CardUsageService
    def initialize(repository: CardUsages.new)
      @repository = repository
    end

    # @param date [Date] 週の中の日付（その週の月曜から日曜を見る）
    def call(user:, date:)
      week_start = date.beginning_of_week(:monday)
      week_end = week_start + 6
      cards = @repository.list(user_id: user.id, from: week_start, to: week_end)
      bank_of_card = user.credit_cards.pluck(:liability_account_id, :bank_account_id).to_h

      {
        week_start: week_start,
        week_end: week_end,
        banks: banks(user, cards, bank_of_card),
        total: cards.sum(&:amount)
      }
    end

    private

    # 引き落とし口座ごとに、カードと使用額の小計をまとめる（口座の ID 順）。
    # 引き落とし設定の無いカードは、口座なし（account_id が nil）にまとめて最後に出す
    def banks(user, cards, bank_of_card)
      bank_ids = cards.map { |card| bank_of_card[card.account_id] }.uniq
      names = AssetAccount.where(user_id: user.id, id: bank_ids.compact).pluck(:id, :name).to_h

      bank_ids.sort_by { |id| id || Float::INFINITY }.map do |bank_id|
        bank_cards = cards.select { |card| bank_of_card[card.account_id] == bank_id }

        {
          account_id: bank_id,
          account_name: bank_id ? names[bank_id] : nil,
          amount: bank_cards.sum(&:amount),
          cards: bank_cards.map { |card| { account_id: card.account_id, account_name: card.account_name, amount: card.amount } }
        }
      end
    end
  end
end
