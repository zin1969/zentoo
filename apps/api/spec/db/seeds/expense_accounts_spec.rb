# frozen_string_literal: true

require "rails_helper"

RSpec.describe "db/seeds/expense_accounts.rb" do
  def seed
    load Rails.root.join("db/seeds/expense_accounts.rb")
  end

  it "creates the top-level accounts of db/data/expense_accounts.yml with no dummy root account" do
    seed

    expect(ExpenseAccount.where(name: "root")).to be_empty
    expect(ExpenseAccount.where(parent_id: nil).order(:id).pluck(:name)).to eq(
      Maintenance::ImportExpenseAccounts.load_list.map { |node| node[:name] }
    )
    # 株の売りの DB 関数が名前で探す
    expect(ExpenseAccount.where(parent_id: nil, name: "株式売却損")).to exist
  end

  it "puts the sub accounts under their top-level account" do
    seed

    expect(ExpenseAccount.find_by!(name: "外食・カフェ").parent.name).to eq("食費")
    expect(ExpenseAccount.find_by!(name: "漫画").parent.name).to eq("書籍・メディア")
    expect(ExpenseAccount.find_by!(name: "電気").parent.name).to eq("住居・水道光熱")
  end

  it "makes every account a common account (user_id IS NULL)" do
    seed

    expect(ExpenseAccount.where.not(user_id: nil)).to be_empty
  end

  it "can run repeatedly without creating duplicates" do
    seed

    expect { seed }.not_to change(ExpenseAccount, :count)
  end
end
