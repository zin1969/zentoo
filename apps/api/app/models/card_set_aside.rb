class CardSetAside < ApplicationRecord
  # カードの取り分け（M23）。週（月曜〜日曜）にカードで使った額に備えて、預金口座に入れた預入（振替）の記録。
  # 仕訳を削除すると、DB の外部キー（ON DELETE CASCADE）で消える
  belongs_to :user
  belongs_to :journal
end
