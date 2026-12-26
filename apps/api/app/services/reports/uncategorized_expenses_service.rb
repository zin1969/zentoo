# frozen_string_literal: true

module Reports
  # 共通科目「未分類」に入っている、本人の支出の件数（仕訳の数）と合計（M56）
  class UncategorizedExpensesService
    def initialize(repository: UncategorizedExpenses.new)
      @repository = repository
    end

    # account_id は「未分類」の科目の ID。科目が見つからなければ nil（画面で科目を選んでもらう）
    def call(user:)
      account = ExpenseAccount.uncategorized
      return { account_id: nil, count: 0, total: 0 } if account.nil?

      summary = @repository.summary(user_id: user.id, account_id: account.id)
      { account_id: account.id, count: summary.count, total: summary.total }
    end
  end
end
