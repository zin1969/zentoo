# ローンの返済 API

住宅ローン・教育ローンなど（M54）の REST API。ローンの設定と返済条件、残りの元金とこれからの返済の予定、毎月の返済の登録。

---

## Endpoint

```text
GET    /loans
POST   /loans
PUT    /loans/{id}
DELETE /loans/{id}
POST   /loan-payments
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 本人のローン・口座だけを扱う（他ユーザーのものは存在しないものと同じに扱う）
- 登録・変更の API は本文に `next_token` を載せる。`GET /loans` と `DELETE` は本文に `next_token` を含めず、新しいトークンはレスポンスヘッダ `X-Next-Token` で返す

## 計算のしかた
- 利息 = 残りの元金 × 年率 ÷ 12（円未満は切り捨て）
- `level_payment`（元利均等）: 払う額 = 毎月の額（ボーナス月は加算額を足す）、元金 = 払う額 − 利息
- `monthly_amount` が `null` なら、その条件を使い始めるときの残りの元金・残りの回数・加算額から計算する（円未満は切り捨て）
- `interest_only`（利息だけ）: 元金は減らない
- 最後の回は、残りの元金を全部払う
- `rate_fixed_until`（この金利で払う最後の月。固定金利の期間の終わり）より後の回は、次の条件が無ければ、同じ条件のままの見込み（`estimated`）
- ボーナス分の残高は分けない。銀行の返済予定表とは少しずれるので、毎月の登録で明細の通りに直す
- 返済日は `payment_day`（月に無い日は月末、休日は翌営業日）
- 返済条件は `start_month` の回から、次の条件の月の前の回まで使う

## `GET /loans`

```json
{
  "today": "2026-12-26",
  "loans": [
    {
      "id": 1,
      "account_id": 12,
      "name": "住宅ローン",
      "bank_account": { "id": 1, "name": "三菱UFJ銀行" },
      "interest_expense_account": { "id": 30, "name": "ローンの利息" },
      "payment_day": 27,
      "first_payment_month": "2027-01",
      "payment_count": 12,
      "principal": 1200000,
      "opening_date": "2026-12-26",
      "terms": [
        { "start_month": "2027-01", "annual_rate": 1.2, "rate_fixed_until": null, "repayment_type": "level_payment", "monthly_amount": 101200,
          "used_monthly_amount": 101200, "bonus_months": [], "bonus_amount": 0 }
      ],
      "balance": 1100000,
      "paid_principal_total": 100000,
      "paid_interest_total": 1200,
      "payments": [
        { "journal_id": 50, "payment_month": "2027-01", "payment_date": "2027-01-27", "principal": 100000, "interest": 1200 }
      ],
      "next": { "payment_month": "2027-02", "payment_date": "2027-03-01", "principal": 100100, "interest": 1100, "payment": 101200,
                "balance_after": 999900, "bonus": false, "estimated": false, "overdue": false },
      "overdue_count": 0,
      "remaining_count": 11,
      "remaining_interest_total": 6000,
      "remaining_payment_total": 1106000,
      "payoff_date": "2027-12-27",
      "fixed_rate_end": null,
      "interest_exceeds_payment": false,
      "large_final_payment": false,
      "schedule": []
    }
  ]
}
```

（数字は例。`schedule` は省略。`next` と同じ形の、まだ登録していない回の全部）

| Name | Description |
| ---- | ----------- |
| `principal`・`opening_date` | ローンを登録したときの残りの元金と、その日付（開始残高の仕訳） |
| `payment_count` | `first_payment_month` からの完済までの回数（登録したときの残りの回数。固定金利の期間の回数ではない） |
| `terms[].used_monthly_amount` | 予定に使っている毎月の額。利息だけの条件と、もう使わない条件は `null` |
| `balance` | 今の残りの元金（`principal` − 登録した返済の元金） |
| `payments` | 登録した返済。新しい回の順 |
| `next` | まだ登録していない最初の回。無ければ `null` |
| `overdue_count` | 返済日が今日までで、まだ登録していない回の数 |
| `payoff_date` | 払い終わる日。残りが無いか、回が残っていなければ `null` |
| `fixed_rate_end` | 固定金利の期間の後に見込みの回があるとき、`{ "month", "balance", "remaining_count" }`（最後の月、そのあとの残りの元金、それまでのまだ登録していない回の数）。無ければ `null` |
| `interest_exceeds_payment` | 払う額が利息以下で、元金が減らない回がある |
| `large_final_payment` | 最後の回の額が、ふだんの額より 1 割を超えて多い |

## `POST /loans`・`PUT /loans/{id}`

```json
{
  "name": "住宅ローン", "bank_account_id": 1, "interest_expense_account_id": 30, "payment_day": 27,
  "first_payment_month": "2027-01", "payment_count": 300, "principal": 25000000, "opening_date": "2026-12-26",
  "terms": [
    { "start_month": "2027-01", "annual_rate": 0.475, "rate_fixed_until": "2036-12", "repayment_type": "level_payment", "monthly_amount": null,
      "bonus_months": [1, 7], "bonus_amount": 100000 }
  ]
}
```

- `name`: 50 文字まで。本人の負債科目の中で重ならない（`duplicate_account_name`）
- `bank_account_id`: 本人の預金口座（`bank_account_not_found`）。`interest_expense_account_id`: 本人が使える費用科目（`expense_account_not_found`）
- `payment_day`: 1〜31、`payment_count`: 1〜600 か `null`、`principal`: 1 以上
- `payment_count` が `null`（か省略）なら、毎月の額で払い終わるまでの回数を計算して保存する。毎月の額が空の条件があるとき、払い終わらないとき（利息だけ、額が足りない）は `errors`（422）
- `terms`: 1〜100 行。`start_month` は重ならず、いちばん早いものは `first_payment_month` 以前。`annual_rate` は 0〜100（%。小数 3 桁まで）
- `rate_fixed_until` は `start_month` 以降の月か `null`（変動金利・全期間固定）
- `bonus_amount` が 0 より大きければ、`bonus_months`（1〜12）が要る。`interest_only` では `monthly_amount` とボーナスを使わない
- 違反は `errors`（422）。POST は 201、PUT は 200 で `{ "id", "next_token" }`
- POST は、負債科目（借入金）と開始残高の仕訳（借方 元入金 / 貸方 ローン）も作る
- PUT は `terms` を全部入れ替え、開始残高の仕訳も直す。登録した返済の仕訳は変えない。登録した元金より少ない `principal` と、登録した回が外れる期間は 422 `loan_conflicts_with_payments`
- 無いローンは 404 `loan_not_found`

## `DELETE /loans/{id}`

204。開始残高の仕訳も消す。返済を登録してあると 422 `loan_in_use`（先に返済の仕訳を消す）

## `POST /loan-payments`

```json
{ "loan_id": 1, "payment_month": "2027-01", "payment_date": "2027-01-27", "principal": 100000, "interest": 1200 }
```

- 借方 ローン（元金。品目名「ローンの返済」）と利息の費用科目（品目名「ローンの利息」）/ 貸方 引き落とし口座。0 の明細は作らない
- `payment_month` はどの回の返済か（`payment_date` は休日で翌月になることがある）。1 つの回に 1 つ（409 `loan_payment_already_registered`）
- 期間の外の月は 422 `loan_payment_month_out_of_range`、残りの元金を超えると 422 `loan_payment_exceeds_balance`
- 201 で `{ "journal_id", "next_token" }` を返す
- 返済の仕訳は直せない（`journal_not_editable`）。[仕訳の削除 API](delete_journal.md) で消すと、その回はまだ登録していないものに戻る
