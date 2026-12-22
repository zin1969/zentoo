# frozen_string_literal: true

module Accounts
  # クレジットカードの追加・変更・削除。
  # カードは負債科目（liability_accounts）と引き落とし設定（credit_cards）の組で、いつも一緒に扱う
  class CreditCardsService
    class NotFound < StandardError; end
    class InUse < StandardError; end
    class DuplicateName < StandardError; end
    class BankAccountNotFound < StandardError; end
    class RevolvingInUse < StandardError; end
    class PaymentCardNotFound < StandardError; end
    class PaymentCardInUse < StandardError; end

    Card = Struct.new(:account, :setting, :in_use, keyword_init: true)

    # 引き落とし設定の無いカードも返す（設定を登録し直せるように）
    #
    # @return [Array<Card>]
    def list(user:)
      accounts = cards_of(user).order(:id).to_a
      settings = user.credit_cards.includes(:bank_account, :payment_card).where(liability_account_id: accounts.map(&:id))
                     .index_by(&:liability_account_id)
      used = in_use_ids(user, accounts.map(&:id))

      accounts.map do |account|
        Card.new(account: account, setting: settings[account.id], in_use: used.include?(account.id))
      end
    end

    # @param revolving [Hash, nil, :keep] リボ払いの設定（M50）。nil は設定なし、:keep は変えない
    # @param payment_card_id [Integer, nil] 引き落とし先のカード（M53）。bank_account_id とどちらか 1 つ
    def create!(user:, name:, cutoff_day:, payment_day:, bank_account_id:, payment_card_id: nil, revolving: nil)
      LiabilityAccount.transaction do
        check_name!(user, name)
        destination = find_destination!(user, bank_account_id, payment_card_id, nil)

        account = user.liability_accounts.create!(name: name, liability_type: :credit_card)
        user.credit_cards.create!(
          liability_account: account, cutoff_day: cutoff_day, payment_day: payment_day, **destination,
          **revolving_attributes(revolving == :keep ? nil : revolving)
        )
        account
      end
    end

    # 使っているカードも、名前と設定は変えられる。登録済みの引き落とし仕訳は変えない（これから登録する分から使う）
    # リボの設定を外せるのは、リボにしたカード払い（リボの開始残高も）が無いときだけ
    def update!(user:, id:, name:, cutoff_day:, payment_day:, bank_account_id:, payment_card_id: nil, revolving: :keep)
      LiabilityAccount.transaction do
        account = find!(user, id)
        check_name!(user, name, except: account)
        destination = find_destination!(user, bank_account_id, payment_card_id, account)

        account.update!(name: name)
        setting = user.credit_cards.find_or_initialize_by(liability_account: account)
        attributes = { cutoff_day: cutoff_day, payment_day: payment_day, **destination }
        # 引き落とし先をカードにするなら、リボの設定は外す（リボにしたカード払いがあれば外せない）
        revolving = nil if destination[:payment_card] && (revolving == :keep ? setting.revolving_method : revolving)
        unless revolving == :keep
          raise RevolvingInUse if revolving.nil? && revolving_used?(user, account)

          attributes.merge!(revolving_attributes(revolving))
        end
        setting.update!(attributes)
        account
      end
    end

    def destroy!(user:, id:)
      LiabilityAccount.transaction do
        account = find!(user, id)
        raise InUse if in_use_ids(user, [ account.id ]).include?(account.id)
        # ほかのカードの引き落とし先になっているカード（M53）も消さない
        raise InUse if user.credit_cards.where(payment_card_id: account.id).exists?

        user.credit_cards.where(liability_account: account).delete_all
        account.destroy!
      end
    end

    private

    def cards_of(user)
      user.liability_accounts.credit_card
    end

    # 他ユーザーのカードと存在しないカードは区別しない。同時に変更・削除されないよう、行をロックする
    def find!(user, id)
      cards_of(user).lock.find_by(id: id) || raise(NotFound)
    end

    # 名前は、本人の負債科目の中で重ならないようにする
    def check_name!(user, name, except: nil)
      raise DuplicateName if user.liability_accounts.where(name: name).where.not(id: except&.id).exists?
    end

    # 引き落とし先。預金口座なら { bank_account:, payment_card: nil }、カードなら { bank_account: nil, payment_card: }
    def find_destination!(user, bank_account_id, payment_card_id, account)
      if payment_card_id.nil?
        bank_account = user.asset_accounts.deposit.find_by(id: bank_account_id) || raise(BankAccountNotFound)
        return { bank_account: bank_account, payment_card: nil }
      end

      { bank_account: nil, payment_card: find_payment_card!(user, payment_card_id, account) }
    end

    # 引き落とし先のカード（M53）は、本人のカードで、自分の引き落とし先が預金口座のもの（カード → カード → 口座 の 1 段まで）。
    # ほかのカードの引き落とし先になっているカードは、引き落とし先をカードにできない
    def find_payment_card!(user, payment_card_id, account)
      raise PaymentCardInUse if account && user.credit_cards.where(payment_card_id: account.id).exists?

      card = cards_of(user).find_by(id: payment_card_id)
      raise PaymentCardNotFound if card.nil? || card.id == account&.id
      raise PaymentCardNotFound unless user.credit_cards.where(liability_account_id: card.id)
                                           .where.not(bank_account_id: nil).lock.exists?

      card
    end

    def revolving_attributes(revolving)
      revolving || { revolving_method: nil, revolving_monthly_amount: nil, revolving_annual_rate: nil }
    end

    def revolving_used?(user, account)
      Credit.where(user_id: user.id, account_id: account.id, revolving: true)
            .where("credits.element_type = ?", ElementType::LIABILITIES).exists?
    end

    def in_use_ids(user, ids)
      AccountUsage.used(element_type: ElementType::LIABILITIES, ids: ids, user_id: user.id)
    end
  end
end
