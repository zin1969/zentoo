# カードの週ごとの使用額 API

週（月曜〜日曜）ごとに、クレジットカードで払った額を、引き落とし口座ごと・カードごとに返す REST API（M24）。

---

## Endpoint

```text
GET /card-usages?date=2026-11-26
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 本人のカードだけを返す
- 参照のみの API なので本文に `next_token` は含めず、新しいトークンはレスポンスヘッダ `X-Next-Token` で返す

## Request

### Query
| Name | Required | Description |
| ---- | -------- | ----------- |
| date | No       | 週の中の日付（`YYYY-MM-DD`）。その週の月曜〜日曜を見る。省略すると今日（日本時間）の週 |

## Response

### Success (200 OK)

```json
{
  "week_start": "2026-11-23",
  "week_end": "2026-11-29",
  "banks": [
    {
      "account_id": 2, "account_name": "三菱UFJ銀行 用賀出張所", "amount": 5500,
      "cards": [
        { "account_id": 3, "account_name": "tcard", "amount": 3500 },
        { "account_id": 4, "account_name": "JAL", "amount": 2000 }
      ]
    },
    {
      "account_id": 5, "account_name": "みずほ銀行 玉川支店", "amount": 1000,
      "cards": [{ "account_id": 6, "account_name": "PayPay", "amount": 1000 }]
    }
  ],
  "total": 6500
}
```

- 使用額は DB 関数 `get_card_usage` で、その週の日付（買った日）の、貸方がクレジットカードの明細の合計（お買い物・電子マネーへのチャージ）。開始負債（それまでの未払い）は入れない。カードの引き落とし日ではなく、買った日で数える
- `banks`: 引き落とし口座ごとの小計（`amount`）と、その口座から引き落とされるカード。口座の ID 順で、カードは ID 順。引き落とし設定の無いカードは、`account_id` が `null` の行にまとめて最後に出す。使っていないカードも 0 で出す
- `paid_by_cards`: 引き落とし先がカードのカード（M53。キャリア決済など）を、払うカードごとにまとめたもの（`payment_card_id`・`payment_card_name`・`amount`・`cards`）。`banks` には入らない。使用額は買った日の週に入り、払うカードには、請求された日の週に請求の額が入る
- `total`: 全カードの合計
- カードの `account_id` は負債科目の ID なので、[仕訳一覧 API](journals.md) の `element_type=2&account_id=...` で、そのカードの仕訳を探せる

### Validation Error (422 Unprocessable Entity)

```json
{
  "errors": ["Date must be a date (YYYY-MM-DD)"]
}
```

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
