# リボ払い API

カードのリボ払い（M50）の REST API。あとからリボ（1 回払いのカード払いをリボにする・戻す）、今のリボの残高（開始残高）、毎月の引き落としの登録、残高と払い終わるまでの予定。

---

## Endpoint

```text
PUT  /journals/{id}/revolving
POST /revolving-opening-journals
POST /revolving-payments
GET  /card-revolvings
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 本人の仕訳・カードだけを扱う（他ユーザーのものは存在しないものと同じに扱う）
- 登録・変更の API は本文に `next_token` を載せる。`GET /card-revolvings` は参照のみの API なので本文に `next_token` は含めず、新しいトークンはレスポンスヘッダ `X-Next-Token` で返す

## 共通のルール
- リボ払いを使えるのは、[カードの設定](account_management.md) にリボの方式・毎月の額・年率があるカードだけ（無いと `revolving_not_set`）
- リボの残高 = リボにしたカード払い（開始残高も）の合計 − 登録した毎月の引き落としの元金の合計
- 毎月の引き落としの利息は、費用「手数料」（本人が使える科目から名前で探す）に入れる

## `PUT /journals/{id}/revolving`

```json
{ "revolving": true }
```

- `true`: 1 回払いのカード払いをリボにする。引き落とし仕訳を消し、カード払いにリボの印を付ける。引き落とし日が今日以前なら `direct_debit_already_paid`
- `false`: 1 回払いに戻す。締め日・支払日から引き落とし仕訳を作り直す。買った日以降の毎月の引き落としを登録していたら `revolving_payment_already_registered`
- カード払いがちょうど 1 つで、開始負債・分割払いでない仕訳だけ（`card_payment_required`）。払うカードへの請求（M53）の引き落とし仕訳もリボにできない
- すでにそうなっていれば何もしない

```json
{ "journal_id": 21, "next_token": "..." }
```

## `POST /revolving-opening-journals`

```json
{ "journal_date": "2026-10-01", "liability_account_id": 3, "amount": 300000 }
```

- 今のリボの残高を登録する。借方 元入金（品目名「リボの開始残高」）/ 貸方 カード（リボ）。引き落とし仕訳は作らない
- カードごとに 1 つ（`opening_revolving_already_exists`）。直すときは仕訳を削除して登録し直す
- 201 で `{ "journal_id", "next_token" }` を返す

## `POST /revolving-payments`

```json
{ "liability_account_id": 3, "payment_date": "2026-10-27", "principal": 10000, "interest": 320 }
```

- 毎月の引き落としを、明細の通りの元金と利息で登録する
- 借方 カード（元金。品目名「リボ払い」）と費用「手数料」（利息。品目名「リボ払いの手数料」）/ 貸方 引き落とし口座（元金 + 利息）
- 元金・利息は 0 以上の整数で、両方 0 はだめ。元金はリボの残高まで（`revolving_payment_exceeds_balance`）
- 消すのは [仕訳の削除 API](delete_journal.md) から（残高が戻る）
- 201 で `{ "journal_id", "next_token" }` を返す

## `GET /card-revolvings`

```json
{
  "today": "2026-10-20",
  "cards": [
    {
      "card": { "account_id": 3, "account_name": "tcard" },
      "revolving_method": "principal_fixed",
      "monthly_amount": 10000,
      "annual_rate": 15.0,
      "balance": 30000,
      "paid_principal_total": 0,
      "paid_interest_total": 0,
      "last_payment_date": null,
      "next": { "payment_date": "2026-10-27", "principal": 10000, "interest": 320, "payment": 10320, "balance_after": 20000, "overdue": false },
      "overdue_count": 0,
      "remaining_interest_total": 701,
      "remaining_payment_total": 30701,
      "payment_count": 3,
      "payoff_date": "2026-12-28",
      "never_decreases": false,
      "schedule": [
        { "payment_date": "2026-10-27", "principal": 10000, "interest": 320, "payment": 10320, "balance_after": 20000, "overdue": false },
        { "payment_date": "2026-11-27", "principal": 10000, "interest": 254, "payment": 10254, "balance_after": 10000, "overdue": false },
        { "payment_date": "2026-12-28", "principal": 10000, "interest": 127, "payment": 10127, "balance_after": 0, "overdue": false }
      ]
    }
  ]
}
```

- リボの設定のあるカードを、残高が 0 でも返す
- 予定は、最後に登録した引き落としの翌月から、カードの支払日ごとに計算する（登録が無ければ、初めて引き落としに入る月から）。土日・祝日は翌営業日
- その回に入るのは、締め日・支払日で引き落とし日がその回以前になる分（前の締め日までにリボにした分）
- 利息は 残高 × 年率 × 日数 ÷ 365（円未満は切り捨て）。日数は、前の引き落とし日（無ければリボにした日）から
- 元金定額: 元金 = min(毎月の額, 残高)、払う額 = 元金 + 利息。元利定額: 払う額 = min(毎月の額, 残高 + 利息)、元金 = 払う額 − 利息
- 元利定額で利息が毎月の額以上なら、残高が減らない。その回だけを返し、`never_decreases: true`・`payoff_date: null`
- この先リボを増やさないとして計算する見込み。カード会社の計算と少しずれるので、毎月の登録で明細の通りに直す
- `overdue`: 今日までの日付で、まだ登録していない回

## Errors

| Status | error / errors | 内容 |
| ------ | -------------- | ---- |
| 401 | `unauthorized` | 未認証 |
| 404 | `journal_not_found` | 仕訳が無い・他ユーザーの仕訳 |
| 404 | `liability_account_not_found` | カードが無い・他ユーザーのカード・カードではない科目（開始残高） |
| 409 | `opening_revolving_already_exists` | リボの開始残高はすでにある |
| 422 | `errors` | 本文のバリデーションエラー |
| 422 | `revolving_not_set` | カードにリボの設定が無い（毎月の登録では、本人のカードではないときも） |
| 422 | `card_payment_required` | 1 回払いのカード払いがちょうど 1 つの仕訳ではない |
| 422 | `direct_debit_already_paid` | 引き落とし日が今日以前 |
| 422 | `revolving_payment_already_registered` | 買った日以降の毎月の引き落としを登録している |
| 422 | `revolving_payment_exceeds_balance` | 元金がリボの残高より多い |
| 422 | `fee_account_not_found` | 利息を入れる費用「手数料」が無い |
| 422 | `credit_card_setting_not_found` | カードの引き落とし口座が無い |

```json
{ "error": "revolving_not_set", "next_token": "..." }
```
