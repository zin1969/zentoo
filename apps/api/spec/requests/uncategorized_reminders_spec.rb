# frozen_string_literal: true

require 'rails_helper'

# ホームの「未分類の支出」の案内を、人ごとに消す・戻す
RSpec.describe 'PUT /uncategorized-reminder', type: :request do
  let!(:user) { create(:user, name: 'hanako') }

  def headers_of(owner)
    { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(owner)}", 'Content-Type' => 'application/json' }
  end

  def change(body)
    put '/uncategorized-reminder', params: body.to_json, headers: headers_of(user)
    JSON.parse(response.body)
  end

  def hidden_for(owner)
    get '/uncategorized-expenses', headers: headers_of(owner)
    JSON.parse(response.body)['reminder_hidden']
  end

  it 'hides the reminder only for the user, and shows it again' do
    other = create(:user, name: 'taro')
    expect(hidden_for(user)).to be(false)

    body = change(hidden: true)
    expect(response).to have_http_status(:ok)
    expect(body['reminder_hidden']).to be(true)
    expect(body['next_token']).to be_present
    expect(hidden_for(user)).to be(true)
    expect(hidden_for(other)).to be(false)

    change(hidden: false)
    expect(hidden_for(user)).to be(false)
  end

  it 'returns 422 when hidden is not a boolean' do
    [ {}, { hidden: nil }, { hidden: 'true' } ].each do |params|
      body = change(params)

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to be_present
      expect(body['next_token']).to be_present
    end
    expect(user.reload.uncategorized_reminder_hidden).to be(false)
  end

  it 'returns 401 without a token' do
    put '/uncategorized-reminder', params: { hidden: true }.to_json, headers: { 'Content-Type' => 'application/json' }

    expect(response).to have_http_status(:unauthorized)
  end
end
