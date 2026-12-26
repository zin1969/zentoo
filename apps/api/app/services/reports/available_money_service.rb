# frozen_string_literal: true

module Reports
  # 次の給料日まで、本当に使えるお金（M41）。
  # 使えるお金 = すぐ使えるお金（現金・預金・電子マネー）− 未払いのカード − 期間の終わりまでの決まった支払い。
  # 未払いのカードからは、期間の後に引き落とされる分割の元金（M49）とリボの元金（M51）を除き、期間の中のリボの利息を足す。
  # 請求書の後払い（M52）の、期間の終わりまでに期日が来る未払いの請求も引く。
  # ローン（M55）は、期間の終わりまでの返済の予定（元金 + 利息）だけを引く。残りの元金は引かない。
  # すぐ使えるお金は、口座ごとに「残高 − 取り置き額（M47）」。残高が取り置き額を下回ったら、マイナスのまま引く。
  # 期間は今日から次の給料日の前日まで（給料日が分からなければ月末まで）。
  # 前の給料日から昨日までの使うペースと、そのペースで使えるお金が無くなる日も返す（M42）
  class AvailableMoneyService
    ELEMENT_ASSETS = 1
    ELEMENT_LIABILITIES = 2
    KIND_EXPENSE = 1
    KIND_INCOME = 2
    # すぐ払いに使える口座の種別。証券・投資・立替金・ポイントは入れない
    SPENDABLE_TYPES = %w[cash deposit e_money].freeze
    # ペースは、前の給料日から昨日までがこの日数に満たないと出さない（少ない日数だと外れやすい）
    PACE_MIN_DAYS = 3

    def initialize(
      balances: AccountBalances.new, occurrences: PendingRecurringOccurrences.new, spending: SpendingPace.new,
      installments: CardInstallments.new, revolvings: Revolvings::ScheduleService.new,
      pay_later_bills: PayLaters::BillsService.new, loans: Loans::OverviewService.new
    )
      @balances = balances
      @occurrences = occurrences
      @spending = spending
      @installments = installments
      @revolvings = revolvings
      @pay_later_bills = pay_later_bills
      @loans = loans
    end

    def call(user:, today: Date.current)
      spendable = user.asset_accounts.where(asset_type: SPENDABLE_TYPES).order(:id).to_a
      cards = user.credit_cards.includes(:liability_account).order(:id).map(&:liability_account).uniq
      entries = user.recurring_entries.to_a.index_by(&:id)

      payday = next_payday(user, entries, spendable, today)
      end_date = payday ? payday - 1 : today.end_of_month
      days = (end_date - today).to_i + 1

      # 先の日付で登録してある仕訳も入るよう、期間の終わりの日の時点で見る。
      # カードの引き落とし仕訳は預金と未払いのカードの両方を減らすので、二重には引かれない
      balances = @balances.list(user_id: user.id, as_of: end_date).index_by { |b| [ b.element_type, b.account_id ] }
      spendable_rows = spendable.map do |a|
        balance = balance_of(balances, ELEMENT_ASSETS, a.id)
        # available: 取り置きを除いた使える額（M47）。マイナスは取り置きに手を付けている
        {
          id: a.id, name: a.name, asset_type: a.asset_type,
          balance: balance, reserved: a.reserved_amount, available: balance - a.reserved_amount
        }
      end
      # 分割払い（M49）の、期間の終わりの日より後に引き落とされる元金は、未払いのカードから引かない。
      # balance: 未払いの全部、installments_later: そのうち期間の後の分割の元金、amount: 使えるお金から引く額
      later = @installments.later_principal_by_card(user_id: user.id, after: end_date)
      revolving = revolving_by_card(user, today, end_date)
      card_rows = cards.map do |a|
        balance = balance_of(balances, ELEMENT_LIABILITIES, a.id)
        installments_later = later.fetch(a.id, 0)
        # リボ払い（M51）: 期間の後に払う予定の元金は引かず、期間の中の予定の利息は足す（未払いのカードには入っていない）
        revolving_later = [ revolving.dig(a.id, :later_principal).to_i, [ balance - installments_later, 0 ].max ].min
        revolving_interest = revolving.dig(a.id, :interest).to_i
        {
          id: a.id, name: a.name, balance: balance, installments_later: installments_later,
          revolving_later: revolving_later, revolving_interest: revolving_interest,
          amount: balance - installments_later - revolving_later + revolving_interest
        }
      end
      recurring_rows = recurring_movements(user, entries, spendable, cards, today, end_date)

      spendable_total = spendable_rows.sum { |r| r[:available] }
      cards_total = card_rows.sum { |r| r[:amount] }
      recurring_total = recurring_rows.sum { |r| r[:withdrawal] - r[:deposit] }
      # 請求書の後払い（M52）: 期間の終わりまでに期日が来る、まだ払っていない請求（過ぎたものを含む）
      pay_later_rows = @pay_later_bills.unpaid_bills(user, today).select { |bill| bill[:due_date] <= end_date }.map do |bill|
        { service: bill[:service], due_date: bill[:due_date], amount: bill[:amount], status: bill[:status] }
      end
      pay_later_total = pay_later_rows.sum { |r| r[:amount] }
      loan_rows = loan_payments(user, today, end_date)
      loans_total = loan_rows.sum { |r| r[:amount] }
      available = spendable_total - cards_total - recurring_total - pay_later_total - loans_total

      {
        today: today,
        payday: payday,
        end_date: end_date,
        days: days,
        available: available,
        # 1 日あたり（円未満は切り捨て）。足りないときは nil
        per_day: available.negative? ? nil : available / days,
        # total は取り置きを除いた額（使えるお金の計算に使う）。balance_total・reserved_total は残高と取り置き額の合計（M47）
        spendable: {
          total: spendable_total,
          balance_total: spendable_rows.sum { |r| r[:balance] },
          reserved_total: spendable_rows.sum { |r| r[:reserved] },
          accounts: spendable_rows
        },
        # 取り置きに手を付けている口座と、その額（M47）
        reserve_shortfalls: spendable_rows.select { |r| r[:available].negative? }
                                          .map { |r| { id: r[:id], name: r[:name], amount: -r[:available] } },
        # total は使えるお金から引く額。installments_later_total は、期間の後に引き落とされる分割の元金（引かない）
        cards: {
          total: cards_total,
          installments_later_total: card_rows.sum { |r| r[:installments_later] },
          # 期間の後に払うリボの元金（引かない）と、期間の中のリボの予定の利息（足す）。M51
          revolving_later_total: card_rows.sum { |r| r[:revolving_later] },
          revolving_interest_total: card_rows.sum { |r| r[:revolving_interest] },
          accounts: card_rows
        },
        recurring: { total: recurring_total, items: recurring_rows },
        pay_later: { total: pay_later_total, items: pay_later_rows },
        loans: { total: loans_total, items: loan_rows },
        # 今日のふだんの支出（決まった収支から登録した仕訳は入れない。M46）
        today_spent: @spending.expenses_total(user_id: user.id, from: today, to: today),
        pace: pace(user, entries, spendable, today, end_date, available)
      }
    end

    private

    # 期間の終わりまでの、まだ登録していないローンの返済（M55）。返済日を過ぎて未登録の回も入れる（口座からはもう引かれているはず）
    def loan_payments(user, today, end_date)
      @loans.planned_payments(user: user, today: today)
            .select { |row| row[:payment_date] <= end_date }
            .sort_by { |row| [ row[:payment_date], row[:loan_id] ] }
            .map { |row| { loan_id: row[:loan_id], name: row[:name], date: row[:payment_date], amount: row[:payment], overdue: row[:overdue] } }
    end

    # リボの設定のあるカードごとの、期間の終わりの日より後に払う予定の元金と、期間の中の予定の利息（M51）。
    # 引き落とし日を過ぎて未登録の回は、期間の中（今日）に払うものとして扱う
    #
    # @return [Hash{Integer => Hash}] カードの ID ごとに { later_principal:, interest: }
    def revolving_by_card(user, today, end_date)
      user.credit_cards.includes(:liability_account).where.not(revolving_method: nil).to_h do |card|
        rows = @revolvings.card_schedule(user: user, card: card, today: today)[:schedule]
        inside, after = rows.partition { |row| row[:payment_date] <= end_date }

        [ card.liability_account_id, { later_principal: after.sum { |row| row[:principal] }, interest: inside.sum { |row| row[:interest] } } ]
      end
    end

    # 前の給料日から昨日までの、1 日あたりの支出と、そのペースで使えるお金が無くなる日（M42）。
    # 日数が足りないか、支出が無ければ nil
    def pace(user, entries, spendable, today, end_date, available)
      start_date = previous_payday(entries, spendable, today) || today.beginning_of_month
      days = (today - start_date).to_i
      return nil if days < PACE_MIN_DAYS

      spent = @spending.expenses_total(user_id: user.id, from: start_date, to: today - 1)
      return nil unless spent.positive?

      per_day = spent / days
      {
        start_date: start_date,
        days: days,
        spent: spent,
        per_day: per_day,
        # このペースで使うと、使えるお金が無くなる日。期間の終わりまで持つか、すでに足りなければ nil
        run_out_date: run_out_date(available, per_day, today, end_date)
      }
    end

    def run_out_date(available, per_day, today, end_date)
      return nil if available.negative? || per_day.zero?

      date = today + (available / per_day)
      date <= end_date ? date : nil
    end

    # 前の給料日: 決まった収支の「収入」で、すぐ使えるお金に入るものの、今日以前の最後の予定日。
    # 登録したかどうかは問わない。2 ヶ月前までに無ければ nil
    def previous_payday(entries, spendable, today)
      spendable_ids = spendable.map(&:id)
      income_ids = entries.values.select { |e| e.kind == KIND_INCOME && spendable_ids.include?(e.debit_account_id) }.map(&:id)

      @spending.last_scheduled_date(recurring_entry_ids: income_ids, from: today << 2, to: today)
    end

    def balance_of(balances, element_type, account_id)
      balances[[ element_type, account_id ]]&.balance.to_i
    end

    # 次の給料日: 決まった収支の「収入」で、すぐ使えるお金に入るもののうち、今日より後でまだ登録していない最初の回の日。
    # 決まった収支は毎月・毎週なので、来月末までに無ければ収入の設定が無いとみなす
    def next_payday(user, entries, spendable, today)
      spendable_ids = spendable.map(&:id)
      @occurrences.list(user_id: user.id, from: today + 1, to: today.next_month.end_of_month)
                  .find do |o|
                    entry = entries[o.recurring_entry_id]
                    entry.kind == KIND_INCOME && spendable_ids.include?(entry.debit_account_id)
                  end&.scheduled_date
    end

    # 今日から期間の終わりまでの、まだ登録していない決まった収支のうち、すぐ使えるお金を動かすもの。
    # 借方がすぐ使えるお金なら入金、貸方がすぐ使えるお金かカードなら出金。
    # すぐ使えるお金どうしの振替（預金 → 電子マネーのチャージなど）は差し引きゼロなので入れない
    def recurring_movements(user, entries, spendable, cards, today, end_date)
      spendable_ids = spendable.map(&:id)
      card_ids = cards.map(&:id)

      @occurrences.list(user_id: user.id, from: today, to: end_date).filter_map do |o|
        entry = entries[o.recurring_entry_id]
        deposit = entry.kind != KIND_EXPENSE && spendable_ids.include?(entry.debit_account_id) ? entry.amount : 0
        withdrawal = paid_from_spendable?(entry, spendable_ids, card_ids) ? entry.amount : 0
        next if deposit == withdrawal

        {
          recurring_entry_id: entry.id, name: entry.name, date: o.scheduled_date,
          deposit: deposit, withdrawal: withdrawal, card: entry.credit_element_type == ELEMENT_LIABILITIES
        }
      end
    end

    def paid_from_spendable?(entry, spendable_ids, card_ids)
      case entry.credit_element_type
      when ELEMENT_ASSETS then spendable_ids.include?(entry.credit_account_id)
      when ELEMENT_LIABILITIES then card_ids.include?(entry.credit_account_id)
      else false
      end
    end
  end
end
