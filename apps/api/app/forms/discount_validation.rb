# frozen_string_literal: true

# お買い物登録で入れた値引き（円か %、その数）の確かめ（M37）。明細ごとの値引きと、小計からの値引きで使う
module DiscountValidation
  UNITS = %w[yen percent].freeze
  MAX_PERCENT = 100

  module_function

  # 正しければ nil、正しくなければエラーのメッセージを返す。値と単位はそろえて送る
  def error(value, unit)
    return "unit must be one of #{UNITS.join(', ')}" unless UNITS.include?(unit)
    return "must be a non-negative integer" unless value.is_a?(Integer) && value >= 0
    return "must be #{MAX_PERCENT} or less for percent" if unit == "percent" && value > MAX_PERCENT

    nil
  end
end
