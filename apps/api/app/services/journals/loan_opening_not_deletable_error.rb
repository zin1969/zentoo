# frozen_string_literal: true

module Journals
  # ローン（M54）の開始残高の仕訳は、単独では消せない（額はローンの設定で直し、やめるならローンを消す）
  class LoanOpeningNotDeletableError < StandardError; end
end
