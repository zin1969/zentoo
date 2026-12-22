# frozen_string_literal: true

module Journals
  # 払った登録のある後払い（M52）のお買い物は、消したり直したりできない（先に払った登録の仕訳を消す）
  class PayLaterAlreadyPaidError < StandardError; end
end
