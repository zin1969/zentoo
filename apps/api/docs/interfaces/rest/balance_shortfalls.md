# 残高不足 API

認証済みユーザーの預金口座で、残高が引き落とし（などの予定）で足りなくなる日を取得する REST API（M38）。ホームと残高の画面の警告に使う

---

## Endpoint

```text
GET /balance-shortfalls
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 認証済みユーザーの預金口座だけを見る
- 参照のみの API なので本文に `next_token` は含めない。新しいトークンはレスポンスヘッダ `X-Next-Token` で返す

## Request

### Headers
| Name          | Required | Description    |
| ------------- | -------- | -------------- |
| Authorization | Yes      | Bearer {token} |

パラメータは無い。

## 計算のしかた
- 預金口座ごとに、[通帳](bank_account_ledgers.md)と同じ DB 関数 `get_bank_account_ledger` で、今日（日本時間）から「口座の最後の予定日」と「来月末」の遅いほうまでの残高を積み上げる
- 1 日の終わりの残高が最初にマイナスになる日を、その口座の不足として返す。同じ日の入金で足りれば不足にしない
- 昨日までの残高がすでにマイナスなら、今日として返す。今日より前に足りなくなって、もう戻っている不足は返さない
- 登録してある仕訳と、[決まった収支](recurring_entries.md)でまだ登録していない今日以降の予定（給料・家賃など。M40）で計算する。予定の金額は決まった収支の目安の額
- 通帳と同じく、リボ払いの予定（M51）と[ローンの返済](loans.md)の予定（M55）も入れる
- 足りなくなる口座が無ければ、`shortfalls` は空配列
- `shortfalls` は日付の早い順（同じ日は口座の ID 順）

## Response

### Success (200 OK)

```json
{
  "today": "2026-10-20",
  "shortfalls": [
    {
      "account": { "id": 2, "name": "三菱UFJ銀行 用賀出張所" },
      "date": "2026-10-27",
      "balance": -2000,
      "shortfall": 2000,
      "withdrawals": [
        { "row_type": "card_payment", "description": "tcard", "amount": 12000, "card_account_id": 3 }
      ]
    }
  ]
}
```

| Name | Description |
| ---- | ----------- |
| `today` | 今日（日本時間） |
| `account` | 足りなくなる預金口座 |
| `date` | 1 日の終わりの残高が最初にマイナスになる日 |
| `balance` | その日の終わりの残高（マイナス） |
| `shortfall` | 足りない額（`-balance`） |
| `withdrawals` | その日の出金。`row_type` は通帳と同じ（`card_payment` は同じカードの引き落としのまとめ、`journal` は 1 つの仕訳、`recurring` は決まった収支の予定、`revolving` はリボ払いの予定。M51、`loan` はローンの返済の予定。M55）。`description` は摘要（カードの名前か、明細の項目名・店舗名）。`card_account_id` はカードの行・リボの予定の行のカード（負債科目）の ID、それ以外は `null`。昨日までにマイナスになっていて、今日の出金が無いときは空 |

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
