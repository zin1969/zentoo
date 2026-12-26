# 使えるお金 API

認証済みユーザーが、次の給料日まで本当に使えるお金と、使うペース（M42）を取得する REST API（M41）。ホームと残高の画面に使う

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
- **使えるお金 = すぐ使えるお金 − 未払いのカード − 期間の終わりまでの決まった支払い − 期間の終わりまでの後払いの請求 − 期間の終わりまでのローンの返済**
- 期間: 今日（日本時間）から、次の給料日の前日まで
  - 次の給料日: [決まった収支](recurring_entries.md)の収入で、借方がすぐ使えるお金の口座のもののうち、今日より後で、まだ登録も「今回はなし」もしていない最初の回の日（来月末まで見る）
  - 見つからなければ、今月末まで（`payday` は `null`）
- すぐ使えるお金: 現金・預金・電子マネーの口座ごとの「残高 − 取り置き額（M47）」の合計。証券・投資・立替金・ポイントは入れない
  - 残高が取り置き額を下回ったら、マイナスのまま引く（取り置きに手を付けた分だけ、使えるお金が減る）。その口座は `reserve_shortfalls` に入る
- 未払いのカード: クレジットカード（カードとして登録してある負債科目）の残高の合計。引き落としがいつでも、全額引く
- 残高は期間の終わりの日の時点（DB 関数 `get_account_balances`）。先の日付で登録してある仕訳も入る。カードの引き落とし仕訳は預金と未払いのカードの両方を減らすので、二重には引かれない
- 決まった支払い: 決まった収支で、今日から期間の終わりまでのまだ登録も「今回はなし」もしていない回（DB 関数 `get_pending_recurring_dates`）のうち、すぐ使えるお金を動かすもの
  - 借方がすぐ使えるお金の口座なら入金、貸方がすぐ使えるお金の口座かカードなら出金
  - すぐ使えるお金どうしの振替（預金 → 電子マネーのチャージなど）は差し引きゼロなので入れない。証券・投資への積立は出金
  - 金額は決まった収支の目安の額
- 後払いの請求（M52）: [請求書で払う後払い](pay_laters.md)の、まだ払っていない請求のうち、期日が期間の終わりまでのもの（期日を過ぎたものを含む）
- ローンの返済（M55）: [ローン](loans.md)のまだ登録していない返済（元金 + 利息の見込み）のうち、返済日が期間の終わりまでのもの（返済日を過ぎたものを含む）。ローンの残りの元金は引かない
- 1 日あたり = 使えるお金 ÷ 期間の日数（今日を含む）。円未満は切り捨て。使えるお金がマイナスなら `null`

### 使うペース（M42）
- 期間の初め: 前の給料日（決まった収支の収入で、借方がすぐ使えるお金の口座のものの、今日以前の最後の予定日。登録したかどうかは問わない。2 ヶ月前まで見る）。無ければ今月の 1 日
- ペース = 期間の初めから昨日までの支出 ÷ その日数。円未満は切り捨て。今日は途中なので入れない
  - 支出: 本人の費用の明細（借方が費用科目）の合計。カード払いも使った日で数える
  - 決まった収支から登録した仕訳（`recurring_entry_occurrences` に `journal_id` があるもの）は入れない（決まった支払いは使えるお金ですでに引いている）。[ローンの返済](loans.md)（M54）の利息も入れない
- 無くなる日 = 今日 + (使えるお金 ÷ ペース の切り捨て)。期間の終わりより後なら `null`（給料日まで持つ）。使えるお金がすでにマイナスなら `null`
- 期間の初めから昨日までが 3 日未満か、支出が無ければ、`pace` は `null`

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
    "balance_total": 107000,
    "reserved_total": 0,
    "accounts": [
      { "id": 1, "name": "現金", "asset_type": "cash", "balance": 5000, "reserved": 0, "available": 5000 },
      { "id": 2, "name": "三菱UFJ銀行 用賀出張所", "asset_type": "deposit", "balance": 100000, "reserved": 0, "available": 100000 },
      { "id": 3, "name": "Suica", "asset_type": "e_money", "balance": 2000, "reserved": 0, "available": 2000 }
    ]
  },
  "cards": {
    "total": 8000,
    "installments_later_total": 0,
    "revolving_later_total": 0,
    "revolving_interest_total": 0,
    "accounts": [
      { "id": 4, "name": "tcard", "balance": 8000, "installments_later": 0, "revolving_later": 0, "revolving_interest": 0, "amount": 8000 }
    ]
  },
  "recurring": {
    "total": 11500,
    "items": [
      { "recurring_entry_id": 5, "name": "Netflix", "date": "2026-10-22", "deposit": 0, "withdrawal": 1500, "card": true },
      { "recurring_entry_id": 6, "name": "積立", "date": "2026-10-23", "deposit": 0, "withdrawal": 10000, "card": false }
    ]
  },
  "pay_later": {
    "total": 5000,
    "items": [
      { "service": { "id": 7, "name": "Paidy" }, "due_date": "2026-10-27", "amount": 5000, "status": "soon" }
    ]
  },
  "loans": { "total": 0, "items": [] },
  "reserve_shortfalls": [],
  "today_spent": 1000,
  "pace": {
    "start_date": "2026-09-25",
    "days": 25,
    "spent": 70000,
    "per_day": 2800,
    "run_out_date": null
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
| `spendable` | すぐ使えるお金。`total` は取り置きを除いた額（計算に使う）、`balance_total`・`reserved_total` は残高と取り置き額の合計。`accounts` は口座ごと（ID 順）の期間の終わりの残高 `balance`、取り置き額 `reserved`、使える額 `available`（`balance − reserved`。マイナスは取り置きに手を付けている）。`asset_type` は `cash`・`deposit`・`e_money` |
| `reserve_shortfalls` | 取り置きに手を付けている口座（M47）。`amount` は手を付けた額（`reserved − balance`）。無ければ空配列 |
| `cards` | 未払いのカード。`accounts` はカード（負債科目）ごとに、期間の終わりの残高（`balance`）、そのうち期間の後に引き落とされる分割払いの元金（`installments_later`。M49）、リボ払いの、期間の後に払う予定の元金（`revolving_later`。M51）と期間の中の予定の利息（`revolving_interest`。引き落とし日を過ぎて未登録の回を含む）、使えるお金から引く額（`amount` = `balance` − `installments_later` − `revolving_later` + `revolving_interest`）。`total` は `amount` の合計、`installments_later_total`・`revolving_later_total`・`revolving_interest_total` はそれぞれの合計 |
| `recurring` | 決まった支払い。`total` は出金 − 入金。`items` は予定日の順で、`card` はカード払いの回 |
| `pay_later` | 期間の終わりまでに期日が来る、まだ払っていない後払いの請求（M52）。`items` は期日の順で、`status` は `overdue`（期日を過ぎた）・`soon`（期日まで 7 日以内）・`later` |
| `loans` | 期間の終わりまでの、まだ登録していないローンの返済（M55）。`items` は返済日の順で、`loan_id`・`name`・`date`・`amount`・`overdue` を持つ。`date` は本来の返済日、`overdue` は返済日を過ぎた回 |
| `today_spent` | 今日のふだんの支出（決まった収支から登録した仕訳は入れない。M46） |
| `pace` | 使うペース（M42）。`start_date` は期間の初め（前の給料日か今月の 1 日）、`days` は期間の初めから昨日までの日数、`spent` はその支出、`per_day` は 1 日あたり、`run_out_date` はこのペースで使えるお金が無くなる日（給料日まで持つか、すでに足りなければ `null`）。出せないときは `null` |

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
