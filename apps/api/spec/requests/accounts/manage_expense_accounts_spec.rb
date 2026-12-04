# frozen_string_literal: true

require 'rails_helper'

# 費用科目の追加・変更・削除（POST /expense-accounts、PUT・DELETE /expense-accounts/:id）。
# 共通の科目は管理者（masa）だけが変えられ、誰でも自分だけの科目を作れる（M27）
RSpec.describe 'Managing expense accounts', type: :request do
  let(:user) { create(:user, :masa) }
  let(:headers) do
    {
      'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}",
      'Content-Type' => 'application/json'
    }
  end

  let!(:cash) { create(:asset_account, :cash, user: user) }
  let!(:food) { create(:expense_account, :common, name: '食費') }
  let!(:eating_out) { create(:expense_account, :common, name: '外食費', parent: food) }
  let!(:transport) { create(:expense_account, :common, name: '交通費') }

  def body
    JSON.parse(response.body)
  end

  def listed
    get '/expense-accounts', headers: headers
    body.to_h { |account| [ account['id'], account ] }
  end

  def spend_on(expense, owner: user, owner_cash: cash)
    Journals::InsertJournalEntry.new.insert_journal_entry!(
      journal_data: {
        date: '2026-10-20', user_id: owner.id, store_name: 'Aquavit 001',
        debits: [ { element_type: 5, account_id: expense.id, item_name: 'バー', amount: 1_000 } ],
        credits: [ { element_type: 1, payment_method_type: 1, account_id: owner_cash.id, amount: 1_000 } ]
      }
    )
  end

  def post_account(params)
    post '/expense-accounts', params: params.to_json, headers: headers
  end

  def put_account(account, params)
    put "/expense-accounts/#{account.id}", params: params.to_json, headers: headers
  end

  describe 'GET /expense-accounts' do
    it 'returns the parent, and whether each account is in use or has children' do
      spend_on(eating_out)

      expect(listed).to eq(
        food.id => {
          'id' => food.id, 'name' => '食費', 'parent_id' => nil, 'common' => true, 'in_use' => false, 'has_children' => true
        },
        eating_out.id => {
          'id' => eating_out.id, 'name' => '外食費', 'parent_id' => food.id, 'common' => true, 'in_use' => true,
          'has_children' => false
        },
        transport.id => {
          'id' => transport.id, 'name' => '交通費', 'parent_id' => nil, 'common' => true, 'in_use' => false,
          'has_children' => false
        }
      )
    end

    it "treats a common account used by another user's journal as in use" do
      other = create(:user)
      spend_on(transport, owner: other, owner_cash: create(:asset_account, :cash, user: other))

      expect(listed[transport.id]['in_use']).to be(true)
    end
  end

  describe 'POST /expense-accounts' do
    it 'returns 201 and creates a common top-level account' do
      post_account(name: ' 日用品 ', common: true)

      expect(response).to have_http_status(:created)
      expect(body['next_token']).to be_present

      account = ExpenseAccount.find(body['id'])
      expect([ account.user_id, account.name, account.parent_id ]).to eq([ nil, '日用品', nil ])
    end

    it 'creates a child account under a top-level account' do
      post_account(name: '食材', parent_id: food.id, common: true)

      expect(response).to have_http_status(:created)
      expect(ExpenseAccount.find(body['id']).parent_id).to eq(food.id)
    end

    it 'returns 422 when the parent is a child account or missing' do
      [ eating_out.id, 999_999_999 ].each do |parent_id|
        post_account(name: '居酒屋', parent_id: parent_id)

        expect(response).to have_http_status(:unprocessable_content)
        expect(body['error']).to eq('invalid_parent')
      end
    end

    it 'returns 422 for a duplicate name under the same parent, but allows it under another parent' do
      post_account(name: '外食費', parent_id: food.id, common: true)
      expect(response).to have_http_status(:unprocessable_content)
      expect(body).to include('error' => 'duplicate_account_name')
      expect(body['next_token']).to be_present

      post_account(name: '外食費', parent_id: transport.id, common: true)
      expect(response).to have_http_status(:created)
    end

    it 'returns 422 with errors for a blank name' do
      post_account(name: '')

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['errors']).to eq([ "Name can't be blank" ])
    end
  end

  describe 'PUT /expense-accounts/:id' do
    it 'renames an account in use' do
      spend_on(eating_out)

      put_account(eating_out, name: '外食', parent_id: food.id)

      expect(response).to have_http_status(:ok)
      expect(eating_out.reload.name).to eq('外食')
    end

    it 'moves an unused account under another parent, or to the top level' do
      put_account(eating_out, name: '外食費', parent_id: transport.id)
      expect(response).to have_http_status(:ok)
      expect(eating_out.reload.parent_id).to eq(transport.id)

      put_account(eating_out, name: '外食費', parent_id: nil)
      expect(response).to have_http_status(:ok)
      expect(eating_out.reload.parent_id).to be_nil
    end

    it 'returns 422 when moving an account in use' do
      spend_on(eating_out)

      put_account(eating_out, name: '外食費', parent_id: transport.id)

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('expense_account_in_use')
      expect(eating_out.reload.parent_id).to eq(food.id)
    end

    it 'returns 422 when giving a parent to an account with children' do
      put_account(food, name: '食費', parent_id: transport.id)

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('expense_account_has_children')
    end

    it 'returns 422 when making an account its own parent' do
      put_account(transport, name: '交通費', parent_id: transport.id)

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('invalid_parent')
    end

    it "returns 404 for another user's own account" do
      other_account = create(:expense_account, name: 'other-user-expense', user: create(:user))

      put_account(other_account, name: 'x', parent_id: nil)

      expect(response).to have_http_status(:not_found)
      expect(body['error']).to eq('expense_account_not_found')
    end
  end

  describe 'DELETE /expense-accounts/:id' do
    it 'returns 204 and deletes an unused account without children' do
      delete "/expense-accounts/#{transport.id}", headers: headers

      expect(response).to have_http_status(:no_content)
      expect(response.headers['X-Next-Token']).to be_present
      expect(ExpenseAccount.exists?(transport.id)).to be(false)
    end

    it 'returns 422 for an account in use' do
      spend_on(eating_out)

      delete "/expense-accounts/#{eating_out.id}", headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('expense_account_in_use')
    end

    it 'returns 422 for an account with children' do
      delete "/expense-accounts/#{food.id}", headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('expense_account_has_children')
      expect(ExpenseAccount.exists?(food.id)).to be(true)
    end
  end

  it 'returns 401 without a token' do
    post '/expense-accounts', params: { name: 'x' }.to_json, headers: { 'Content-Type' => 'application/json' }

    expect(response).to have_http_status(:unauthorized)
  end

  describe 'own accounts and common accounts (M27)' do
    let(:member) { create(:user) }
    let(:member_headers) { headers.merge('Authorization' => "Bearer #{TokenManager.new.issue_next_token(member)}") }
    let(:member_cash) { create(:asset_account, :cash, user: member) }

    def as_member(method, path, params = nil)
      send(method, path, params: params&.to_json, headers: member_headers)
    end

    it 'creates an own account by default, at the top level or under a common parent' do
      post_account(name: '趣味')
      expect(response).to have_http_status(:created)
      expect(ExpenseAccount.find(body['id']).user_id).to eq(user.id)

      as_member(:post, '/expense-accounts', name: 'おやつ', parent_id: food.id)
      expect(response).to have_http_status(:created)
      snack = ExpenseAccount.find(body['id'])
      expect([ snack.user_id, snack.parent_id ]).to eq([ member.id, food.id ])

      as_member(:post, '/expense-accounts', name: '部活', parent_id: nil)
      club = ExpenseAccount.find(body['id'])
      as_member(:post, '/expense-accounts', name: '道具', parent_id: club.id)
      expect(response).to have_http_status(:created)
    end

    it 'lists the own accounts only to the owner' do
      snack = create(:expense_account, name: 'おやつ', user: member, parent: food)

      expect(listed).not_to have_key(snack.id)
      # 他のユーザーの子科目があるので、共通の親は削除できない
      expect(listed[food.id]['has_children']).to be(true)

      as_member(:get, '/expense-accounts')
      expect(body.find { |a| a['id'] == snack.id }).to include('common' => false, 'parent_id' => food.id)
      expect(body.map { |a| a['id'] }).to include(food.id, eating_out.id, transport.id)
    end

    it 'forbids a member to create, change or delete a common account' do
      as_member(:post, '/expense-accounts', name: '日用品', common: true)
      expect(response).to have_http_status(:forbidden)
      expect(body).to include('error' => 'common_account_forbidden')
      expect(body['next_token']).to be_present

      as_member(:put, "/expense-accounts/#{transport.id}", name: '交通', parent_id: nil)
      expect(response).to have_http_status(:forbidden)
      expect(transport.reload.name).to eq('交通費')

      as_member(:delete, "/expense-accounts/#{transport.id}")
      expect(response).to have_http_status(:forbidden)
      expect(ExpenseAccount.exists?(transport.id)).to be(true)
    end

    it "does not let a common account have an own parent, or an own account have another user's parent" do
      own = create(:expense_account, name: '趣味', user: user)
      post_account(name: '本', parent_id: own.id, common: true)
      expect(body['error']).to eq('invalid_parent')

      as_member(:post, '/expense-accounts', name: '本', parent_id: own.id)
      expect(response).to have_http_status(:unprocessable_content)
      expect(body['error']).to eq('invalid_parent')
    end

    it 'checks a duplicate name among the visible accounts, and a common name against all own accounts' do
      as_member(:post, '/expense-accounts', name: '外食費', parent_id: food.id)
      expect(body['error']).to eq('duplicate_account_name')

      as_member(:post, '/expense-accounts', name: 'おやつ', parent_id: food.id)
      expect(response).to have_http_status(:created)
      # 他のユーザーは同じ名前の自分だけの科目を作れる
      post_account(name: 'おやつ', parent_id: food.id)
      expect(response).to have_http_status(:created)

      # 誰かの自分だけの科目と同じ名前の共通の科目は作れない
      post_account(name: 'おやつ', parent_id: food.id, common: true)
      expect(body['error']).to eq('duplicate_account_name')
    end

    it 'keeps the same own name of a user unique in the DB' do
      create(:expense_account, name: 'おやつ', user: member, parent: food)

      expect do
        ExpenseAccount.transaction(requires_new: true) do
          create(:expense_account, name: 'おやつ', user: member, parent: food)
        end
      end.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it 'lets the owner use, rename and delete an own account, and returns 404 to others' do
      snack = create(:expense_account, name: 'おやつ', user: member, parent: food)

      spend_on(snack, owner: member, owner_cash: member_cash)
      as_member(:put, "/expense-accounts/#{snack.id}", name: 'お菓子', parent_id: food.id)
      expect(response).to have_http_status(:ok)
      expect(snack.reload.name).to eq('お菓子')

      put_account(snack, name: 'x', parent_id: nil)
      expect(response).to have_http_status(:not_found)

      as_member(:delete, "/expense-accounts/#{snack.id}")
      expect(body['error']).to eq('expense_account_in_use')
    end

    describe 'switching between common and own' do
      it 'makes an own account of the admin common, keeping its journals and own children' do
        hobby = create(:expense_account, name: '趣味', user: user)
        book = create(:expense_account, name: '本', user: user, parent: hobby)
        spend_on(hobby)

        put_account(hobby, name: '趣味', parent_id: nil, common: true)

        expect(response).to have_http_status(:ok)
        expect(hobby.reload.user_id).to be_nil
        expect(book.reload.user_id).to eq(user.id)
        as_member(:get, '/expense-accounts')
        expect(body.find { |a| a['id'] == hobby.id }).to include('common' => true, 'in_use' => true)
      end

      it 'checks the parent and the name when making an account common' do
        own_parent = create(:expense_account, name: '趣味', user: user)
        book = create(:expense_account, name: '本', user: user, parent: own_parent)
        put_account(book, name: '本', parent_id: own_parent.id, common: true)
        expect(body['error']).to eq('invalid_parent')

        create(:expense_account, name: 'おやつ', user: member, parent: food)
        snack = create(:expense_account, name: 'おやつ', user: user, parent: food)
        put_account(snack, name: 'おやつ', parent_id: food.id, common: true)
        expect(body['error']).to eq('duplicate_account_name')
        expect(snack.reload.user_id).to eq(user.id)
      end

      it 'makes a common account own when only the admin uses it' do
        spend_on(transport)

        put_account(transport, name: '交通費', parent_id: nil, common: false)

        expect(response).to have_http_status(:ok)
        expect(transport.reload.user_id).to eq(user.id)
        as_member(:get, '/expense-accounts')
        expect(body.map { |a| a['id'] }).not_to include(transport.id)
      end

      it 'does not make a common account own when another user uses it or it has children of others or common ones' do
        spend_on(transport, owner: member, owner_cash: member_cash)
        put_account(transport, name: '交通費', parent_id: nil, common: false)
        expect(response).to have_http_status(:unprocessable_content)
        expect(body['error']).to eq('expense_account_used_by_others')
        expect(transport.reload.user_id).to be_nil

        put_account(food, name: '食費', parent_id: nil, common: false)
        expect(body['error']).to eq('expense_account_used_by_others')

        Budget.create!(user: member, name: '映画', target_type: 1, expense_account_id: eating_out.id, period_type: 1,
                       start_date: '2026-11-30')
        put_account(eating_out, name: '外食費', parent_id: food.id, common: false)
        expect(body['error']).to eq('expense_account_used_by_others')
      end

      it 'forbids a member to switch, and keeps the account when common is not sent' do
        snack = create(:expense_account, name: 'おやつ', user: member)

        as_member(:put, "/expense-accounts/#{snack.id}", name: 'おやつ', parent_id: nil, common: true)
        expect(response).to have_http_status(:forbidden)
        expect(body['error']).to eq('common_account_forbidden')

        as_member(:put, "/expense-accounts/#{snack.id}", name: 'お菓子', parent_id: nil, common: false)
        expect(response).to have_http_status(:ok)

        put_account(transport, name: '交通', parent_id: nil)
        expect(transport.reload.attributes.values_at('name', 'user_id')).to eq([ '交通', nil ])
      end
    end

    it "rejects another user's own account in a journal" do
      snack = create(:expense_account, name: 'おやつ', user: member)

      expect do
        ActiveRecord::Base.transaction(requires_new: true) { spend_on(snack) }
      end.to raise_error(Journals::InsertJournalEntry::AccountNotFound)
    end
  end
end
