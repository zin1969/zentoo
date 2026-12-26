# frozen_string_literal: true

require 'rails_helper'

# ローンの返済（M54）の予定の計算
RSpec.describe Loans::Schedule do
  let(:first_month) { Date.new(2027, 1, 1) }

  def term(**attributes)
    described_class::Term.new(
      start_month: first_month, annual_rate: BigDecimal('1'), interest_only: false, monthly_amount: nil,
      bonus_months: [], bonus_amount: 0, **attributes
    )
  end

  def schedule(balance:, count:, terms:)
    described_class.new(balance: balance, months: (0...count).map { |i| first_month >> i }, terms: terms).call
  end

  it 'calculates the monthly amount and pays off on the last month' do
    result = schedule(balance: 25_000_000, count: 300, terms: [ term ])

    expect(result.monthly_amounts).to eq(first_month => 94_218)
    expect(result.rows.first).to have_attributes(principal: 73_385, interest: 20_833, payment: 94_218)
    expect(result.rows.size).to eq(300)
    expect(result.rows.last.balance_after).to eq(0)
    expect(result.rows.sum(&:principal)).to eq(25_000_000)
    expect(result.large_final_payment).to be(false)
    expect(result.interest_exceeds_payment).to be(false)
  end

  it 'adds the bonus amount in the bonus months' do
    result = schedule(balance: 25_000_000, count: 300, terms: [ term(bonus_months: [ 1, 7 ], bonus_amount: 100_000) ])

    expect(result.rows[0]).to have_attributes(payment: 177_516, bonus: true)
    expect(result.rows[1]).to have_attributes(payment: 77_516, bonus: false)
    expect(result.rows[6]).to have_attributes(payment: 177_516, bonus: true)
    expect(result.large_final_payment).to be(false)
  end

  it 'keeps the principal while only the interest is paid, then switches to level payments' do
    result = schedule(balance: 3_000_000, count: 60, terms: [
      term(annual_rate: BigDecimal('2.4'), interest_only: true),
      term(annual_rate: BigDecimal('2.4'), start_month: Date.new(2029, 4, 1))
    ])

    expect(result.rows[0..26]).to all(have_attributes(principal: 0, interest: 6_000, balance_after: 3_000_000))
    expect(result.rows[27]).to have_attributes(payment_month: Date.new(2029, 4, 1), interest: 6_000, payment: 94_032)
    expect(result.rows.last.balance_after).to eq(0)
    expect(result.interest_exceeds_payment).to be(false)
  end

  it 'uses the new rate and amount from the start month of the term' do
    result = schedule(balance: 1_200_000, count: 24, terms: [
      term(annual_rate: BigDecimal('1.2'), monthly_amount: 50_000),
      term(annual_rate: BigDecimal('2.4'), monthly_amount: 60_000, start_month: Date.new(2027, 2, 1))
    ])

    expect(result.rows[0]).to have_attributes(interest: 1_200, principal: 48_800)
    expect(result.rows[1]).to have_attributes(interest: 2_302, principal: 57_698)
  end

  it 'tells that the interest exceeds the payment and the final payment is large' do
    result = schedule(balance: 1_000_000, count: 12, terms: [ term(annual_rate: BigDecimal('12'), monthly_amount: 9_000) ])

    expect(result.rows.first).to have_attributes(principal: 0, interest: 9_000, payment: 9_000)
    expect(result.rows.last).to have_attributes(principal: 1_000_000, interest: 10_000, balance_after: 0)
    expect(result.interest_exceeds_payment).to be(true)
    expect(result.large_final_payment).to be(true)
  end

  it 'keeps the monthly amount at the end of the fixed rate period and marks the rest as estimated' do
    fixed = term(annual_rate: BigDecimal('2.05'), monthly_amount: 177_074, rate_fixed_until: Date.new(2028, 1, 1))
    result = schedule(balance: 20_909_918, count: 132, terms: [ fixed ])

    expect(result.rows[12]).to have_attributes(
      payment_month: Date.new(2028, 1, 1), principal: 144_279, interest: 32_795, payment: 177_074, balance_after: 19_053_370, estimated: false
    )
    expect(result.rows[13..]).to all(have_attributes(estimated: true))
    expect(result.rows.last).to have_attributes(payment_month: Date.new(2037, 12, 1), payment: 177_063, balance_after: 0)
    expect(result.large_final_payment).to be(false)
    expect(result.fixed_rate_end).to have_attributes(month: Date.new(2028, 1, 1), balance: 19_053_370, remaining_count: 13)
  end

  it 'does not estimate after a term for the next period is added' do
    result = schedule(balance: 1_200_000, count: 24, terms: [
      term(rate_fixed_until: Date.new(2027, 3, 1)), term(start_month: Date.new(2027, 4, 1), annual_rate: BigDecimal('2'))
    ])

    expect(result.rows).to all(have_attributes(estimated: false))
    expect(result.fixed_rate_end).to be_nil
  end

  it 'finishes early when the amount is large' do
    result = schedule(balance: 100_000, count: 12, terms: [ term(monthly_amount: 50_000) ])

    expect(result.rows.map(&:principal)).to eq([ 49_917, 49_959, 124 ])
    expect(result.large_final_payment).to be(false)
  end
end
