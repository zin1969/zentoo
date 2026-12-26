# frozen_string_literal: true

require 'rails_helper'

# 他の人のデータの総点検（M29）。家族に渡す前に、全部の API について、
# hanako が masa の仕訳・口座・カード・科目・タグ・予算・決まった収支を、見る・変える・消す・仕訳で使う、ができないことを確かめる。
# masa のデータの名前には、すべて secret（masa秘密）を入れる（hanako への応答に出たら漏れている）
RSpec.describe 'User isolation', type: :request do
  around { |example| travel_to(Time.zone.local(2026, 12, 2, 12)) { example.run } }

  let!(:masa) { create(:user, :masa) }
  let!(:hanako) { create(:user, name: 'hanako') }
  let(:secret) { 'masa秘密' }

  # hanako の口座（変更・登録の本文を正しくして、断られる理由が masa のデータだけになるようにする）
  let!(:hanako_cash) { create(:asset_account, :cash, user: hanako) }
  let!(:hanako_bank) { create(:asset_account, :mizuho_tamagawa, user: hanako) }
  let!(:hanako_receivable) { create(:asset_account, :advance_suzuki, user: hanako) }
  let!(:hanako_point) { create(:asset_account, :nanaco_point, user: hanako) }

  # 共通の科目（両方が使える）
  let!(:food) { create(:expense_account, :food, :common) }
  let!(:salary) { create(:revenue_account, :salary, :common) }
  let!(:equity) { create(:equity_account, :original_deposit, :common) }

  # masa のデータ
  let!(:cash) { create(:asset_account, :cash, user: masa, name: "#{secret} 現金") }
  let!(:bank) { create(:asset_account, :mufg_yoga, user: masa, name: "#{secret} 銀行") }
  let!(:securities) { create(:asset_account, :securities, user: masa, name: "#{secret} 証券") }
  let!(:stock) { create(:asset_account, :toyota, user: masa, name: "#{secret} 株") }
  let!(:fund) { create(:asset_account, :nisa, user: masa, name: "#{secret} NISA") }
  let!(:receivable) { create(:asset_account, :advance_tanaka, user: masa, name: "#{secret} 立替金") }
  let!(:point) { create(:asset_account, :nanaco_point, user: masa, name: "#{secret} ポイント") }
  let!(:card) { create(:liability_account, :jal, user: masa, name: "#{secret} カード") }
  let!(:card_setting) { create(:credit_card, user: masa, liability_account: card, bank_account: bank) }
  let!(:own_expense) { create(:expense_account, user: masa, name: "#{secret} おやつ", parent: food) }
  let!(:own_revenue) { create(:revenue_account, user: masa, name: "#{secret} お小遣い") }
  let!(:tag) { create(:tag, user: masa, name: "#{secret} タグ") }
  let!(:recurring) do
    create(:recurring_entry, user: masa, name: "#{secret} 家賃", store_name: "#{secret} 大家",
                             debit_account_id: own_expense.id, credit_account_id: bank.id)
  end

  # masa の仕訳: 自分だけの科目・タグを使い、カードで払う（引き落とし仕訳もできる）
  let!(:journal_id) do
    Journals::InsertJournalEntry.new.insert_journal_entry!(journal_data: {
      date: '2026-11-20', store_name: "#{secret} 店", user_id: masa.id,
      debits: [ { element_type: 5, account_id: own_expense.id, item_name: "#{secret} パン", amount: 300, tag_ids: [ tag.id ] } ],
      credits: [ { element_type: 2, payment_method_type: 3, account_id: card.id, amount: 300 } ]
    })
  end
  let(:direct_debit_id) { DirectDebitJournal.find_by!(user_id: masa.id).direct_debit_id }

  let!(:budget_id) do
    post '/budgets', params: { name: "#{secret} 予算", target_type: 1, expense_account_id: own_expense.id,
                               period_type: 1, amount: 7_000, excluded_tag_ids: [ tag.id ] }.to_json,
                     headers: headers_of(masa)
    expect(response).to have_http_status(:created)
    JSON.parse(response.body)['id']
  end

  def headers_of(user)
    { 'Authorization' => "Bearer #{TokenManager.new.issue_next_token(user)}", 'Content-Type' => 'application/json' }
  end

  let(:headers) { headers_of(hanako) }

  # 断られたこと（存在しないものと同じ 404 か、使えない科目の 422）。401・403・500 は総点検の失敗
  def expect_refused
    expect([ 404, 422 ]).to include(response.status), "status #{response.status}: #{response.body}"
  end

  def expect_no_secret
    expect(response).to have_http_status(:ok), "status #{response.status}: #{response.body}"
    expect(response.body).not_to include(secret)
  end

  # masa のデータが変わっていない
  def expect_masa_unchanged
    expect(Journal.where(user_id: hanako.id)).to be_empty
    expect(Journal.find(journal_id).store_name).to eq("#{secret} 店")
    expect(Debit.find_by!(journal_id: journal_id).account_id).to eq(own_expense.id)
    expect(DirectDebitJournal.find_by!(user_id: masa.id).payment_date_overridden).to be(false)
    expect(masa.asset_accounts.count).to eq(7)
    expect(masa.liability_accounts.sole.name).to eq("#{secret} カード")
    expect(CreditCard.find(card_setting.id).bank_account_id).to eq(bank.id)
    expect(ExpenseAccount.find(own_expense.id).name).to eq("#{secret} おやつ")
    expect(RevenueAccount.find(own_revenue.id).name).to eq("#{secret} お小遣い")
    expect(Tag.find(tag.id).name).to eq("#{secret} タグ")
    expect(RecurringEntry.find(recurring.id).name).to eq("#{secret} 家賃")
    expect(RecurringEntryOccurrence.count).to eq(0)
    expect(Budget.find(budget_id).name).to eq("#{secret} 予算")
  end

  describe 'lists and reports' do
    it 'shows none of the data of masa' do
      [
        [ '/journals', { from: '2026-11-01', to: '2026-12-31' } ],
        [ '/journals', { q: secret } ],
        [ '/journals', { element_type: 5, account_id: own_expense.id } ],
        [ '/journals', { element_type: 5, account_id: food.id } ],
        [ '/journals', { element_type: 1, account_id: bank.id } ],
        [ '/journals', { tag_id: tag.id } ],
        [ '/account-balances', { date: '2026-12-31' } ],
        [ '/monthly-expenses', { month: '2026-11' } ],
        [ '/monthly-expenses', { month: '2026-12' } ],
        [ '/uncategorized-expenses', {} ],
        [ '/stock-holdings', { date: '2026-12-31' } ],
        [ '/budget-reports', { date: '2026-11-25' } ],
        [ '/card-usages', { date: '2026-11-25' } ],
        [ '/card-installments', {} ],
        [ '/card-revolvings', {} ],
        [ '/pay-later-bills', {} ],
        [ '/pay-later-services', {} ],
        [ '/loans', {} ],
        [ '/asset-accounts', {} ],
        [ '/liability-accounts', {} ],
        [ '/credit-cards', {} ],
        [ '/expense-accounts', {} ],
        [ '/revenue-accounts', {} ],
        [ '/tags', {} ],
        [ '/recurring-entries', {} ],
        [ '/recurring-entries/pending', {} ],
        [ '/budgets', {} ],
        [ '/fund-purchases/latest', {} ],
        [ '/me', {} ]
      ].each do |path, params|
        get path, params: params, headers: headers
        expect_no_secret
      end
    end

    it 'refuses to show the journal, ledger, tag report and budget periods of masa' do
      get "/journals/#{journal_id}", headers: headers
      expect(response).to have_http_status(:not_found)

      get "/journals/#{direct_debit_id}", headers: headers
      expect(response).to have_http_status(:not_found)

      get "/bank-account-ledgers/#{bank.id}", params: { from: '2026-11-01', to: '2026-12-31' }, headers: headers
      expect(response).to have_http_status(:not_found)

      get "/tag-reports/#{tag.id}", params: { year: 2026 }, headers: headers
      expect(response).to have_http_status(:not_found)

      get "/tag-reports/#{tag.id}/items", params: { month: '2026-11' }, headers: headers
      expect(response).to have_http_status(:not_found)

      get "/budgets/#{budget_id}/periods", params: { year: 2026 }, headers: headers
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'changing and deleting' do
    it 'refuses to change or delete the accounts, cards, tags, budgets and recurring entries of masa' do
      put "/asset-accounts/#{bank.id}", params: { name: 'hanako', asset_type: 2 }.to_json, headers: headers
      expect_refused
      delete "/asset-accounts/#{fund.id}", headers: headers
      expect_refused

      put "/credit-cards/#{card.id}", params: { name: 'hanako', cutoff_day: 1, payment_day: 2, bank_account_id: hanako_bank.id }.to_json,
                                      headers: headers
      expect_refused
      delete "/credit-cards/#{card.id}", headers: headers
      expect_refused

      put "/expense-accounts/#{own_expense.id}", params: { name: 'hanako', parent_id: nil }.to_json, headers: headers
      expect_refused
      delete "/expense-accounts/#{own_expense.id}", headers: headers
      expect_refused
      put "/revenue-accounts/#{own_revenue.id}", params: { name: 'hanako', parent_id: nil }.to_json, headers: headers
      expect_refused
      delete "/revenue-accounts/#{own_revenue.id}", headers: headers
      expect_refused

      put "/tags/#{tag.id}", params: { name: 'hanako' }.to_json, headers: headers
      expect_refused
      delete "/tags/#{tag.id}", headers: headers
      expect_refused

      put "/budgets/#{budget_id}", params: { name: 'hanako', target_type: 1, expense_account_id: food.id,
                                             period_type: 1, amount: 1 }.to_json, headers: headers
      expect_refused
      delete "/budgets/#{budget_id}", headers: headers
      expect_refused

      put "/recurring-entries/#{recurring.id}", params: {
        name: 'hanako', kind: 1, store_name: 'hanako', item_name: '', amount: 100, debit_account_id: food.id,
        credit_element_type: 1, credit_account_id: hanako_bank.id, interval_unit: 1, interval_count: 1, day_of_month: 27,
        weekday: nil, start_date: '2026-12-01', end_date: nil
      }.to_json, headers: headers
      expect_refused
      delete "/recurring-entries/#{recurring.id}", headers: headers
      expect_refused
      post "/recurring-entries/#{recurring.id}/occurrences", params: { scheduled_date: '2026-11-27', amount: 1 }.to_json,
                                                              headers: headers
      expect_refused
      post "/recurring-entries/#{recurring.id}/skips", params: { scheduled_date: '2026-11-27' }.to_json, headers: headers
      expect_refused

      expect_masa_unchanged
    end

    it 'refuses to change or delete the journals of masa' do
      put "/journal-entries/#{journal_id}", params: {
        date: '2026-11-20', store_name: 'hanako',
        debits: [ { element_type: 5, account_id: food.id, amount: 1 } ],
        credits: [ { element_type: 1, payment_method_type: 1, account_id: hanako_cash.id, amount: 1 } ]
      }.to_json, headers: headers
      expect_refused

      put "/income-journals/#{journal_id}", params: { journal_date: '2026-11-20', asset_account_id: hanako_bank.id,
                                                      revenue_account_id: salary.id, amount: 1 }.to_json, headers: headers
      expect_refused

      put "/transfer-journals/#{journal_id}", params: { journal_date: '2026-11-20', from_type: 'asset', from_account_id: hanako_bank.id,
                                                        to_account_id: hanako_cash.id, amount: 1 }.to_json, headers: headers
      expect_refused

      put "/settlement-journals/#{journal_id}", params: { journal_date: '2026-11-20', receivable_account_id: hanako_receivable.id,
                                                          settled_amount: 1, received_amount: 1, to_account_id: hanako_cash.id }.to_json,
                                                headers: headers
      expect_refused

      put "/direct-debit-journals/#{direct_debit_id}", params: { payment_date: '2026-12-31' }.to_json, headers: headers
      expect_refused

      delete "/journals/#{journal_id}", headers: headers
      expect_refused

      expect_masa_unchanged
    end
  end

  # hanako が自分の口座で、masa の口座・カード・科目・タグを相手にして登録しようとする
  describe 'using the data of masa in new journals and settings' do
    it 'refuses the accounts, cards, tags and own accounts of masa' do
      shopping = lambda do |debit, credit|
        post '/journal-entries', params: { date: '2026-12-01', store_name: 'hanako', debits: [ debit ], credits: [ credit ] }.to_json,
                                 headers: headers
        expect_refused
      end
      hanako_pays = { element_type: 1, payment_method_type: 1, account_id: hanako_cash.id, amount: 100 }
      shopping.call({ element_type: 5, account_id: own_expense.id, amount: 100 }, hanako_pays)
      shopping.call({ element_type: 5, account_id: food.id, amount: 100, tag_ids: [ tag.id ] }, hanako_pays)
      shopping.call({ element_type: 1, account_id: receivable.id, amount: 100 }, hanako_pays)
      shopping.call({ element_type: 5, account_id: food.id, amount: 100 },
                    { element_type: 1, payment_method_type: 1, account_id: cash.id, amount: 100 })
      shopping.call({ element_type: 5, account_id: food.id, amount: 100 },
                    { element_type: 2, payment_method_type: 3, account_id: card.id, amount: 100 })

      # お買い物でもらったポイント（M33）: masa のポイントの口座と、masa だけの収益科目
      earn_points = lambda do |point_account, revenue_account|
        post '/journal-entries', params: {
          date: '2026-12-01', store_name: 'hanako',
          debits: [ { element_type: 5, account_id: food.id, amount: 100 },
                    { element_type: 1, account_id: point_account.id, amount: 10 } ],
          credits: [ hanako_pays, { element_type: 4, payment_method_type: 0, account_id: revenue_account.id, amount: 10 } ]
        }.to_json, headers: headers
        expect_refused
      end
      earn_points.call(point, salary)
      earn_points.call(hanako_point, own_revenue)

      post '/income-journals', params: { journal_date: '2026-12-01', asset_account_id: bank.id, revenue_account_id: salary.id,
                                         amount: 100 }.to_json, headers: headers
      expect_refused
      post '/income-journals', params: { journal_date: '2026-12-01', asset_account_id: hanako_bank.id,
                                         revenue_account_id: own_revenue.id, amount: 100 }.to_json, headers: headers
      expect_refused

      post '/transfer-journals', params: { journal_date: '2026-12-01', from_type: 'asset', from_account_id: bank.id,
                                           to_account_id: hanako_cash.id, amount: 100 }.to_json, headers: headers
      expect_refused
      post '/transfer-journals', params: { journal_date: '2026-12-01', from_type: 'asset', from_account_id: hanako_bank.id,
                                           to_account_id: cash.id, amount: 100 }.to_json, headers: headers
      expect_refused
      post '/transfer-journals', params: { journal_date: '2026-12-01', from_type: 'liability', from_account_id: card.id,
                                           to_account_id: hanako_cash.id, amount: 100 }.to_json, headers: headers
      expect_refused

      post '/cash-deposit-journals', params: { journal_date: '2026-12-01', bank_account_id: bank.id, amount: 100 }.to_json,
                                     headers: headers
      expect_refused

      post '/asset-opening-journals', params: { journal_date: '2026-12-01', asset_type: 2, asset_account_id: bank.id,
                                                amount: 100 }.to_json, headers: headers
      expect_refused
      post '/liability-opening-journals', params: { journal_date: '2026-12-01', liability_account_id: card.id, amount: 100,
                                                    payment_date: '2026-12-10' }.to_json, headers: headers
      expect_refused

      post '/stock-trades', params: { trade_type: 'buy', journal_date: '2026-12-01', stock_account_id: stock.id,
                                      securities_account_id: securities.id, shares: 1, amount: 100 }.to_json, headers: headers
      expect_refused
      post '/fund-purchases', params: { journal_date: '2026-12-01', from_account_id: hanako_bank.id,
                                        purchases: [ { account_id: fund.id, amount: 100 } ] }.to_json, headers: headers
      expect_refused

      post '/settlement-journals', params: { journal_date: '2026-12-01', receivable_account_id: receivable.id,
                                             settled_amount: 100, received_amount: 100, to_account_id: hanako_cash.id }.to_json,
                                   headers: headers
      expect_refused

      expect_masa_unchanged
    end

    it 'refuses the data of masa in cards, accounts, budgets and recurring entries' do
      post '/credit-cards', params: { name: 'hanako カード', cutoff_day: 15, payment_day: 10, bank_account_id: bank.id }.to_json,
                            headers: headers
      expect_refused

      post '/expense-accounts', params: { name: 'hanako 科目', parent_id: own_expense.id }.to_json, headers: headers
      expect_refused
      post '/expense-accounts', params: { name: 'hanako 科目', parent_id: food.id, common: true }.to_json, headers: headers
      expect(response).to have_http_status(:forbidden)

      post '/budgets', params: { name: 'hanako', target_type: 1, expense_account_id: own_expense.id, period_type: 1,
                                 amount: 100 }.to_json, headers: headers
      expect_refused
      post '/budgets', params: { name: 'hanako', target_type: 2, tag_id: tag.id, period_type: 1, amount: 100 }.to_json,
                       headers: headers
      expect_refused
      post '/budgets', params: { name: 'hanako', target_type: 1, expense_account_id: food.id, period_type: 1, amount: 100,
                                 excluded_tag_ids: [ tag.id ] }.to_json, headers: headers
      expect_refused

      recurring_params = { name: 'hanako', kind: 1, store_name: 'hanako', item_name: '', amount: 100,
                           debit_account_id: food.id, credit_element_type: 1, credit_account_id: hanako_bank.id,
                           interval_unit: 1, interval_count: 1, day_of_month: 27, weekday: nil,
                           start_date: '2026-12-01', end_date: nil }
      post '/recurring-entries', params: recurring_params.merge(debit_account_id: own_expense.id).to_json, headers: headers
      expect_refused
      post '/recurring-entries', params: recurring_params.merge(credit_account_id: bank.id).to_json, headers: headers
      expect_refused
      post '/recurring-entries', params: recurring_params.merge(credit_element_type: 2, credit_account_id: card.id).to_json,
                                 headers: headers
      expect_refused

      expect(hanako.reload.liability_accounts).to be_empty
      expect(hanako.expense_accounts).to be_empty
      expect(hanako.budgets).to be_empty
      expect(hanako.recurring_entries).to be_empty
      expect_masa_unchanged
    end
  end
end
