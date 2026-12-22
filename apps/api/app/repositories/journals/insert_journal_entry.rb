# frozen_string_literal: true

module Journals
  class InsertJournalEntry
    class UnbalancedJournal < StandardError; end
    class AccountNotFound < StandardError; end
    class CreditCardSettingNotFound < StandardError; end
    class TagNotFound < StandardError; end
    class TagsOnlyForExpenseDebits < StandardError; end
    class TaxOnlyForExpenseDebits < StandardError; end
    class DiscountsOnlyForExpenseDebits < StandardError; end
    class EarnedPointsMismatch < StandardError; end
    class InvalidInstallment < StandardError; end
    class InstallmentFeeAccountNotFound < StandardError; end
    class RevolvingNotSet < StandardError; end
    class PayLaterSettingNotFound < StandardError; end
    class InvalidDueDate < StandardError; end

    def initialize(base: ActiveRecord::Base)
      @base = base
      @connection = base.connection
    end

    # 仕訳を登録する
    #
    # @param journal_data [json]
    def insert_journal_entry!(
      journal_data:
    )
      sql = "SELECT insert_journal_entry(?::JSONB)"
      sanitized_sql = @base.sanitize_sql_array([ sql, journal_data.to_json ])

      @connection.select_value(sanitized_sql)
    rescue ActiveRecord::StatementInvalid => e
      raise map_exception(e)
    end

    private

    def map_exception(error)
      case error.cause&.message
      # 「account not found」より先に見る（手数料の科目が無いときの文言にも含まれるため）
      when /installment fee expense account not found/
        InstallmentFeeAccountNotFound.new
      when /credit_installment|card paid by card cannot be installments/
        InvalidInstallment.new
      # リボ払い（M50）にしたカード払いを、リボの設定の無いカードに変えた
      when /revolving not set for card|credit_revolving/
        RevolvingNotSet.new
      # 請求書の後払い（M52）
      when /pay_later setting not found/
        PayLaterSettingNotFound.new
      when /pay later due date before journal date|credit_pay_later/
        InvalidDueDate.new
      when /unbalance debit and credit/
        UnbalancedJournal.new
      when /account not found/
        AccountNotFound.new
      when /credit_card setting not found/
        CreditCardSettingNotFound.new
      when /tag not found/
        TagNotFound.new
      when /tags are only for expense debits/
        TagsOnlyForExpenseDebits.new
      when /tax is only for expense debits/
        TaxOnlyForExpenseDebits.new
      when /discounts are only for expense debits/
        DiscountsOnlyForExpenseDebits.new
      when /earned points must match revenue/
        EarnedPointsMismatch.new
      else
        error
      end
    end
  end
end
