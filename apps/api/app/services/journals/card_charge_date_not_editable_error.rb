# frozen_string_literal: true

module Journals
  # 払うカードへの請求（M53。引き落とし先がカードのカードの引き落とし仕訳）の日付は変えない
  class CardChargeDateNotEditableError < StandardError; end
end
