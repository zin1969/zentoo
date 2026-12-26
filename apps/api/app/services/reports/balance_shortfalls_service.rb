# frozen_string_literal: true

module Reports
  # 預金口座の残高が、引き落とし（などの予定）で足りなくなる日（M38）。
  # 通帳（get_bank_account_ledger）と同じく、登録してある仕訳と決まった収支の予定（M40）の日付順に残高を積み上げて、
  # 今日から「口座の最後の予定日」と「来月末」の遅いほうまでで、1 日の終わりの残高が最初にマイナスになる日を口座ごとに探す
  class BalanceShortfallsService
    def initialize(repository: BankAccountLedger.new, planned: PlannedLedgerRows.new)
      @repository = repository
      @planned = planned
    end

    def call(user:)
      today = Date.current
      shortfalls = user.asset_accounts.deposit.order(:id).filter_map { |account| shortfall_of(user, account, today) }

      { today: today, shortfalls: shortfalls.sort_by { |shortfall| [ shortfall[:date], shortfall[:account][:id] ] } }
    end

    private

    # 口座の不足。足りていれば nil
    def shortfall_of(user, account, today)
      last_date = @repository.last_entry_date(user_id: user.id, asset_account_id: account.id)
      to = [ today.next_month.end_of_month, last_date ].compact.max
      rows = @repository.list(user_id: user.id, asset_account_id: account.id, from: today, to: to, today: today)
      # リボの予定（M51）とローンの返済の予定（M55）も入れる。引き落とし日を過ぎて未登録の回は今日の出金
      rows = @planned.merge(user: user, asset_account_id: account.id, rows: rows, from: today, to: to, today: today)

      date, balance = first_negative_day(rows, today)
      return nil unless date

      {
        account: { id: account.id, name: account.name },
        date: date,
        # その日の終わりの残高（マイナス）と、足りない額
        balance: balance,
        shortfall: -balance,
        # その日の出金。カードの引き落としは、同じカードの分が 1 行にまとまっている
        withdrawals: rows.select { |row| row.row_type != "carried_over" && row.entry_date == date && row.withdrawal.positive? }
                         .map { |row| present_withdrawal(row) }
      }
    end

    # 1 日の終わりの残高が最初にマイナスになる日と、その残高。今日の動きが無くても、昨日までの残高がマイナスなら今日
    def first_negative_day(rows, today)
      carried_over = rows.find { |row| row.row_type == "carried_over" }&.balance.to_i
      day_ends = { today => carried_over }
      rows.reject { |row| row.row_type == "carried_over" }.each { |row| day_ends[row.entry_date] = row.balance }

      day_ends.sort.find { |_date, balance| balance.negative? }
    end

    def present_withdrawal(row)
      {
        # journal・card_payment・recurring（決まった収支の予定。M40）・revolving（リボの予定。M51）・loan（ローンの返済の予定。M55）
        row_type: row.row_type,
        description: row.description,
        amount: row.withdrawal,
        card_account_id: row.card_account_id
      }
    end
  end
end
