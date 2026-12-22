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
      settings = user.credit_cards.pluck(:liability_account_id, :bank_account_id, :payment_card_id)
      bank_of_card = settings.to_h { |card_id, bank_id, _| [ card_id, bank_id ] }
      payment_card_of = settings.to_h { |card_id, _, payment_card_id| [ card_id, payment_card_id ] }.compact

      {
        week_start: week_start,
        week_end: week_end,
        banks: banks(user, cards.reject { |card| payment_card_of[card.account_id] }, bank_of_card),
        paid_by_cards: paid_by_cards(cards, payment_card_of),
        total: cards.sum(&:amount)
      }
    end

    private

    # 引き落とし先がカードのカード（M53。キャリア決済など）は、払うカードごとにまとめる（払うカードの ID 順）。
    # 使用額は買った日に入る。払うカードには、請求された日に、払うカードの使用額として入る
    def paid_by_cards(cards, payment_card_of)
      names = cards.to_h { |card| [ card.account_id, card.account_name ] }
      by_card = cards.select { |card| payment_card_of[card.account_id] }.group_by { |card| payment_card_of[card.account_id] }

      by_card.sort_by { |payment_card_id, _| payment_card_id }.map do |payment_card_id, paid_cards|
        {
          payment_card_id: payment_card_id,
          payment_card_name: names[payment_card_id] || LiabilityAccount.find_by(id: payment_card_id)&.name,
          amount: paid_cards.sum(&:amount),
          cards: paid_cards.map { |card| { account_id: card.account_id, account_name: card.account_name, amount: card.amount } }
        }
      end
    end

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
