# frozen_string_literal: true

module Accounts
  # 親子 2 階層の科目（費用科目・収益科目）の追加・変更・削除。
  # 科目は、全ユーザーが使う共通の科目（user_id IS NULL）と、そのユーザーだけの科目がある（M27）。
  # - 共通の科目を追加・変更・削除できるのは管理者だけ。管理者でなければ Forbidden
  # - 自分だけの科目の親にできるのは、親の無い共通の科目か、親の無い自分だけの科目。共通の科目の親は共通の科目だけ
  # - 共通か自分だけかは、管理者だけが変えられる（管理者の自分だけの科目を共通に、共通の科目を管理者の自分だけに）
  class TwoLevelAccountsService
    class NotFound < StandardError; end
    class Forbidden < StandardError; end
    class InUse < StandardError; end
    class HasChildren < StandardError; end
    class InvalidParent < StandardError; end
    class DuplicateName < StandardError; end
    # 共通の科目を自分だけにできない（他の人が使っている、他の人の子科目か共通の子科目がある）
    class UsedByOthers < StandardError; end

    Item = Struct.new(:account, :in_use, :has_children, keyword_init: true)

    # @param model [Class] ExpenseAccount か RevenueAccount
    # @param element_type [Integer] 仕訳で使われているかを調べるときの要素種別
    def initialize(model:, element_type:)
      @model = model
      @element_type = element_type
    end

    # 共通の科目と、本人の科目。子科目があるかは、他のユーザーの科目も含めて見る（削除できないため）
    #
    # @return [Array<Item>]
    def list(user:)
      accounts = available(user).order(:id).to_a
      used = in_use_ids(accounts.map(&:id))
      parent_ids = @model.where(parent_id: accounts.map(&:id)).distinct.pluck(:parent_id).to_set

      accounts.map do |account|
        Item.new(account: account, in_use: used.include?(account.id), has_children: parent_ids.include?(account.id))
      end
    end

    # @param common [Boolean] true なら共通の科目（管理者だけ）、false なら本人だけの科目
    def create!(user:, name:, parent_id:, common: false)
      raise Forbidden if common && !user.admin?

      @model.transaction do
        owner = common ? nil : user
        parent = find_parent!(user, parent_id, owner: owner)
        check_name!(user, name, parent_id: parent&.id, owner: owner)

        @model.create!(user: owner, name: name, parent: parent)
      end
    end

    # 名前はいつでも変えられる。親は、使われていない、子科目の無い科目だけ付け替えられる。
    # common を送ると、共通か自分だけかを切り替える（管理者だけ。nil なら変えない）
    def update!(user:, id:, name:, parent_id:, common: nil)
      @model.transaction do
        account = find_editable!(user, id)
        owner = owner_after(user, account, common)
        parent = find_parent!(user, parent_id, owner: owner, except: account)
        check_name!(user, name, parent_id: parent&.id, owner: owner, except: account)

        if account.parent_id != parent&.id
          raise InUse if in_use_ids([ account.id ]).include?(account.id)
          # 親を持つと 3 階層になってしまう
          raise HasChildren if parent && children?(account)
        end

        account.update!(name: name, parent: parent, user: owner)
        account
      end
    end

    def destroy!(user:, id:)
      @model.transaction do
        account = find_editable!(user, id)
        raise InUse if in_use_ids([ account.id ]).include?(account.id)
        raise HasChildren if children?(account)

        account.destroy!
      end
    end

    private

    def available(user)
      @model.available_to(user)
    end

    # 変更のあとの持ち主（共通なら nil）。切り替えは管理者だけ。
    # 共通の科目を自分だけにするのは、他の人が使っておらず、子科目が全部その人の科目のときだけ
    # （他の人の仕訳から科目が見えなくなり、共通の科目の親が自分だけの科目になってしまうため）
    def owner_after(user, account, common)
      return account.user if common.nil? || common == account.user_id.nil?
      raise Forbidden unless user.admin?
      return nil if common

      used = AccountUsage.used_by_others(element_type: @element_type, ids: [ account.id ], except_user_id: user.id)
      others_children = @model.where(parent_id: account.id).where("user_id IS NULL OR user_id <> ?", user.id).exists?
      raise UsedByOthers if used.any? || others_children

      user
    end

    # 他ユーザーの科目と存在しない科目は区別しない。共通の科目は管理者だけが変えられる。
    # 同時に変更・削除されないよう、行をロックする
    def find_editable!(user, id)
      account = available(user).lock.find_by(id: id) || raise(NotFound)
      raise Forbidden if account.user_id.nil? && !user.admin?

      account
    end

    # 親にできるのは、親の無い科目（自分自身は除く）。共通の科目の親は共通の科目だけ。
    # 自分だけの科目の親は、共通の科目か、本人の科目
    def find_parent!(user, parent_id, owner:, except: nil)
      return nil if parent_id.nil?

      candidates = owner.nil? ? @model.where(user_id: nil) : available(user)
      parent = candidates.find_by(id: parent_id, parent_id: nil)
      raise InvalidParent if parent.nil? || parent.id == except&.id

      parent
    end

    # 同じ親の中で、同じ名前の科目は作らない。
    # 自分だけの科目は、本人に見える科目（共通 + 本人）の中で比べる。
    # 共通の科目は全員に見えるので、誰かの自分だけの科目とも比べる
    def check_name!(user, name, parent_id:, owner:, except: nil)
      scope = owner.nil? ? @model.all : available(user)
      duplicate = scope.where(name: name, parent_id: parent_id).where.not(id: except&.id).exists?
      raise DuplicateName if duplicate
    end

    # 他のユーザーの自分だけの子科目も数える（共通の親の下に作れるため）
    def children?(account)
      @model.exists?(parent_id: account.id)
    end

    # 共通の科目は全ユーザーの仕訳を見る（自分だけの科目は本人しか使えないので、同じ調べ方でよい）
    def in_use_ids(ids)
      AccountUsage.used(element_type: @element_type, ids: ids)
    end
  end
end
