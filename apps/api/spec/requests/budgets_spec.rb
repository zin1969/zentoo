# frozen_string_literal: true

require 'rails_helper'

# 予算と実績（M20）: 予算の設定（/budgets）と、期間ごとの予算と使った額（GET /budget-reports）。
# 差異の累計・額の履歴・期間の推移（M26。GET /budgets/:id/periods）
RSpec.describe 'Budgets', type: :request do
  # 今日は 2026-12-02（水）。今週は 11-30（月）から、今月は 12-01 から。トークンを作るところから中に入れる
  around { |example| travel_to(Time.zone.local(2026, 12, 2, 12)) { example.run } }

  let(:user) { create(:user, :masa) }
  let(:headers) do
    {
      'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}",
      'Content-Type' => 'application/json'
    }
  end

  let!(:food) { create(:expense_account, :food, :common) }
  let!(:eating_out) { create(:expense_account, :eating_out, :common, parent: food) }
  let!(:movie_account) { create(:expense_account, :movie, :common) }
  let!(:utilities) { create(:expense_account, :common, name: '電気代') }
  let!(:insurance) { create(:expense_account, :common, name: '保険料') }
  let!(:alcohol) { create(:tag, user: user, name: 'アルコール') }
  let!(:movie) { create(:tag, user: user, name: '映画') }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:advance) { create(:asset_account, :advance_tanaka, user: user) }

  def body
    JSON.parse(response.body)
  end

  def post_budget(params)
    post '/budgets', params: params.to_json, headers: headers
  end

  def food_budget(overrides = {})
    { name: '食費', target_type: 1, expense_account_id: food.id, period_type: 1, amount: 7_000,
      excluded_tag_ids: [ alcohol.id ] }.merge(overrides)
  end

  # 費用の明細（と立て替えた分）を現金で払ったお買い物
  def buy(date, account, amount, tags: [], advance_amount: 0)
    debits = [ { element_type: 5, account_id: account.id, item_name: '品目', amount: amount, tag_ids: tags.map(&:id) } ]
    debits << { element_type: 1, account_id: advance.id, item_name: '立替', amount: advance_amount } if advance_amount.positive?

    Journals::InsertJournalEntry.new.insert_journal_entry!(journal_data: {
      date: date, store_name: '店', user_id: user.id, debits: debits,
      credits: [ { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: amount + advance_amount } ]
    })
  end

  describe 'POST /budgets and GET /budgets' do
    it 'creates a weekly budget of an expense account without a tag and lists it' do
      post_budget(food_budget)

      expect(response).to have_http_status(:created)
      expect(body['next_token']).to be_present

      get '/budgets', headers: headers
      expect(body.sole).to eq(
        'id' => Budget.sole.id, 'name' => '食費', 'target_type' => 1, 'expense_account_id' => food.id, 'tag_id' => nil,
        'target_name' => '食費', 'period_type' => 1, 'amount' => 7_000, 'monthly_amounts' => nil,
        'start_date' => '2026-11-30', 'excluded_tags' => [ { 'id' => alcohol.id, 'name' => 'アルコール' } ]
      )
    end

    it 'creates a monthly budget with an amount for each month and lists budgets by period' do
      post_budget(name: '保険', target_type: 1, expense_account_id: insurance.id, period_type: 3, amount: 60_000)
      amounts = [ 12_000, 11_000, 9_000, 7_000, 6_000, 6_000, 9_000, 10_000, 8_000, 6_000, 8_000, 11_000 ]
      post_budget(name: '電気代', target_type: 1, expense_account_id: utilities.id, period_type: 2, monthly_amounts: amounts)
      post_budget(name: 'アルコール', target_type: 2, tag_id: alcohol.id, period_type: 1, amount: 3_000,
                  expense_account_id: food.id, excluded_tag_ids: [ movie.id ])

      get '/budgets', headers: headers
      expect(body.map { |b| b['name'] }).to eq(%w[アルコール 電気代 保険])
      expect(body[0]).to include('target_type' => 2, 'tag_id' => alcohol.id, 'expense_account_id' => nil,
                                 'target_name' => 'アルコール', 'excluded_tags' => [])
      expect(body[1]).to include('monthly_amounts' => amounts, 'amount' => 0)
    end

    it 'returns 404 for an expense account or tag of another user' do
      other = create(:user)

      post_budget(food_budget(expense_account_id: create(:expense_account, user: other).id))
      expect(response).to have_http_status(:not_found)
      expect(body).to include('error' => 'expense_account_not_found')
      expect(body['next_token']).to be_present

      post_budget(food_budget(excluded_tag_ids: [ create(:tag, user: other).id ]))
      expect(body['error']).to eq('tag_not_found')

      post_budget(name: '他人', target_type: 2, tag_id: create(:tag, user: other).id, period_type: 1, amount: 1)
      expect(body['error']).to eq('tag_not_found')
      expect(Budget.count).to eq(0)
    end

    it 'returns 422 with errors for an invalid request' do
      post_budget(name: ' ', target_type: 3, period_type: 4)
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to contain_exactly(
        "Name can't be blank",
        'Target type must be 1 (expense account) or 2 (tag)',
        'Period type must be 1 (week), 2 (month) or 3 (year)'
      )

      post_budget(food_budget(amount: -1, excluded_tag_ids: [ 0 ]))
      expect(body['errors']).to contain_exactly(
        'Amount must be an integer between 0 and 2147483647',
        'Excluded tag ids must be up to 10 positive integers'
      )

      post_budget(food_budget(monthly_amounts: [ 1 ] * 12))
      expect(body['errors']).to eq([ 'Monthly amounts can only be set for a monthly budget' ])

      post_budget(food_budget(period_type: 2, monthly_amounts: [ 1 ] * 11))
      expect(body['errors']).to eq([ 'Monthly amounts must be 12 integers between 0 and 2147483647 (January to December)' ])
    end

    it 'returns 401 without a token' do
      get '/budgets'

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'PUT /budgets/:id and DELETE /budgets/:id' do
    let!(:budget_id) do
      post_budget(food_budget)
      body['id']
    end

    it 'updates the budget and replaces the excluded tags' do
      put "/budgets/#{budget_id}", params: food_budget(name: '食費（月）', period_type: 2, amount: 30_000,
                                                       excluded_tag_ids: [ movie.id ]).to_json,
                                   headers: headers

      expect(response).to have_http_status(:ok)
      budget = Budget.find(budget_id)
      expect(budget.attributes.values_at('name', 'period_type')).to eq([ '食費（月）', 2 ])
      # 周期を変えると、開始日（11-30）を新しい周期の期間の初日にそろえ、額の履歴を 1 件にし直す
      expect(budget.start_date).to eq(Date.new(2026, 11, 1))
      expect(budget.budget_amounts.map { |a| [ a.effective_from, a.amount ] }).to eq([ [ Date.new(2026, 11, 1), 30_000 ] ])
      expect(budget.excluded_tags.map(&:id)).to eq([ movie.id ])
    end

    it 'switches the target to a tag and drops the account and excluded tags' do
      put "/budgets/#{budget_id}", params: { name: '映画', target_type: 2, tag_id: movie.id, period_type: 1, amount: 3_000,
                                             expense_account_id: food.id, excluded_tag_ids: [ alcohol.id ] }.to_json,
                                   headers: headers

      budget = Budget.find(budget_id)
      expect(budget.attributes.values_at('expense_account_id', 'tag_id')).to eq([ nil, movie.id ])
      expect(budget.excluded_tags).to be_empty
    end

    it "returns 404 for another user's budget" do
      other_headers = headers.merge('Authorization' => "Bearer #{TokenManager.new.issue_next_token(create(:user))}")

      put "/budgets/#{budget_id}", params: food_budget.to_json, headers: other_headers
      expect(response).to have_http_status(:not_found)
      expect(body['error']).to eq('budget_not_found')

      delete "/budgets/#{budget_id}", headers: other_headers
      expect(response).to have_http_status(:not_found)
    end

    it 'deletes the budget' do
      delete "/budgets/#{budget_id}", headers: headers

      expect(response).to have_http_status(:no_content)
      expect(Budget.exists?(budget_id)).to be(false)
      expect(BudgetExcludedTag.count).to eq(0)
      expect(BudgetAmount.count).to eq(0)
    end

    it 'keeps the target account and tag from being deleted, and drops a deleted excluded tag' do
      delete "/expense-accounts/#{food.id}", headers: headers
      expect(response).to have_http_status(:unprocessable_content)

      post_budget(name: 'アルコール', target_type: 2, tag_id: alcohol.id, period_type: 1, amount: 3_000)
      delete "/tags/#{alcohol.id}", headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('tag_used_by_budget')

      Budget.find_by!(tag_id: alcohol.id).destroy!
      delete "/tags/#{alcohol.id}", headers: headers
      expect(response).to have_http_status(:no_content)
      expect(Budget.find(budget_id).excluded_tags).to be_empty
    end
  end

  describe 'GET /budget-reports' do
    before do
      post_budget(food_budget)
      post_budget(name: 'アルコール', target_type: 2, tag_id: alcohol.id, period_type: 1, amount: 3_000)
      post_budget(name: '映画', target_type: 2, tag_id: movie.id, period_type: 1, amount: 3_000)
      amounts = [ 12_000, 11_000, 9_000, 7_000, 6_000, 6_000, 9_000, 10_000, 8_000, 6_000, 8_000, 11_000 ]
      post_budget(name: '電気代', target_type: 1, expense_account_id: utilities.id, period_type: 2, monthly_amounts: amounts)
      post_budget(name: '保険', target_type: 1, expense_account_id: insurance.id, period_type: 3, amount: 60_000)

      buy('2026-11-22', food, 500) # 前の週（日曜）
      buy('2026-11-23', food, 1_000) # 今週（月曜）
      buy('2026-11-24', eating_out, 3_000, tags: [ alcohol ]) # 食費からは外し、アルコールに数える
      buy('2026-11-25', eating_out, 2_000) # 子科目も食費
      buy('2026-11-26', food, 1_200, advance_amount: 800) # 立て替えた分は入らない
      buy('2026-11-26', movie_account, 1_800, tags: [ movie ])
      buy('2026-11-30', food, 700) # 次の週
      buy('2026-11-10', utilities, 7_500)
      buy('2026-03-01', insurance, 58_000)
    end

    def report(date)
      get '/budget-reports', params: { date: date }, headers: headers
      body['budgets'].to_h { |b| [ b['name'], b.slice('period_start', 'period_end', 'budget_amount', 'used_amount', 'remaining_amount') ] }
    end

    it 'returns the budget and the used amount of the period containing the date' do
      expect(report('2026-11-26')).to eq(
        '食費' => { 'period_start' => '2026-11-23', 'period_end' => '2026-11-29', 'budget_amount' => 7_000,
                  'used_amount' => 4_200, 'remaining_amount' => 2_800 },
        'アルコール' => { 'period_start' => '2026-11-23', 'period_end' => '2026-11-29', 'budget_amount' => 3_000,
                     'used_amount' => 3_000, 'remaining_amount' => 0 },
        '映画' => { 'period_start' => '2026-11-23', 'period_end' => '2026-11-29', 'budget_amount' => 3_000,
                  'used_amount' => 1_800, 'remaining_amount' => 1_200 },
        '電気代' => { 'period_start' => '2026-11-01', 'period_end' => '2026-11-30', 'budget_amount' => 8_000,
                   'used_amount' => 7_500, 'remaining_amount' => 500 },
        '保険' => { 'period_start' => '2026-01-01', 'period_end' => '2026-12-31', 'budget_amount' => 60_000,
                  'used_amount' => 58_000, 'remaining_amount' => 2_000 }
      )
      expect(body['date']).to eq('2026-11-26')
      expect(body['budgets'].first).to include('name' => '食費', 'target_name' => '食費', 'period_type' => 1)
    end

    it 'uses the week from Monday to Sunday and the amount of the month' do
      expect(report('2026-11-22')['食費']).to include('period_start' => '2026-11-16', 'period_end' => '2026-11-22',
                                                     'used_amount' => 500)
      expect(report('2026-08-15')['電気代']).to include('budget_amount' => 10_000, 'used_amount' => 0,
                                                       'remaining_amount' => 10_000)
    end

    it 'does not count the journals of other users' do
      other = create(:user)
      other_cash = create(:asset_account, :cash, user: other)
      Journals::InsertJournalEntry.new.insert_journal_entry!(journal_data: {
        date: '2026-11-24', store_name: '店', user_id: other.id,
        debits: [ { element_type: 5, account_id: food.id, item_name: '品目', amount: 9_999 } ],
        credits: [ { element_type: 1, payment_method_type: 1, account_id: other_cash.id, amount: 9_999 } ]
      })

      expect(report('2026-11-26')['食費']['used_amount']).to eq(4_200)
    end

    it 'returns 422 for an invalid date and 401 without a token' do
      get '/budget-reports', params: { date: '2026-02-30' }, headers: headers
      expect(response).to have_http_status(:unprocessable_content)

      get '/budget-reports'
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'start date and amount history' do
    def amounts_of(id)
      Budget.find(id).budget_amounts.order(:effective_from).map { |a| [ a.effective_from.iso8601, a.amount ] }
    end

    it 'aligns the start date to the first day of the period' do
      post_budget(food_budget(start_date: '2026-11-05'))
      expect(Budget.find(body['id']).start_date).to eq(Date.new(2026, 11, 2))

      post_budget(food_budget(period_type: 2, start_date: '2026-10-15'))
      expect(Budget.find(body['id']).start_date).to eq(Date.new(2026, 10, 1))

      post_budget(food_budget(period_type: 3))
      expect(Budget.find(body['id']).start_date).to eq(Date.new(2026, 1, 1))
    end

    it 'changes the amount from the current period and keeps the past periods' do
      post_budget(food_budget(start_date: '2026-11-02'))
      id = body['id']

      put "/budgets/#{id}", params: food_budget(amount: 8_000).to_json, headers: headers
      expect(response).to have_http_status(:ok)
      expect(amounts_of(id)).to eq([ [ '2026-11-02', 7_000 ], [ '2026-11-30', 8_000 ] ])

      # 同じ額なら履歴を増やさず、前の期間と同じ額に戻したら今の期間の履歴を消す
      put "/budgets/#{id}", params: food_budget(amount: 8_000, name: '食費2').to_json, headers: headers
      expect(amounts_of(id)).to eq([ [ '2026-11-02', 7_000 ], [ '2026-11-30', 8_000 ] ])
      put "/budgets/#{id}", params: food_budget(amount: 7_000).to_json, headers: headers
      expect(amounts_of(id)).to eq([ [ '2026-11-02', 7_000 ] ])

      put "/budgets/#{id}", params: food_budget(amount: 9_000).to_json, headers: headers
      get '/budget-reports', params: { date: '2026-11-25' }, headers: headers
      expect(body['budgets'].sole).to include('budget_amount' => 7_000, 'amount' => 9_000)
      get '/budget-reports', params: { date: '2026-12-02' }, headers: headers
      expect(body['budgets'].sole['budget_amount']).to eq(9_000)
    end

    it 'replaces the whole history when the amount is fixed from the first period' do
      post_budget(food_budget(start_date: '2026-11-02'))
      id = body['id']
      put "/budgets/#{id}", params: food_budget(amount: 8_000).to_json, headers: headers

      put "/budgets/#{id}", params: food_budget(amount: 6_000, amount_apply_from: 'start').to_json, headers: headers
      expect(amounts_of(id)).to eq([ [ '2026-11-02', 6_000 ] ])
    end

    it 'keeps the history of the amounts of each month' do
      amounts = [ 12_000 ] * 12
      post_budget(name: '電気代', target_type: 1, expense_account_id: utilities.id, period_type: 2,
                  monthly_amounts: amounts, start_date: '2026-10-01')
      id = body['id']
      changed = [ 15_000 ] * 12
      put "/budgets/#{id}", params: { name: '電気代', target_type: 1, expense_account_id: utilities.id, period_type: 2,
                                      monthly_amounts: changed }.to_json, headers: headers

      budget = Budget.find(id)
      expect(budget.budget_amounts.order(:effective_from).map(&:monthly_amounts)).to eq([ amounts, changed ])
      expect(budget.budget_amounts.map(&:effective_from)).to contain_exactly(Date.new(2026, 10, 1), Date.new(2026, 12, 1))
    end

    it 'returns 422 for an invalid start date or way of changing the amount' do
      post_budget(food_budget(start_date: '2026-02-30', amount_apply_from: 'past'))

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to contain_exactly(
        'Start date must be a date (YYYY-MM-DD)', 'Amount apply from must be current or start'
      )
    end
  end

  describe 'cumulative difference' do
    before do
      post_budget(food_budget(start_date: '2026-11-02', excluded_tag_ids: []))
      post_budget(name: '電気代', target_type: 1, expense_account_id: utilities.id, period_type: 2, amount: 8_000,
                  start_date: '2026-10-01')
      post_budget(name: '保険', target_type: 1, expense_account_id: insurance.id, period_type: 3, amount: 60_000,
                  start_date: '2026-01-01')

      buy('2026-11-01', food, 9_999) # 開始日より前
      buy('2026-11-03', food, 8_000)
      buy('2026-11-10', food, 6_000)
      buy('2026-11-25', eating_out, 7_500)
      buy('2026-12-01', food, 3_000) # 今週（まだ終わっていない）
      buy('2026-10-10', utilities, 9_000)
      buy('2026-11-10', utilities, 7_000)
      buy('2026-12-01', utilities, 5_000) # 今月（まだ終わっていない）
    end

    def cumulative(date)
      get '/budget-reports', params: { date: date }, headers: headers
      body['budgets'].to_h { |b| [ b['name'], b['cumulative'] ] }
    end

    it 'adds up the finished periods of the year from the start date' do
      expect(cumulative('2026-12-02')).to eq(
        # 11-02〜11-23 の 4 週。予算 28,000、使った額 8,000 + 6,000 + 0 + 7,500
        '食費' => { 'from' => '2026-11-02', 'to' => '2026-11-29', 'period_count' => 4, 'budget_amount' => 28_000,
                  'used_amount' => 21_500, 'difference' => 6_500 },
        # 10 月・11 月。予算 16,000、使った額 9,000 + 7,000
        '電気代' => { 'from' => '2026-10-01', 'to' => '2026-11-30', 'period_count' => 2, 'budget_amount' => 16_000,
                   'used_amount' => 16_000, 'difference' => 0 },
        '保険' => nil
      )
    end

    it 'adds up to the shown period when a past period is shown' do
      expect(cumulative('2026-11-12')['食費']).to include('to' => '2026-11-15', 'period_count' => 2,
                                                         'difference' => 14_000 - 14_000)
      expect(cumulative('2026-10-20')['食費']).to include('from' => nil, 'to' => nil, 'period_count' => 0,
                                                         'budget_amount' => 0, 'used_amount' => 0, 'difference' => 0)
    end

    it 'starts again from zero in a new year and puts a week across the years in the year of its Monday' do
      food_of = lambda do |as_of, today|
        report = Reports::BudgetReportService.new.call(user: user, as_of: Date.parse(as_of), today: Date.parse(today))
        report[:budgets].find { |b| b[:name] == '食費' }[:cumulative]
      end

      # 2026-12-28〜2027-01-03 の週は 2026 年
      expect(food_of.call('2027-01-02', '2027-01-10')).to include(from: Date.new(2026, 11, 2), to: Date.new(2027, 1, 3),
                                                                period_count: 9)
      expect(food_of.call('2027-01-13', '2027-01-20')).to include(from: Date.new(2027, 1, 4), to: Date.new(2027, 1, 17),
                                                                period_count: 2, budget_amount: 14_000, used_amount: 0)
    end
  end

  describe 'GET /budgets/:id/periods' do
    let!(:food_id) do
      post_budget(food_budget(start_date: '2026-11-02', excluded_tag_ids: []))
      body['id']
    end

    before do
      buy('2026-11-03', food, 8_000)
      buy('2026-11-10', food, 6_000)
      buy('2026-12-01', food, 3_000)
    end

    it 'returns the periods of the year from the start date with the running difference' do
      get "/budgets/#{food_id}/periods", params: { year: 2026 }, headers: headers

      expect(response).to have_http_status(:ok)
      expect(body['year']).to eq(2026)
      expect(body['budget']).to include('id' => food_id, 'name' => '食費', 'start_date' => '2026-11-02')
      expect(body['periods'].map { |p| p.values_at('period_start', 'budget_amount', 'used_amount', 'difference', 'finished', 'cumulative_difference') }).to eq(
        [
          [ '2026-11-02', 7_000, 8_000, -1_000, true, -1_000 ],
          [ '2026-11-09', 7_000, 6_000, 1_000, true, 0 ],
          [ '2026-11-16', 7_000, 0, 7_000, true, 7_000 ],
          [ '2026-11-23', 7_000, 0, 7_000, true, 14_000 ],
          [ '2026-11-30', 7_000, 3_000, 4_000, false, nil ]
        ]
      )
      expect(body['periods'].first['period_end']).to eq('2026-11-08')
    end

    it 'returns nothing for a year before the start date and the years of a yearly budget' do
      get "/budgets/#{food_id}/periods", params: { year: 2025 }, headers: headers
      expect(body['periods']).to eq([])

      post_budget(name: '保険', target_type: 1, expense_account_id: insurance.id, period_type: 3, amount: 60_000,
                  start_date: '2025-06-01')
      get "/budgets/#{body['id']}/periods", headers: headers
      expect(body['year']).to be_nil
      expect(body['periods'].map { |p| p.values_at('period_start', 'finished', 'cumulative_difference') }).to eq(
        [ [ '2025-01-01', true, nil ], [ '2026-01-01', false, nil ] ]
      )
    end

    it "returns 404 for another user's budget, 422 for an invalid year and 401 without a token" do
      other_headers = headers.merge('Authorization' => "Bearer #{TokenManager.new.issue_next_token(create(:user))}")
      get "/budgets/#{food_id}/periods", headers: other_headers
      expect(response).to have_http_status(:not_found)
      expect(body['error']).to eq('budget_not_found')

      get "/budgets/#{food_id}/periods", params: { year: '26' }, headers: headers
      expect(response).to have_http_status(:unprocessable_content)

      get "/budgets/#{food_id}/periods"
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
