# frozen_string_literal: true

module Loans
  # ローン（M54）の追加・変更・削除。負債科目（借入金）・設定・返済条件・開始残高の仕訳を、いつも一緒に扱う
  class LoansService
    class NotFound < StandardError; end
    class InUse < StandardError; end
    class DuplicateName < StandardError; end
    class BankAccountNotFound < StandardError; end
    class ExpenseAccountNotFound < StandardError; end
    # 登録した返済と合わない（残りの元金が登録した元金より少ない、登録した回が期間から外れる）
    class ConflictsWithPayments < StandardError; end

    def initialize(repository: Repository.new)
      @repository = repository
    end

    # @param form [LoanForm] 検証済みのもの
    def create!(user:, form:)
      Loan.transaction do
        check_name!(user, form.name)
        settings = settings_of(user, form)

        account = user.liability_accounts.create!(name: form.name, liability_type: :loan)
        journal_id = @repository.create_opening_journal!(
          journal_date: form.opening_on, liability_account_id: account.id, amount: form.principal, user_id: user.id
        )
        loan = user.loans.create!(liability_account: account, opening_journal_id: journal_id, **settings)
        replace_terms!(loan, form)
        loan
      end
    end

    # 登録した返済の仕訳は変えない。残りの予定だけが変わる
    def update!(user:, id:, form:)
      Loan.transaction do
        loan = find!(user, id)
        account = loan.liability_account
        check_name!(user, form.name, except: account)
        settings = settings_of(user, form)
        check_payments!(loan, form)

        account.update!(name: form.name)
        loan.update!(settings)
        update_opening_journal!(loan, form)
        replace_terms!(loan, form)
        loan
      end
    end

    # 返済を登録したローンは消せない（先に返済の仕訳を消す）。開始残高の仕訳も一緒に消す
    def destroy!(user:, id:)
      Loan.transaction do
        loan = find!(user, id)
        raise InUse if loan.loan_payments.exists?

        account = loan.liability_account
        journal_id = loan.opening_journal_id
        loan.destroy!
        Journals::DeleteJournal.new.delete!(journal_id: journal_id, user_id: user.id)

        used = Accounts::AccountUsage.used(element_type: ElementType::LIABILITIES, ids: [ account.id ], user_id: user.id)
        raise InUse if used.include?(account.id)

        account.destroy!
      end
    end

    private

    # 他ユーザーのローンと存在しないローンは区別しない。同時に変更・登録されないよう、行をロックする
    def find!(user, id)
      user.loans.lock.find_by(id: id) || raise(NotFound)
    end

    # 名前は、本人の負債科目の中で重ならないようにする
    def check_name!(user, name, except: nil)
      raise DuplicateName if user.liability_accounts.where(name: name).where.not(id: except&.id).exists?
    end

    def settings_of(user, form)
      bank_account = user.asset_accounts.deposit.find_by(id: form.bank_account_id) || raise(BankAccountNotFound)
      expense_account = ExpenseAccount.available_to(user).find_by(id: form.interest_expense_account_id) || raise(ExpenseAccountNotFound)

      {
        bank_account: bank_account, interest_expense_account: expense_account, payment_day: form.payment_day,
        first_payment_month: form.first_month, payment_count: form.payment_count
      }
    end

    def check_payments!(loan, form)
      payments = @repository.payments(loan: loan)
      last_month = form.first_month >> (form.payment_count - 1)

      raise ConflictsWithPayments if form.principal < payments.sum(&:principal)
      raise ConflictsWithPayments unless payments.all? { |payment| payment.payment_month.between?(form.first_month, last_month) }
    end

    def update_opening_journal!(loan, form)
      journal = loan.opening_journal
      journal.update!(journal_dt: form.opening_on, store_name: form.name)
      # amount は値オブジェクトの型で読み書きしているので、SQL で書く
      journal.debits.update_all([ "amount = ?", form.principal ])
      journal.credits.update_all([ "amount = ?", form.principal ])
    end

    def replace_terms!(loan, form)
      LoanTerm.where(loan_id: loan.id).delete_all
      form.term_attributes.each { |attributes| LoanTerm.create!(loan: loan, **attributes) }
    end
  end
end
