# frozen_string_literal: true

module Journals
  # 仕訳一覧・仕訳 1 件の API で、仕訳を同じ形の JSON にする
  module JournalPresenter
    module_function

    def present(journal, result)
      # この仕訳が引き落とし仕訳の場合の、元のカード払い仕訳との紐付け
      direct_debit_link = result.direct_debit_links.find { |link| link.direct_debit_id == journal.id }
      # この仕訳がカード払いの場合の、引き落とし仕訳との紐付け（分割払いでは回数分。何回目の順、同じなら ID の順）
      original_links = result.direct_debit_links
        .select { |link| link.original_id == journal.id }
        .sort_by { |link| [ link.installment_number || 0, link.direct_debit_id ] }

      {
        id: journal.id,
        journal_date: journal.journal_dt,
        store_name: journal.store_name,
        # お買い物登録で入れたレシート全体の値引き（M37）。小計から（税の前。円か %）と、合計から（税の後。円）。無ければ null。
        # 明細の amount は値引きのあとの額
        subtotal_discount_value: journal.subtotal_discount_value,
        subtotal_discount_unit: journal.subtotal_discount_unit,
        total_discount: journal.total_discount,
        debits: journal.debits.sort_by(&:id).map do |debit|
          {
            element_type: debit.element_type.to_i,
            account_id: debit.account_id,
            account_name: account_name(result, debit),
            # 資産の明細の口座の種別（6 = 立替金など）。資産以外の明細は null
            asset_type: asset_type(result, debit),
            item_name: debit.item_name,
            amount: debit.amount.to_i,
            # 外税のレシートで登録した明細の税率（%）と税抜の金額。内税の明細は null。消費税は amount - tax_excluded_amount
            tax_rate: debit.tax_rate,
            tax_excluded_amount: debit.tax_excluded_amount,
            # お買い物登録で入れた明細ごとの値引き（円か %、その数）。無ければ null。amount は値引きのあと
            discount_value: debit.discount_value,
            discount_unit: debit.discount_unit,
            # 値引きのある仕訳で、明細に入れた金額（値引きの前。外税のときは税抜）。無ければ null
            entered_amount: debit.entered_amount,
            # 株の銘柄の株数（開始残高・買い）。それ以外の明細は null
            shares: debit.shares,
            # 明細に付いているタグ（お買い物の費用の明細だけ）
            tags: debit.tags.sort_by(&:id).map { |tag| { id: tag.id, name: tag.name } }
          }
        end,
        credits: journal.credits.sort_by(&:id).map do |credit|
          {
            element_type: credit.element_type.to_i,
            payment_method_type: credit.payment_method_type,
            account_id: credit.account_id,
            account_name: account_name(result, credit),
            amount: credit.amount.to_i,
            # 株の銘柄の株数（売り）。それ以外の明細は null
            shares: credit.shares,
            # 分割払い（M49）の回数と手数料の合計。1 回払いは 1 と 0
            installment_count: credit.installment_count,
            installment_fee: credit.installment_fee,
            # リボ払い（M50）にしたカード払い（あとからリボ・リボの開始残高）
            revolving: credit.revolving,
            # 請求書の後払い（M52）の払う期日と、払った登録の仕訳の ID（まだ払っていなければ null）。後払い以外は null
            due_date: credit.due_date,
            pay_later_paid_journal_id: credit.pay_later_paid_journal_id,
            # 引き落とし先がカードのカード（M53。キャリア決済など）での払い。分割・リボにできない
            paid_by_card: credit.element_type.to_i == ElementType::LIABILITIES &&
                          result.paid_by_card_ids.include?(credit.account_id)
          }
        end,
        # この仕訳が引き落とし仕訳の場合、元のカード払い仕訳の ID
        original_journal_id: direct_debit_link&.original_id,
        # 引き落とし仕訳の日付を手で変えたか（引き落とし仕訳以外は false）
        payment_date_overridden: direct_debit_link&.payment_date_overridden || false,
        # 分割払いの引き落とし仕訳の場合、何回目か・何回払いか（それ以外は null）
        installment_number: direct_debit_link&.installment_number,
        installment_count: direct_debit_link&.installment_count,
        # リボ払いの毎月の引き落とし（M50）の仕訳か
        revolving_payment: result.revolving_payment_ids.include?(journal.id),
        # 請求書の後払い（M52）を払った登録の仕訳か
        pay_later_payment: result.pay_later_payment_ids.include?(journal.id),
        # ローンの毎月の返済（M54）の仕訳か。直せない（消して登録し直す）
        loan_payment: result.loan_payment_ids.include?(journal.id),
        # この仕訳がカード払いの場合、引き落とし仕訳の ID（分割払いでは 1 回目）
        direct_debit_journal_id: original_links.first&.direct_debit_id,
        # この仕訳がカード払いの場合、引き落とし仕訳の ID の全部（分割払いでは何回目の順）
        direct_debit_journal_ids: original_links.map(&:direct_debit_id)
      }
    end

    def asset_type(result, entry)
      return nil unless entry.element_type.to_i == ElementType::ASSETS

      result.asset_types[entry.account_id]
    end

    def account_name(result, entry)
      result.account_names[[ entry.element_type.to_i, entry.account_id ]]
    end
  end
end
