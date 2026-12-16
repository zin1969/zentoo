# frozen_string_literal: true

module Reports
  # 引き落としが残っている分割払い（M49）の一覧と、残りの元金・手数料の合計
  class CardInstallmentService
    def initialize(repository: CardInstallments.new)
      @repository = repository
    end

    def call(user:, today: Date.current)
      rows = @repository.unfinished(user_id: user.id, today: today)

      {
        today: today,
        remaining_principal_total: rows.sum(&:remaining_principal),
        remaining_fee_total: rows.sum(&:remaining_fee),
        items: rows.map do |r|
          {
            original_journal_id: r.original_journal_id,
            journal_date: r.journal_date,
            store_name: r.store_name,
            item_names: r.item_names,
            card: { account_id: r.card_id, account_name: r.card_name },
            installment_count: r.installment_count,
            principal: r.principal,
            fee: r.fee,
            paid_count: r.paid_count,
            remaining_count: r.installment_count - r.paid_count,
            remaining_principal: r.remaining_principal,
            remaining_fee: r.remaining_fee,
            next_payment_date: r.next_payment_date,
            last_payment_date: r.last_payment_date
          }
        end
      }
    end
  end
end
