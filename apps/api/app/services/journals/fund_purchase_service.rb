# frozen_string_literal: true

module Journals
  # 積立の登録（M22）。出す元（証券口座の預り金か預金口座）から、投資信託・年金の口座（ファンド）ごとに振替を作る。
  # どれかで失敗したら、全部を取り消す。登録したあとは 1 本ずつの振替として、仕訳一覧から修正・削除する
  class FundPurchaseService
    class FromAccountNotFound < StandardError; end
    class FundAccountNotFound < StandardError; end

    # 出す元にできる口座の種別
    FROM_ASSET_TYPES = %w[deposit securities].freeze
    DESCRIPTION_PREFIX = "積立 "

    def initialize(repository: TransferJournals.new)
      @repository = repository
    end

    # @param purchases [Array<Hash>] [{ account_id:, amount: }]
    # @return [Array<Integer>] 作った振替の journal_id（purchases の順）
    def create(user:, journal_date:, from_account_id:, purchases:)
      ActiveRecord::Base.transaction do
        from = user.asset_accounts.where(asset_type: FROM_ASSET_TYPES).find_by(id: from_account_id)
        raise FromAccountNotFound unless from

        funds = user.asset_accounts.investment_kind_fund.where(id: purchases.map { |p| p[:account_id] }).index_by(&:id)

        purchases.map do |purchase|
          fund = funds[purchase[:account_id]] || raise(FundAccountNotFound)

          @repository.create!(
            journal_date: journal_date, from_element_type: ElementType::ASSETS, from_account_id: from.id,
            to_account_id: fund.id, amount: purchase[:amount], description: "#{DESCRIPTION_PREFIX}#{fund.name}",
            user_id: user.id
          )
        end
      end
    end

    # 積立の画面の初期値。ファンドごとの前回の購入金額と日付、前回の出す元
    #
    # @return [Hash] { from_account_id:, funds: [{ account_id:, account_name:, last_amount:, last_date: }] }
    def latest(user:)
      funds = user.asset_accounts.investment_kind_fund.order(:id).to_a
      last = funds.to_h { |fund| [ fund.id, last_purchase(user, fund) ] }
      latest_journal = last.values.compact.max_by { |debit| [ debit.journal.journal_dt, debit.journal_id ] }&.journal

      {
        from_account_id: latest_journal&.credits&.first&.account_id,
        funds: funds.map do |fund|
          debit = last[fund.id]
          { account_id: fund.id, account_name: fund.name, last_amount: debit&.amount&.to_i, last_date: debit&.journal&.journal_dt }
        end
      }
    end

    private

    # 前回の購入: ファンドの口座に入れた振替の明細（開始残高は除く）。振替の明細は品目を持たない
    def last_purchase(user, fund)
      Debit.joins(:journal).includes(journal: :credits)
           .where(journals: { user_id: user.id })
           .where("debits.element_type = ?", ElementType::ASSETS)
           .where(account_id: fund.id, item_name: nil)
           .order("journals.journal_dt DESC, journals.id DESC")
           .first
    end
  end
end
