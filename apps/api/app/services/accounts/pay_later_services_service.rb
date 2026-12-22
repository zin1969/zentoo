# frozen_string_literal: true

module Accounts
  # 請求書で払う後払いのサービス（M52）の追加・変更・削除。
  # サービスは負債科目（liability_type = 後払い）と請求の仕方（pay_later_settings）の組で、いつも一緒に扱う
  class PayLaterServicesService
    class NotFound < StandardError; end
    class InUse < StandardError; end
    class DuplicateName < StandardError; end

    Service = Struct.new(:account, :setting, :in_use, keyword_init: true)

    # @return [Array<Service>]
    def list(user:)
      accounts = services_of(user).order(:id).to_a
      settings = user.pay_later_settings.where(liability_account_id: accounts.map(&:id)).index_by(&:liability_account_id)
      used = AccountUsage.used(element_type: ElementType::LIABILITIES, ids: accounts.map(&:id), user_id: user.id)

      accounts.map do |account|
        Service.new(account: account, setting: settings[account.id], in_use: used.include?(account.id))
      end
    end

    def create!(user:, name:, setting:)
      LiabilityAccount.transaction do
        check_name!(user, name)

        account = user.liability_accounts.create!(name: name, liability_type: :pay_later)
        user.pay_later_settings.create!(liability_account: account, **setting)
        account
      end
    end

    # 使っているサービスも、名前と請求の仕方は変えられる。登録済みの期日は変えない（これから登録する分から使う）
    def update!(user:, id:, name:, setting:)
      LiabilityAccount.transaction do
        account = find!(user, id)
        check_name!(user, name, except: account)

        account.update!(name: name)
        user.pay_later_settings.find_or_initialize_by(liability_account: account).update!(setting)
        account
      end
    end

    def destroy!(user:, id:)
      LiabilityAccount.transaction do
        account = find!(user, id)
        raise InUse if AccountUsage.used(element_type: ElementType::LIABILITIES, ids: [ account.id ], user_id: user.id)
                                   .include?(account.id)

        user.pay_later_settings.where(liability_account: account).delete_all
        account.destroy!
      end
    end

    private

    def services_of(user)
      user.liability_accounts.pay_later
    end

    # 他ユーザーのサービスと存在しないサービスは区別しない。同時に変更・削除されないよう、行をロックする
    def find!(user, id)
      services_of(user).lock.find_by(id: id) || raise(NotFound)
    end

    # 名前は、本人の負債科目の中で重ならないようにする
    def check_name!(user, name, except: nil)
      raise DuplicateName if user.liability_accounts.where(name: name).where.not(id: except&.id).exists?
    end
  end
end
