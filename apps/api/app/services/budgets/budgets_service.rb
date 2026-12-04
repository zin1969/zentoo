# frozen_string_literal: true

module Budgets
  # 予算の一覧・追加・変更・削除。予算はユーザーごと。
  # 額は履歴（budget_amounts）で持ち、額を変えると今の期間から新しい額になる（M26）
  class BudgetsService
    class NotFound < StandardError; end
    class ExpenseAccountNotFound < StandardError; end
    class TagNotFound < StandardError; end

    def initialize(repository: Reports::BudgetReports.new)
      @repository = repository
    end

    # 周期の順（週・月・年）、同じ周期は作った順に返す
    def list(user:)
      user.budgets.includes(:expense_account, :tag, :excluded_tags, :budget_amounts).order(:period_type, :id).to_a
    end

    # 他ユーザーの予算と存在しない予算は区別しない
    def find!(user:, id:)
      user.budgets.includes(:expense_account, :tag, :excluded_tags, :budget_amounts).find_by(id: id) || raise(NotFound)
    end

    # 開始日は、送られていなければ今日。どちらも期間の初日にそろえる
    def create!(user:, form:, today: Date.current)
      attributes = form.to_attributes

      Budget.transaction do
        check_targets!(user, attributes, form.excluded_tag_id_list)
        start_date = period_start(attributes[:period_type], form.start_date_value || today)
        budget = user.budgets.create!(attributes.merge(start_date: start_date))
        budget.budget_amounts.create!(form.amount_attributes.merge(effective_from: start_date))
        replace_excluded_tags!(budget, form.excluded_tag_id_list)
        budget
      end
    end

    # 周期を変えたときと「最初の期間から」のときは、額の履歴を 1 件にし直す（期間の区切りが変わるため）。
    # それ以外は、額が変わっていれば、今の期間（開始日が先ならその期間）から新しい額にする
    def update!(user:, id:, form:, today: Date.current)
      attributes = form.to_attributes

      Budget.transaction do
        budget = lock!(user, id)
        check_targets!(user, attributes, form.excluded_tag_id_list)
        period_changed = budget.period_type != attributes[:period_type]
        start_date = period_start(attributes[:period_type], form.start_date_value || budget.start_date)
        budget.update!(attributes.merge(start_date: start_date))

        if period_changed || form.apply_from_start?
          reset_amounts!(budget, form.amount_attributes)
        else
          change_amounts!(budget, form.amount_attributes, today)
        end

        replace_excluded_tags!(budget, form.excluded_tag_id_list)
        budget
      end
    end

    # 除くタグの指定と額の履歴も消える（DB の ON DELETE CASCADE）。仕訳は変わらない
    def destroy!(user:, id:)
      lock!(user, id).destroy!
    end

    private

    def period_start(period_type, date)
      @repository.period_start(period_type: period_type, date: date)
    end

    # 他ユーザーの予算と存在しない予算は区別しない。同時に変更・削除されないよう、行をロックする
    def lock!(user, id)
      user.budgets.lock.find_by(id: id) || raise(NotFound)
    end

    def reset_amounts!(budget, amounts)
      BudgetAmount.where(budget_id: budget.id).delete_all
      budget.budget_amounts.create!(amounts.merge(effective_from: budget.start_date))
    end

    # 今の期間から後の履歴は、新しい額で置き換える。前の期間と同じ額に戻したときは、履歴を増やさない
    def change_amounts!(budget, amounts, today)
      from = [ period_start(budget.period_type, today), budget.start_date ].max
      return if same_amounts?(budget, from, amounts)

      BudgetAmount.where(budget_id: budget.id).where(effective_from: from..).delete_all
      return if same_amounts?(budget, from, amounts)

      budget.budget_amounts.create!(amounts.merge(effective_from: from))
    end

    def same_amounts?(budget, date, amounts)
      budget.budget_amounts.reload
      current = budget.amount_on(date)
      current.present? && current.amount == amounts[:amount] && current.monthly_amounts == amounts[:monthly_amounts]
    end

    # 費用科目は共通科目か本人の科目、タグは本人のものだけ。他人のものと存在しないものは区別しない
    def check_targets!(user, attributes, excluded_tag_ids)
      if attributes[:expense_account_id] && !ExpenseAccount.available_to(user).exists?(id: attributes[:expense_account_id])
        raise ExpenseAccountNotFound
      end

      tag_ids = [ attributes[:tag_id], *excluded_tag_ids ].compact.uniq
      raise TagNotFound unless user.tags.where(id: tag_ids).count == tag_ids.size
    end

    # 関連の delete_all は（dependent が無いと）行を消さずに budget_id を NULL にしようとするので、行を直接消す
    def replace_excluded_tags!(budget, tag_ids)
      BudgetExcludedTag.where(budget_id: budget.id).delete_all
      tag_ids.each { |tag_id| budget.budget_excluded_tags.create!(tag_id: tag_id) }
    end
  end
end
