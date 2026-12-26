class ExpenseAccount < ApplicationRecord
  # かんたん入力（M56）で科目を選ばなかった支出を入れる共通科目の名前
  UNCATEGORIZED_NAME = "未分類"

  # user_id が NULL の科目は全ユーザーが使える共通科目
  belongs_to :user, optional: true
  belongs_to :parent, class_name: "ExpenseAccount", optional: true

  scope :available_to, ->(user) { where(user_id: [ nil, user.id ]) }

  # 共通科目「未分類」。名前を変えたか消したときは nil
  def self.uncategorized
    find_by(user_id: nil, parent_id: nil, name: UNCATEGORIZED_NAME)
  end
end
