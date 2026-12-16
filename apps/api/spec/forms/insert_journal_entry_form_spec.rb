# spec/forms/insert_journal_entry_form_spec.rb

require 'rails_helper'

RSpec.describe InsertJournalEntryForm do
  # インスタンス化のテスト用。エラーが起きないことを前提とする箇所で使用
  subject(:form) { described_class.new(json_string) }

  let(:date)       { '2026-07-19' }
  let(:store_name) { 'ピザーラ' }

  let(:debits) do
    [
      {
        element_type: 5,
        account_id: 10051,
        amount: 1000,
        item_name: 'ピザ'
      }
    ]
  end

  let(:credits) do
    [
      {
        element_type: 1,
        payment_method_type: 1,
        account_id: 5,
        amount: 1000
      }
    ]
  end

  # テスト用のJSON文字列を動的に生成
  let(:json_string) do
    {
      date: date,
      store_name: store_name,
      debits: debits,
      credits: credits
    }.to_json
  end

  describe 'initialization and validations' do
    context 'when all parameters are valid' do
      it 'initializes successfully without raising an error' do
        expect { form }.not_to raise_error
      end

      it 'saves the casted data to validated_data' do
        # 期待通り、自動でDateオブジェクトや独自型に変換されていることを検証
        expect(form.validated_data[:date]).to eq(Date.new(2026, 7, 19))
        expect(form.validated_data).not_to have_key(:user_id)
        expect(form.validated_data[:store_name]).to eq('ピザーラ')

        # 配列の中身が ElementType や Amount に変換されていることを検証
        first_debit = form.validated_data[:debits].first
        expect(first_debit[:element_type]).to be_an(ElementType)
        expect(first_debit[:amount]).to be_an(Amount)

        first_credit = form.validated_data[:credits].first
        expect(first_credit[:element_type]).to be_an(ElementType)
        expect(first_credit[:amount]).to be_an(Amount)
      end
    end

    context 'with invalid JSON format' do
      let(:json_string) { '{ invalid json }' }

      it 'raises an ArgumentError for invalid JSON' do
        expect { described_class.new(json_string) }.to raise_error(
          ArgumentError, 'Invalid JSON format'
        )
      end
    end

    context 'when date is missing' do
      let(:date) { nil }

      it 'raises a validation error' do
        expect { described_class.new(json_string) }.to raise_error(
          ArgumentError, /Validation failed: Date can't be blank/
        )
      end
    end

    context 'when a client still sends user_id' do
      let(:json_string) do
        { date: date, user_id: 999, store_name: store_name, debits: debits, credits: credits }.to_json
      end

      it 'ignores it' do
        expect(form.validated_data).not_to have_key(:user_id)
      end
    end

    context 'when debits is blank' do
      let(:debits) { [] }

      it 'raises a validation error' do
        expect { described_class.new(json_string) }.to raise_error(
          ArgumentError, /Validation failed: Debits can't be blank/
        )
      end
    end

    context 'when credits is blank' do
      let(:credits) { [] }

      it 'raises a validation error' do
        expect { described_class.new(json_string) }.to raise_error(
          ArgumentError, /Validation failed: Credits can't be blank/
        )
      end
    end

    context 'when nested debit elements are invalid' do
      let(:debits) do
        [
          {
            element_type: nil, # 必須エラーかつ型エラーを誘発
            account_id: 10051,
            amount: 1000
          }
        ]
      end

      it 'raises a validation error with index information' do
        expect { described_class.new(json_string) }.to raise_error(ArgumentError) do |error|
          expect(error.message).to match(/Debits\[0\]: Element type must be an ElementType/)
        end
      end
    end

    context 'when nested credit elements are invalid' do
      let(:credits) do
        [
          {
            element_type: 1,
            account_id: 5,
            amount: nil # 必須エラーかつ型エラーを誘発
          }
        ]
      end

      it 'raises a validation error with index information' do
        expect { described_class.new(json_string) }.to raise_error(ArgumentError) do |error|
          expect(error.message).to match(/Credits\[0\]: Amount must be an Amount/)
        end
      end
    end
  end
  # 分割払い（M49）の回数と手数料の合計
  describe 'installments' do
    def form_with(credit)
      described_class.new({ date: date, store_name: store_name, debits: debits, credits: [ credit ] }.to_json)
    end

    let(:card_credit) { { element_type: 2, payment_method_type: 3, account_id: 7, amount: 1000 } }

    it 'accepts a card credit paid in installments with a fee' do
      credit = form_with(card_credit.merge(installment_count: 12, installment_fee: 600)).validated_data[:credits].sole

      expect(credit).to include(installment_count: 12, installment_fee: 600)
    end

    it 'accepts a single payment without the installment fields' do
      expect(form_with(card_credit).validated_data[:credits].sole).to include(installment_count: nil, installment_fee: nil)
    end

    it 'rejects installments on a credit other than a card' do
      expect { form_with(credits.first.merge(installment_count: 3)) }
        .to raise_error(ArgumentError, /Installment count is only for credit card credits/)
    end

    it 'rejects a count out of range or not an integer' do
      [ 0, 61, '3', 2.5 ].each do |count|
        expect { form_with(card_credit.merge(installment_count: count)) }
          .to raise_error(ArgumentError, /Installment count must be an integer between 1 and 60/)
      end
    end

    # リボ払い（M50）の印は、1 回払いのカード払いだけ
    it 'accepts the revolving flag only on a single card payment' do
      expect(form_with(card_credit.merge(revolving: true)).validated_data[:credits].sole).to include(revolving: true)
      expect { form_with(credits.first.merge(revolving: true)) }
        .to raise_error(ArgumentError, /Revolving is only for single credit card payments/)
      expect { form_with(card_credit.merge(revolving: true, installment_count: 3)) }
        .to raise_error(ArgumentError, /Revolving is only for single credit card payments/)
      expect { form_with(card_credit.merge(revolving: 'yes')) }
        .to raise_error(ArgumentError, /Revolving must be true or false/)
    end

    it 'rejects a negative fee and a fee on a single payment' do
      expect { form_with(card_credit.merge(installment_count: 3, installment_fee: -1)) }
        .to raise_error(ArgumentError, /Installment fee must be a non-negative integer/)
      expect { form_with(card_credit.merge(installment_count: 1, installment_fee: 100)) }
        .to raise_error(ArgumentError, /Installment fee must be 0 for a single payment/)
    end
  end
end
