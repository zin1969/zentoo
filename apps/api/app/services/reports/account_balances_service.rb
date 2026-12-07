# frozen_string_literal: true

module Reports
  class AccountBalancesService
    def initialize(repository: AccountBalances.new)
      @repository = repository
    end

    def call(user_id:, as_of:)
      balances = @repository.list(user_id: user_id, as_of: as_of)
      asset_types = asset_types_of(balances)

      assets = present(balances, ElementType::ASSETS, asset_types)
      liabilities = present(balances, ElementType::LIABILITIES, {})
      total_assets = assets.sum { |account| account[:balance] }
      total_liabilities = liabilities.sum { |account| account[:balance] }

      {
        date: as_of,
        assets: assets,
        liabilities: liabilities,
        total_assets: total_assets,
        total_liabilities: total_liabilities,
        net_assets: total_assets - total_liabilities
      }
    end

    private

    # 画面で口座を種別（現金・預金・電子マネー・ポイントなど）ごとにまとめるため、資産の口座の種別を付ける。負債は nil
    def present(balances, element_type, asset_types)
      balances
        .select { |balance| balance.element_type == element_type }
        .map do |balance|
          {
            account_id: balance.account_id,
            account_name: balance.account_name,
            asset_type: asset_types[balance.account_id],
            balance: balance.balance
          }
        end
    end

    # @return [Hash{Integer => Integer}] 資産の口座の ID => 種別（AssetAccount.asset_types の値。口座の一覧の payment_method_type と同じ）
    def asset_types_of(balances)
      ids = balances.select { |balance| balance.element_type == ElementType::ASSETS }.map(&:account_id)

      AssetAccount.where(id: ids).pluck(:id, :asset_type).to_h { |id, type| [ id, AssetAccount.asset_types.fetch(type) ] }
    end
  end
end
