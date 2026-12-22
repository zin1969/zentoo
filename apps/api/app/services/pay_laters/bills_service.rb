# frozen_string_literal: true

module PayLaters
  # 請求書で払う後払い（M52）の請求。
  # 月ごとにまとめて請求するサービスは、同じ期日の分を 1 つの請求にまとめる。買うごとに請求するサービスは、お買い物 1 つが 1 つの請求。
  # 期日の 7 日前から「近い」（soon）、期日を過ぎたら「過ぎた」（overdue）
  class BillsService
    SOON_DAYS = 7
    PAID_LIMIT = 20

    def initialize(repository: Repository.new)
      @repository = repository
    end

    def call(user:, today: Date.current)
      bills = unpaid_bills(user, today)
      payments = @repository.payments(user_id: user.id, limit: PAID_LIMIT)
      paid_credits = @repository.credits(user_id: user.id, paid: true, payment_journal_ids: payments.map(&:journal_id))
                                .group_by(&:paid_journal_id)

      {
        today: today,
        unpaid_total: bills.sum { |bill| bill[:amount] },
        # 期日が近いもの・過ぎたものの合計（トップの知らせに使う）
        soon_total: bills.reject { |bill| bill[:status] == "later" }.sum { |bill| bill[:amount] },
        bills: bills,
        paid: payments.map { |payment| present_payment(payment, paid_credits.fetch(payment.journal_id, [])) }
      }
    end

    # まだ払っていない請求。期日・サービスの順
    #
    # @return [Array<Hash>]
    def unpaid_bills(user, today)
      @repository.credits(user_id: user.id)
                 .group_by { |credit| bill_key(credit) }
                 .map { |_key, credits| present_bill(credits, today) }
                 .sort_by { |bill| [ bill[:due_date], bill[:service][:id], bill[:credit_ids].first ] }
    end

    private

    def bill_key(credit)
      key = [ credit.service_id, credit.due_date ]
      credit.billing_type == "monthly" ? key : key + [ credit.credit_id ]
    end

    def present_bill(credits, today)
      first = credits.first
      {
        service: { id: first.service_id, name: first.service_name },
        billing_type: first.billing_type,
        due_date: first.due_date,
        amount: credits.sum(&:amount),
        status: status(first.due_date, today),
        # 払う登録に渡す、この請求の後払いの貸方の ID
        credit_ids: credits.map(&:credit_id),
        items: credits.map { |credit| present_item(credit) }
      }
    end

    def status(due_date, today)
      return "overdue" if due_date < today
      return "soon" if due_date <= today + SOON_DAYS

      "later"
    end

    def present_payment(payment, credits)
      first = credits.first
      {
        journal_id: payment.journal_id,
        payment_date: payment.payment_date,
        service: first && { id: first.service_id, name: first.service_name },
        due_date: credits.map(&:due_date).max,
        amount: credits.sum(&:amount),
        fee: payment.fee,
        late_fee: payment.late_fee,
        asset_account_name: payment.asset_account_name,
        items: credits.map { |credit| present_item(credit) }
      }
    end

    def present_item(credit)
      { journal_id: credit.journal_id, journal_date: credit.journal_date, store_name: credit.store_name, amount: credit.amount }
    end
  end
end
