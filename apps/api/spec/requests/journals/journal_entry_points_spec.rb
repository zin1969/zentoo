# frozen_string_literal: true

require 'rails_helper'

# お買い物でもらったポイント（M33）。借方「ポイントの口座」と貸方「収益科目」を、お買い物と同じ仕訳に入れる
# （POST /journal-entries、PUT /journal-entries/:id）
RSpec.describe 'Earned points on journal entries', type: :request do
  let(:user) { create(:user, :masa) }
  let(:headers) do
    {
      'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}",
      'Content-Type' => 'application/json'
    }
  end

  let!(:food) { create(:expense_account, :common, name: '食費') }
  let!(:point_revenue) { create(:revenue_account, :common, name: 'ポイント') }
  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:point) { create(:asset_account, :nanaco_point, user: user) }

  def body
    JSON.parse(response.body)
  end

  def shopping(earned: 10, revenue: earned, revenue_account: point_revenue, point_account: point, credits: nil)
    debits = [ { element_type: 5, account_id: food.id, item_name: 'パン', amount: 1_000 } ]
    credits ||= [ { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: 1_000 } ]
    debits << { element_type: 1, account_id: point_account.id, item_name: 'もらったポイント', amount: earned } if earned
    credits += [ { element_type: 4, payment_method_type: 0, account_id: revenue_account.id, amount: revenue } ] if revenue

    { date: '2026-12-08', store_name: 'セブン-イレブン', debits: debits, credits: credits }
  end

  def post_entry(params)
    post '/journal-entries', params: params.to_json, headers: headers
  end

  def put_entry(id, params)
    put "/journal-entries/#{id}", params: params.to_json, headers: headers
  end

  def balance_of(account)
    get '/account-balances', params: { date: '2026-12-31' }, headers: headers
    body['assets'].find { |a| a['account_id'] == account.id }['balance']
  end

  def monthly
    get '/monthly-expenses', params: { month: '2026-12' }, headers: headers
    body.values_at('total', 'income_total')
  end

  describe 'POST /journal-entries' do
    it 'adds the earned points to the point account as income, without changing the expenses' do
      post_entry(shopping(earned: 10))

      expect(response).to have_http_status(:created)
      journal = Journal.find(body['journal_id'])
      expect(journal.debits.map { |d| [ d.account_id, d.amount.to_i ] }).to contain_exactly([ food.id, 1_000 ], [ point.id, 10 ])
      expect(journal.credits.find_by("element_type = ?", 4).account_id).to eq(point_revenue.id)

      expect(balance_of(point)).to eq(10)
      expect(balance_of(cash)).to eq(-1_000)
      expect(monthly).to eq([ 1_000, 10 ])
    end

    it 'pays with points and earns points in the same journal' do
      post_entry(shopping(earned: 5, credits: [
        { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: 700 },
        { element_type: 1, payment_method_type: 7, account_id: point.id, amount: 300 }
      ]))

      expect(response).to have_http_status(:created)
      expect(balance_of(point)).to eq(-295)
    end

    it 'returns 422 when the earned points and the revenue differ, or one of them is missing' do
      post_entry(shopping(earned: 10, revenue: 20).tap { |p| p[:credits][0][:amount] = 990 })
      expect(response).to have_http_status(:unprocessable_content)
      expect(body).to include('error' => 'earned_points_mismatch')
      expect(body['next_token']).to be_present

      # 収益の貸方だけ（借方は費用 1,000 = 現金 990 + 収益 10）
      post_entry(shopping(earned: nil, revenue: 10).tap { |p| p[:credits][0][:amount] = 990 })
      expect(body['error']).to eq('earned_points_mismatch')

      # ポイントの借方だけ（費用 1,000 + ポイント 10 = 現金 1,010）
      post_entry(shopping(earned: 10, revenue: nil).tap { |p| p[:credits][0][:amount] = 1_010 })
      expect(body['error']).to eq('earned_points_mismatch')

      expect(Journal.count).to eq(0)
    end

    it 'uses own revenue accounts, but returns 404 for a revenue account of another user' do
      own = create(:revenue_account, user: user, name: 'nanaco のボーナスポイント')
      post_entry(shopping(revenue_account: own))
      expect(response).to have_http_status(:created)

      other = create(:revenue_account, user: create(:user), name: 'ポイント')
      post_entry(shopping(revenue_account: other))
      expect(response).to have_http_status(:not_found)
      expect(body['error']).to eq('account_not_found')
    end
  end

  describe 'PUT /journal-entries/:id' do
    it 'replaces a shopping journal with earned points, and can replace it again' do
      post_entry(shopping(earned: 10))
      first_id = body['journal_id']

      put_entry(first_id, shopping(earned: 30))
      expect(response).to have_http_status(:ok)
      second_id = body['journal_id']
      expect(balance_of(point)).to eq(30)

      # ポイントを外しても、お買い物のまま直せる
      put_entry(second_id, shopping(earned: nil))
      expect(response).to have_http_status(:ok)
      expect(balance_of(point)).to eq(0)
      expect(monthly).to eq([ 1_000, 0 ])
    end

    it 'adds earned points to a shopping journal that had none' do
      post_entry(shopping(earned: nil))

      put_entry(body['journal_id'], shopping(earned: 10))

      expect(response).to have_http_status(:ok)
      expect(balance_of(point)).to eq(10)
    end

    it 'returns 422 for an income put into a point account' do
      post '/income-journals', headers: headers, params: {
        journal_date: '2026-12-08', asset_account_id: point.id, revenue_account_id: point_revenue.id, amount: 100
      }.to_json
      income_id = body['journal_id']

      put_entry(income_id, shopping(earned: 10))

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('journal_not_editable')
    end

    it 'returns 422 when the new content earns points without expenses' do
      post_entry(shopping(earned: nil))

      put_entry(body['journal_id'], {
        date: '2026-12-08', store_name: 'ポイントだけ',
        debits: [ { element_type: 1, account_id: point.id, amount: 10 } ],
        credits: [ { element_type: 4, payment_method_type: 0, account_id: point_revenue.id, amount: 10 } ]
      })

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('expense_debits_required')
    end
  end
end
