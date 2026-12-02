# frozen_string_literal: true

module Journals
  # カードの取り分けの登録（M23）。預入の振替（出す元 → 預金口座）を作り、どの週の分かを記録する。
  # 振替のエラーは TransferJournals の例外のまま送出する（コントローラーがエラーコードにする）
  class CardSetAsideService
    class ToAccountNotFound < StandardError; end

    def initialize(repository: TransferJournals.new)
      @repository = repository
    end

    # @return [Integer] 振替の journal_id
    def create(user:, week_start:, journal_date:, from_account_id:, to_account_id:, amount:)
      ActiveRecord::Base.transaction do
        # 入れる先は本人の預金口座だけ（カードの引き落としに備えるため）
        raise ToAccountNotFound unless user.asset_accounts.deposit.exists?(id: to_account_id)

        journal_id = @repository.create!(
          journal_date: journal_date, from_element_type: ElementType::ASSETS, from_account_id: from_account_id,
          to_account_id: to_account_id, amount: amount, description: description(week_start), user_id: user.id
        )
        CardSetAside.create!(user: user, journal_id: journal_id, week_start: week_start)

        journal_id
      end
    end

    private

    # 摘要は通帳に出るので、どの週の分かが分かるようにする
    def description(week_start)
      "カードの取り分け #{week_start.month}/#{week_start.day}〜#{(week_start + 6).month}/#{(week_start + 6).day}"
    end
  end
end
