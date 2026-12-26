# frozen_string_literal: true

module Reports
  # 共通科目「未分類」に入っている、本人の支出の件数（仕訳の数）と合計（M56）
  class UncategorizedExpensesService
    def initialize(repository: UncategorizedExpenses.new)
      @repository = repository
    end

    # account_id は「未分類」の科目の ID。科目が見つからなければ nil（画面で科目を選んでもらう）
    # reminder_hidden は、本人がホームの案内を出さないようにしたか
    def call(user:)
      reminder_hidden = user.uncategorized_reminder_hidden
      account = ExpenseAccount.uncategorized
      return { account_id: nil, count: 0, total: 0, reminder_hidden: reminder_hidden } if account.nil?

      summary = @repository.summary(user_id: user.id, account_id: account.id)
      { account_id: account.id, count: summary.count, total: summary.total, reminder_hidden: reminder_hidden }
    end
  end
end
