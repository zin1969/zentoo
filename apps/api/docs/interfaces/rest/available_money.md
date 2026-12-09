# 使えるお金 API

認証済みユーザーが、次の給料日まで本当に使えるお金を取得する REST API（M41）。ホームと残高の画面に使う

---

## Endpoint

```text
GET /available-money
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 認証済みユーザーの口座・カード・決まった収支だけを見る
- 参照のみの API なので本文に `next_token` は含めない。新しいトークンはレスポンスヘッダ `X-Next-Token` で返す

## Request

### Headers
| Name          | Required | Description    |
| ------------- | -------- | -------------- |
| Authorization | Yes      | Bearer {token} |

パラメータは無い。

## 計算のしかた
- **使えるお金 = すぐ使えるお金 − 未払いのカード − 期間の終わりまでの決まった支払い**
- 期間: 今日（日本時間）から、次の給料日の前日まで
  - 次の給料日: [決まった収支](recurring_entries.md)の収入で、借方がすぐ使えるお金の口座のもののうち、今日より後で、まだ登録も「今回はなし」もしていない最初の回の日（来月末まで見る）
  - 見つからなければ、今月末まで（`payday` は `null`）
- すぐ使えるお金: 現金・預金・電子マネーの口座の残高の合計。証券・投資・立替金・ポイントは入れない
- 未払いのカード: クレジットカード（カードとして登録してある負債科目）の残高の合計。引き落としがいつでも、全額引く
- 残高は期間の終わりの日の時点（DB 関数 `get_account_balances`）。先の日付で登録してある仕訳も入る。カードの引き落とし仕訳は預金と未払いのカードの両方を減らすので、二重には引かれない
- 決まった支払い: 決まった収支で、今日から期間の終わりまでのまだ登録も「今回はなし」もしていない回（DB 関数 `get_pending_recurring_dates`）のうち、すぐ使えるお金を動かすもの
  - 借方がすぐ使えるお金の口座なら入金、貸方がすぐ使えるお金の口座かカードなら出金
  - すぐ使えるお金どうしの振替（預金 → 電子マネーのチャージなど）は差し引きゼロなので入れない。証券・投資への積立は出金
  - 金額は決まった収支の目安の額
- 1 日あたり = 使えるお金 ÷ 期間の日数（今日を含む）。円未満は切り捨て。使えるお金がマイナスなら `null`

## Response

### Success (200 OK)

```json
{
  "today": "2026-10-20",
  "payday": "2026-10-25",
  "end_date": "2026-10-24",
  "days": 5,
  "available": 87500,
  "per_day": 17500,
  "spendable": {
    "total": 107000,
    "accounts": [
      { "id": 1, "name": "現金", "asset_type": "cash", "balance": 5000 },
      { "id": 2, "name": "三菱UFJ銀行 用賀出張所", "asset_type": "deposit", "balance": 100000 },
      { "id": 3, "name": "Suica", "asset_type": "e_money", "balance": 2000 }
    ]
  },
  "cards": {
    "total": 8000,
    "accounts": [{ "id": 4, "name": "tcard", "balance": 8000 }]
  },
  "recurring": {
    "total": 11500,
    "items": [
      { "recurring_entry_id": 5, "name": "Netflix", "date": "2026-10-22", "deposit": 0, "withdrawal": 1500, "card": true },
      { "recurring_entry_id": 6, "name": "積立", "date": "2026-10-23", "deposit": 0, "withdrawal": 10000, "card": false }
    ]
  }
}
```

| Name | Description |
| ---- | ----------- |
| `today` | 今日（日本時間） |
| `payday` | 次の給料日。分からなければ `null` |
| `end_date` | 期間の終わり（給料日の前日か、今月末） |
| `days` | 期間の日数（今日を含む） |
| `available` | 使えるお金。マイナスは足りない額 |
| `per_day` | 1 日あたり（円未満は切り捨て）。`available` がマイナスなら `null` |
| `spendable` | すぐ使えるお金。`accounts` は口座ごとの期間の終わりの残高（ID 順）。`asset_type` は `cash`・`deposit`・`e_money` |
| `cards` | 未払いのカード。`accounts` はカード（負債科目）ごとの期間の終わりの残高 |
| `recurring` | 決まった支払い。`total` は出金 − 入金。`items` は予定日の順で、`card` はカード払いの回 |

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
