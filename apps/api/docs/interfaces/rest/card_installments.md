# カードの分割払いの残り API

引き落としが残っているカードの分割払いを、お買い物ごとに返す REST API（M49）。

---

## Endpoint

```text
GET /card-installments
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 本人の分割払いだけを返す
- 参照のみの API なので本文に `next_token` は含めず、新しいトークンはレスポンスヘッダ `X-Next-Token` で返す

## Request

パラメータは無い。

## Response

### Success (200 OK)

```json
{
  "today": "2026-11-27",
  "remaining_principal_total": 100000,
  "remaining_fee_total": 5000,
  "items": [
    {
      "original_journal_id": 21,
      "journal_date": "2026-10-05",
      "store_name": "家電店",
      "item_names": "パソコン",
      "card": { "account_id": 3, "account_name": "tcard" },
      "installment_count": 12,
      "principal": 120000,
      "fee": 6000,
      "paid_count": 2,
      "remaining_count": 10,
      "remaining_principal": 100000,
      "remaining_fee": 5000,
      "next_payment_date": "2026-12-28",
      "last_payment_date": "2027-09-27"
    }
  ]
}
```

- 分割払いは、[仕訳の登録 API](journal_entries.md) でカード払いの貸方に `installment_count`（2 回以上）を入れたもの。引き落とし仕訳が回数分ある
- 今日（日本時間）までの日付の回を払い済みとし、今日より後の回があるものだけを返す（1 回払いと、払い終わった分割払いは出さない）。次の引き落とし日の順
- `principal` / `fee`: 元金と手数料の合計。`remaining_principal` / `remaining_fee`: 今日より後の回の元金と手数料
- `item_names`: お買い物の明細の品目名（カンマ区切り）
- `card.account_id` は負債科目の ID なので、[仕訳一覧 API](journals.md) の `element_type=2&account_id=...` で、そのカードの仕訳を探せる
- 引き落とし日を手で変えた回は、変えた日で数える

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
