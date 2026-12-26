# frozen_string_literal: true

module Loans
  # ローンの返済（M54）の、これからの予定の計算。DB は見ない。
  #
  # - 利息 = 残りの元金 × 年率 ÷ 12（円未満は切り捨て）
  # - 元利均等: 払う額 = 毎月の額（ボーナス月は加算額を足す）、元金 = 払う額 − 利息。
  #   毎月の額が空なら、その条件を使い始めるときの残りの元金・残りの回数・ボーナスの加算から計算する（円未満は切り捨て）
  # - 利息だけ: 払う額 = 利息
  # - 最後の回は、残りの元金を全部払う
  # - 固定金利の期間（rate_fixed_until まで）の後は、新しい条件が無ければ、同じ条件のままの見込み（estimated）にする
  # - ボーナス分の残高は分けない（2026-12-26、ユーザーの判断）。銀行の計算と少しずれるので、毎月の登録で明細の通りに直す
  class Schedule
    MONTHS_IN_YEAR = 12
    # 小数の誤差で 1 円少なくならないようにする
    ROUNDING = 1e-6
    # 最後の回の額が、その条件のふだんの額よりこの割合を超えて多ければ知らせる
    LARGE_FINAL_PAYMENT_RATIO = 1.1

    # @!attribute start_month [Date] 適用開始の月（1 日）
    # @!attribute monthly_amount [Integer, nil] nil は計算する
    # @!attribute rate_fixed_until [Date, nil] この金利で払う最後の月（1 日）。nil は決まっていない
    Term = Struct.new(:start_month, :annual_rate, :interest_only, :monthly_amount, :bonus_months, :bonus_amount,
                      :rate_fixed_until, keyword_init: true)
    Row = Struct.new(:payment_month, :principal, :interest, :payment, :balance_after, :bonus, :estimated, keyword_init: true)
    # 固定金利の期間の終わり。month: 最後の月、balance: そのあとの残りの元金、remaining_count: それまでの、まだ登録していない回の数
    FixedRateEnd = Struct.new(:month, :balance, :remaining_count, keyword_init: true)
    # monthly_amounts: 計算した（か、入れてある）毎月の額。{ 条件の start_month => 額 }
    # fixed_rate_end: 期間の後に見込みの回があるときだけ。無ければ nil
    Result = Struct.new(:rows, :interest_exceeds_payment, :large_final_payment, :monthly_amounts, :fixed_rate_end, keyword_init: true)

    # @param balance [Integer] 今の残りの元金
    # @param months [Array<Date>] まだ登録していない回の月（1 日）。早い順
    # @param terms [Array<Term>] 返済条件。start_month の順
    def initialize(balance:, months:, terms:)
      @balance = balance
      @months = months
      @terms = terms
    end

    # @return [Result]
    def call
      balance = @balance
      rows = []
      monthly_amounts = {}
      exceeds = false
      large_final = false
      fixed_rate_end = nil

      @months.each_with_index do |month, index|
        break if balance.zero?

        term = term_for(month)
        estimated = !term.rate_fixed_until.nil? && month > term.rate_fixed_until
        fixed_rate_end ||= FixedRateEnd.new(month: term.rate_fixed_until, balance: balance, remaining_count: index) if estimated
        interest = (balance * monthly_rate(term)).floor
        bonus = term.bonus_months.include?(month.month)
        regular = regular_payment(term, balance, interest, index, bonus, monthly_amounts)
        final = index == @months.size - 1

        if final || regular - interest >= balance
          principal = balance
          large_final = regular.zero? || balance + interest > regular * LARGE_FINAL_PAYMENT_RATIO if final
        else
          principal = [ regular - interest, 0 ].max
        end

        # 払う額が利息に足りない。元金は減らず、払う額は全部利息になる
        short = !term.interest_only && regular < interest
        exceeds ||= short || (!term.interest_only && !final && principal.zero?)
        interest = regular if short && !final

        balance -= principal
        next if principal.zero? && interest.zero?

        rows << Row.new(payment_month: month, principal: principal, interest: interest, payment: principal + interest,
                        balance_after: balance, bonus: bonus, estimated: estimated)
      end

      Result.new(rows: rows, interest_exceeds_payment: exceeds, large_final_payment: large_final, monthly_amounts: monthly_amounts,
                 fixed_rate_end: fixed_rate_end)
    end

    private

    # その月に使う条件。最初の条件より前の月は、最初の条件を使う
    def term_for(month)
      @terms.reverse_each.find { |term| term.start_month <= month } || @terms.first
    end

    def monthly_rate(term)
      term.annual_rate.to_r / 100 / MONTHS_IN_YEAR
    end

    def regular_payment(term, balance, interest, index, bonus, monthly_amounts)
      return interest if term.interest_only

      monthly = monthly_amounts[term.start_month] ||= term.monthly_amount || level_amount(term, balance, @months.drop(index))
      monthly + (bonus ? term.bonus_amount : 0)
    end

    # 元利均等の毎月の額。残りの元金 = 毎月の額 × Σv^k + ボーナスの加算 × Σv^k（ボーナス月だけ）。v = 1 ÷ (1 + 月の利率)
    def level_amount(term, balance, months)
      discount = 1.0 / (1 + monthly_rate(term).to_f)
      factor = 1.0
      total = 0.0
      bonus_total = 0.0

      months.each do |month|
        factor *= discount
        total += factor
        bonus_total += factor if term.bonus_months.include?(month.month)
      end

      [ ((balance - (term.bonus_amount * bonus_total)) / total + ROUNDING).floor, 0 ].max
    end
  end
end
