# 仕訳取得（1 件）API

認証済みユーザーの仕訳を 1 件取得する REST API。修正画面の初期値に使う

---

## Endpoint

```text
GET /journals/{id}
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 認証済みユーザーの仕訳のみ返す。他ユーザーの仕訳は、存在しない仕訳と同じ 404 を返す
- 参照のみの API なので本文に `next_token` は含めない。新しいトークンはレスポンスヘッダ `X-Next-Token` で返す

## Request

### Headers
| Name          | Required | Description    |
| ------------- | -------- | -------------- |
| Authorization | Yes      | Bearer {token} |

### Path
| Name | Required | Description |
| ---- | -------- | ----------- |
| id   | Yes      | 仕訳の ID（1 以上の整数） |

## Response

### Success (200 OK)

形は [仕訳一覧 API](journals.md) の `journals` の 1 件と同じ。

```json
{
  "id": 14,
  "journal_date": "2026-10-20",
  "store_name": "Aquavit 001",
  "subtotal_discount_value": null,
  "subtotal_discount_unit": null,
  "total_discount": null,
  "debits": [
    { "element_type": 5, "account_id": 7, "account_name": "外食", "asset_type": null, "item_name": "バー", "amount": 3300, "tax_rate": 10, "tax_excluded_amount": 3000, "discount_value": null, "discount_unit": null, "entered_amount": null, "shares": null, "tags": [] }
  ],
  "credits": [
    { "element_type": 2, "payment_method_type": 3, "account_id": 3, "account_name": "tcard", "amount": 3300, "shares": null, "installment_count": 1, "installment_fee": 0, "revolving": false }
  ],
  "original_journal_id": null,
  "payment_date_overridden": false,
  "installment_number": null,
  "installment_count": null,
  "revolving_payment": false,
  "direct_debit_journal_id": 15,
  "direct_debit_journal_ids": [15]
}
```

- 借方の `tax_rate` / `tax_excluded_amount`: 外税のレシートで登録した明細の税率（%）と税抜の金額。内税の明細は `null`。消費税は `amount - tax_excluded_amount`
- 値引き（M37）: 借方の `discount_value` / `discount_unit` は明細ごとの値引き、`entered_amount` は明細に入れた金額（値引きの前。外税のときは税抜）、仕訳の `subtotal_discount_value` / `subtotal_discount_unit` は小計からの値引き（税の前）、`total_discount` は合計からの値引き（税の後。円）。お買い物登録で入れた値で、`discount_unit` などは `"yen"` か `"percent"`。値引きの無い仕訳・明細は `null`。`amount` は値引きのあとの金額
- `asset_type`（借方）: 資産の明細の口座の種別（6 = 立替金など）。資産以外の明細は `null`
- `shares`: 株の銘柄の株数（借方は開始残高・買い、貸方は売り。[株の売買 API](stock_trades.md)）。それ以外の明細は `null`
- 分割払い（M49）の項目（貸方の `installment_count` / `installment_fee`、仕訳の `installment_number` / `installment_count` / `direct_debit_journal_ids`）とリボ払い（M50）の項目（貸方の `revolving`、仕訳の `revolving_payment`）は[仕訳一覧 API](journals.md) と同じ

### Not Found (404 Not Found)

```json
{
  "error": "journal_not_found"
}
```

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
