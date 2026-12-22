# frozen_string_literal: true

module Revolvings
  # カードのリボ払い（M50）の残高と、払い終わるまでの予定。
  #
  # - リボにした分（あとからリボ・開始残高）から、登録した毎月の引き落としの元金を古い分から引いたものが残高。
  # - 予定は、最後に登録した引き落としの翌月から、カードの支払日ごとに計算する（登録が無ければ、初めて引き落としに入る月から）。
  #   その回に入るのは、締め日・支払日で引き落とし日がその回以前になる分（前の締め日までにリボにした分）。
  # - 利息は 残高 × 年率 × 日数 ÷ 365（円未満は切り捨て）。日数は、前の引き落とし日（無ければリボにした日）から。
  # - 元金定額: 元金 = min(毎月の額, 残高)、払う額 = 元金 + 利息。
  #   元利定額: 払う額 = min(毎月の額, 残高 + 利息)、元金 = 払う額 − 利息。元金が 0 以下なら残高が減らない（never_decreases）。
  # - この先リボを増やさないとして、払い終わるまで計算する。カード会社の計算と少しずれるので、毎月の登録で明細の通りに直す
  class ScheduleService
    # 予定を計算する上限（50 年）
    MAX_MONTHS = 600
    DAYS_IN_YEAR = 365

    Row = Struct.new(:payment_date, :principal, :interest, :payment, :balance_after, :overdue, keyword_init: true)

    def initialize(repository: Repository.new)
      @repository = repository
    end

    def call(user:, today: Date.current)
      cards = user.credit_cards.includes(:liability_account).where.not(revolving_method: nil).order(:liability_account_id)

      {
        today: today,
        cards: cards.map { |card| card_schedule(user: user, card: card, today: today) }
      }
    end

    # 1 枚のカードの残高と予定。通帳・残高不足の警告・使えるお金（M51）も使う
    #
    # @param card [CreditCard] リボの設定のあるカード
    def card_schedule(user:, card:, today: Date.current)
      pieces = @repository.pieces(user_id: user.id, card: card)
      payments = @repository.payments(user_id: user.id, card_id: card.liability_account_id)
      rows, never_decreases = schedule(card, pieces, payments, today)
      balance = pieces.sum(&:amount) - payments.sum(&:principal)

      {
        card: { account_id: card.liability_account_id, account_name: card.liability_account.name },
        revolving_method: card.revolving_method,
        monthly_amount: card.revolving_monthly_amount,
        annual_rate: card.revolving_annual_rate.to_f,
        balance: balance,
        # 登録した毎月の引き落としの、元金と利息の合計
        paid_principal_total: payments.sum(&:principal),
        paid_interest_total: payments.sum(&:interest),
        last_payment_date: payments.last&.payment_date,
        next: rows.first&.to_h,
        # 今日までの日付で、まだ登録していない回の数
        overdue_count: rows.count(&:overdue),
        remaining_interest_total: rows.sum(&:interest),
        remaining_payment_total: rows.sum(&:payment),
        payment_count: rows.size,
        # 払い終わる日。残高が減らないときは null
        payoff_date: never_decreases ? nil : rows.last&.payment_date,
        never_decreases: never_decreases,
        schedule: rows.map(&:to_h)
      }
    end

    private

    # @return [Array(Array<Row>, Boolean)] 予定と、残高が減らないか
    def schedule(card, pieces, payments, today)
      remaining = outstanding_pieces(pieces, payments)
      return [ [], false ] if remaining.empty?

      last_paid = payments.last&.payment_date
      start_month = last_paid ? last_paid.next_month : remaining.map { |p| p[:eligible_date] }.min
      dates = @repository.payment_dates(payment_day: card.payment_day, from_month: start_month, months: MAX_MONTHS)
      rate = card.revolving_annual_rate.to_r / 100
      rows = []

      dates.each do |date|
        next if last_paid && date <= last_paid

        eligible = remaining.select { |p| p[:eligible_date] <= date }
        eligible_total = eligible.sum { |p| p[:amount] }
        next if eligible_total.zero?

        interest = eligible.sum { |p| p[:amount] * rate * (date - p[:start]).to_i / DAYS_IN_YEAR }.floor
        principal, payment = amounts(card, eligible_total, interest)

        # 元利定額で、利息が毎月の額以上。払う額は全部利息になり、残高が減らない
        if principal <= 0
          rows << row(date, 0, payment, payment, remaining, today)
          return [ rows, true ]
        end

        pay_off(eligible, principal)
        eligible.each { |p| p[:start] = date }
        remaining.reject! { |p| p[:amount].zero? }
        rows << row(date, principal, interest, payment, remaining, today)
        break if remaining.empty?
      end

      [ rows, remaining.any? ]
    end

    # 登録した引き落としの元金を、古い分から引いた残り。利息を数え始める日は、最後の引き落とし日（その前に入った分）かリボにした日
    def outstanding_pieces(pieces, payments)
      paid = payments.sum(&:principal)
      last_paid = payments.last&.payment_date

      pieces.filter_map do |piece|
        used = [ paid, piece.amount ].min
        paid -= used
        amount = piece.amount - used
        next if amount <= 0

        start = last_paid && piece.eligible_date <= last_paid ? [ last_paid, piece.journal_date ].max : piece.journal_date
        { amount: amount, eligible_date: piece.eligible_date, start: start }
      end
    end

    def amounts(card, eligible_total, interest)
      monthly = card.revolving_monthly_amount

      if card.principal_fixed?
        principal = [ monthly, eligible_total ].min
        [ principal, principal + interest ]
      else
        payment = [ monthly, eligible_total + interest ].min
        [ payment - interest, payment ]
      end
    end

    # 元金を、古い分から払う
    def pay_off(eligible, principal)
      eligible.each do |piece|
        used = [ principal, piece[:amount] ].min
        piece[:amount] -= used
        principal -= used
        break if principal.zero?
      end
    end

    def row(date, principal, interest, payment, remaining, today)
      Row.new(
        payment_date: date, principal: principal, interest: interest, payment: payment,
        balance_after: remaining.sum { |p| p[:amount] }, overdue: date <= today
      )
    end
  end
end
