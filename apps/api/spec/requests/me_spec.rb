# frozen_string_literal: true

require 'rails_helper'

# ログインしているユーザー（GET /me。M27）
RSpec.describe 'GET /me', type: :request do
  it 'returns the name and whether the user is an admin' do
    get '/me', headers: { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(create(:user, :masa))}" }

    expect(response).to have_http_status(:ok)
    expect(response.headers['X-Next-Token']).to be_present
    expect(JSON.parse(response.body)).to eq('name' => 'masa', 'admin' => true)

    get '/me', headers: { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(create(:user, name: 'hanako'))}" }
    expect(JSON.parse(response.body)).to eq('name' => 'hanako', 'admin' => false)
  end

  it 'returns 401 without a token' do
    get '/me'

    expect(response).to have_http_status(:unauthorized)
  end
end
