# frozen_string_literal: true

require 'rails_helper'

# 本人のパスワードの変更（PUT /password。M28）
RSpec.describe 'PUT /password', type: :request do
  let!(:user) { create(:user, name: 'hanako', password: 'old-password') }
  let(:headers) do
    { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}", 'Content-Type' => 'application/json' }
  end

  def change(body)
    put '/password', params: body.to_json, headers: headers
    JSON.parse(response.body)
  end

  it 'changes the password when the current password is right' do
    body = change(current_password: 'old-password', password: 'new-password')

    expect(response).to have_http_status(:ok)
    expect(body['next_token']).to be_present
    expect(CredentialAuthenticator.new.authenticate!('hanako', 'new-password')).to eq(user)
    expect { CredentialAuthenticator.new.authenticate!('hanako', 'old-password') }.to raise_error(UnauthorizedError)
  end

  it 'returns 422 invalid_current_password when the current password is wrong' do
    body = change(current_password: 'wrong-password', password: 'new-password')

    expect(response).to have_http_status(:unprocessable_content)
    expect(body['error']).to eq('invalid_current_password')
    expect(body['next_token']).to be_present
    expect(user.reload.authenticate('old-password')).to eq(user)
  end

  it 'returns 422 errors when the new password breaks the rule' do
    body = change(current_password: 'old-password', password: 'short')
    expect(response).to have_http_status(:unprocessable_content)
    expect(body['errors']).to be_present
    expect(body['next_token']).to be_present

    change(current_password: 'old-password', password: 'あ' * 25) # 75 バイト
    expect(response).to have_http_status(:unprocessable_content)

    change(current_password: '', password: 'new-password')
    expect(response).to have_http_status(:unprocessable_content)
    expect(user.reload.authenticate('old-password')).to eq(user)
  end

  it 'does not change the password of another user' do
    other = create(:user, :masa, password: 'masa-password')

    change(current_password: 'old-password', password: 'new-password')

    expect(other.reload.authenticate('masa-password')).to eq(other)
  end

  it 'returns 401 without a token' do
    put '/password', params: { current_password: 'old-password', password: 'new-password' }.to_json,
                     headers: { 'Content-Type' => 'application/json' }

    expect(response).to have_http_status(:unauthorized)
    expect(user.reload.authenticate('old-password')).to eq(user)
  end
end
