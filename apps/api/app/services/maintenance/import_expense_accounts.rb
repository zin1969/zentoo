# frozen_string_literal: true

module Maintenance
  # 費用科目（共通科目）を、一覧のファイル（db/data/expense_accounts.yml）の形にそろえる（M21。本運用の前に一度使う）。
  # - 一覧の from にある今の科目は、名前を変えて（親を移して）使う。予算・決まった収支の付け替えが要らないように
  # - 一覧に無い科目を足す
  # - 一覧に無い今の科目は、使われていなければ消す。使われていれば残して知らせる
  # 何度実行しても同じ結果になる。rake タスク maintenance:import_expense_accounts から呼ぶ
  class ImportExpenseAccounts
    DEFAULT_PATH = Rails.root.join("db/data/expense_accounts.yml")

    Action = Struct.new(:kind, :message, keyword_init: true)

    # 一覧のファイルを読む。[{ name:, from:, children: [{ name:, from: }] }]
    def self.load_list(path = DEFAULT_PATH)
      YAML.safe_load_file(path).map do |node|
        {
          name: node.fetch("name"),
          from: node["from"],
          children: Array(node["children"]).map { |child| { name: child.fetch("name"), from: child["from"] } }
        }
      end
    end

    def initialize(list: self.class.load_list)
      @list = list
    end

    # dry_run のときは何も変えず、する予定のことだけを返す
    #
    # @return [Array<Action>] kind は :rename・:move・:create・:delete・:keep
    def call(dry_run: true)
      @actions = []
      @dry_run = dry_run
      @matched_ids = Set.new
      # 一覧にある子科目を移さなかった（仕訳で使われている）親。その親は消せない
      @kept_parent_ids = Set.new

      ExpenseAccount.transaction do
        @list.each do |node|
          parent = place(node, parent: nil)
          node[:children].each { |child| place(child, parent: parent) }
        end
        remove_leftovers
      end

      @actions
    end

    private

    def common
      ExpenseAccount.where(user_id: nil)
    end

    # 一覧の 1 科目を、今ある科目（同じ場所の同じ名前 → from の科目）に合わせるか、新しく作る。
    # parent は親の科目（ExpenseAccount）。dry_run で作る予定の親は保存しないので、名前（String）で渡る
    #
    # @return [ExpenseAccount, String] 合わせた（作った）科目。dry_run で作る予定なら名前
    def place(node, parent:)
      existing = find_at(parent, node[:name])
      existing ||= find_by_path(node[:from]) if node[:from]
      existing = nil if existing && @matched_ids.include?(existing.id)

      return create(node, parent) unless existing

      @matched_ids << existing.id
      rename_and_move(existing, node[:name], parent)
      existing
    end

    # 同じ場所（同じ親）にある同じ名前の科目。親がまだ無い（dry_run で作る予定）なら無い
    def find_at(parent, name)
      return common.find_by(parent_id: nil, name: name) if parent.nil?
      return nil unless parent.is_a?(ExpenseAccount)

      common.find_by(parent_id: parent.id, name: name)
    end

    # from の科目。トップレベルは「名前」、子科目は「親/子」
    def find_by_path(path)
      parent_name, name = path.include?("/") ? path.split("/", 2) : [ nil, path ]
      return common.find_by(parent_id: nil, name: name) unless parent_name

      parent = common.find_by(parent_id: nil, name: parent_name)
      parent && common.find_by(parent_id: parent.id, name: name)
    end

    def rename_and_move(account, name, parent)
      label = label_of(account)

      if move?(account, parent)
        # 仕訳で使われている科目の親を変えると、過去の集計の見え方が変わるので移さない（予算・決まった収支だけなら移す）
        if used_in_journals?(account)
          @kept_parent_ids << account.parent_id if account.parent_id
          note(:keep, "#{label}: 仕訳で使われているので、親を変えない（手で確認してください）")
        else
          note(:move, "#{label} → #{parent ? "親「#{name_of(parent)}」" : 'トップレベル'}")
          account.parent_id = parent.is_a?(ExpenseAccount) ? parent.id : nil
        end
      end

      if account.name != name
        note(:rename, "#{label} → #{name}")
        account.name = name
      end

      account.save! if account.changed? && !@dry_run
    end

    def move?(account, parent)
      return !account.parent_id.nil? if parent.nil?
      return true unless parent.is_a?(ExpenseAccount)

      account.parent_id != parent.id
    end

    def create(node, parent)
      note(:create, parent ? "#{name_of(parent)} / #{node[:name]}" : node[:name])
      return node[:name] if @dry_run

      account = ExpenseAccount.create!(user: nil, name: node[:name], parent: parent)
      @matched_ids << account.id
      account
    end

    # 一覧に無い今の科目。子科目から先に見る（一覧に無い子科目が残る親は消せない）
    def remove_leftovers
      leftovers = common.where.not(id: @matched_ids.to_a).order(Arel.sql("parent_id IS NULL"), :id).to_a
      used = Accounts::AccountUsage.used(element_type: ElementType::EXPENSES, ids: leftovers.map(&:id))
      removed = Set.new

      leftovers.each do |account|
        label = label_of(account)
        # 一覧にある子科目は、ほかの親へ移るので数えない
        remaining_children = common.where(parent_id: account.id).where.not(id: (removed | @matched_ids).to_a)

        if used.include?(account.id)
          note(:keep, "#{label}: 仕訳・予算・決まった収支のどれかで使われているので残す")
        elsif remaining_children.exists? || @kept_parent_ids.include?(account.id)
          note(:keep, "#{label}: 子科目が残るので残す")
        else
          note(:delete, label)
          removed << account.id
          account.destroy! unless @dry_run
        end
      end
    end

    def used_in_journals?(account)
      Accounts::AccountUsage.used_in_journals(element_type: ElementType::EXPENSES, ids: [ account.id ]).any?
    end

    # 変える前の「親 / 名前」
    def label_of(account)
      parent = account.parent_id_was && ExpenseAccount.find_by(id: account.parent_id_was)
      parent ? "#{parent.name} / #{account.name_was}" : account.name_was
    end

    def name_of(parent)
      parent.is_a?(ExpenseAccount) ? parent.name : parent
    end

    def note(kind, message)
      @actions << Action.new(kind: kind, message: message)
    end
  end
end
