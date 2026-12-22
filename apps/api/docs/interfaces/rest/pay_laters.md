# 請求書で払う後払い API

請求書で払う後払い（M52。Paidy・NP 後払いなど、コンビニ・振込で自分で払うもの）の REST API。サービスの設定、まだ払っていない請求、払った登録。
スマホ決済のあと払いなど、カードと同じく決まった日に引き落とされるものは [クレジットカード](account_management.md) として登録する。

---

## Endpoint

```text
GET    /pay-later-services
POST   /pay-later-services
PUT    /pay-later-services/{id}
DELETE /pay-later-services/{id}
GET    /pay-later-bills
POST   /pay-later-payments
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 本人のサービス・お買い物・口座だけを扱う（他ユーザーのものは存在しないものと同じに扱う）
- 登録・変更の API は本文に `next_token` を載せる。`GET` の API と `DELETE` は本文に `next_token` を含めず、新しいトークンはレスポンスヘッダ `X-Next-Token` で返す

## 共通のルール
- サービスは負債科目（`liability_type` = 後払い。支払い方法の種類は 4）と、請求の仕方の組
- 請求の仕方
  - `monthly`（月ごとにまとめて請求）: 締め日（`cutoff_day`）で区切り、締めた月の翌月の `due_day` が期日。月に無い日は月末。土日・祝日はずらさない
  - `per_purchase`（買うごとに請求）: お買い物ごとに期日を入れる（[お買い物の登録](journal_entries.md)の `due_date`）。省略したら買った日 + `due_days`
- 期日は、お買い物の後払いの貸方（credits）に持つ。サービスの設定を変えても、登録済みの期日は変わらない
- 請求: `monthly` は同じサービス・同じ期日のお買い物をまとめて 1 つ、`per_purchase` はお買い物 1 つが 1 つ
- 払った請求のお買い物は、直せず消せない（`pay_later_already_paid`）。払った登録の仕訳を [仕訳の削除 API](delete_journal.md) で消すと、まだ払っていない請求に戻る

## サービス

### `GET /pay-later-services`

```json
[
  { "id": 7, "name": "Paidy", "billing_type": "monthly", "cutoff_day": 31, "due_day": 27, "due_days": null, "in_use": true },
  { "id": 8, "name": "NP後払い", "billing_type": "per_purchase", "cutoff_day": null, "due_day": null, "due_days": 14, "in_use": false }
]
```

### Body（POST / PUT）

```json
{ "name": "Paidy", "billing_type": "monthly", "cutoff_day": 31, "due_day": 27 }
```

```json
{ "name": "NP後払い", "billing_type": "per_purchase", "due_days": 14 }
```

- `name`: 50 文字まで。本人の負債科目の中で重ならない（`duplicate_account_name`）
- `monthly` は `cutoff_day`・`due_day`（1〜31）、`per_purchase` は `due_days`（0〜365）が必須。違反は `errors`（422）
- POST は 201、PUT は 200 で `{ "id", "next_token" }`。無いサービスは 404 `pay_later_service_not_found`
- DELETE は 204。仕訳で使われていると 422 `pay_later_service_in_use`

## `GET /pay-later-bills`

```json
{
  "today": "2026-11-20",
  "unpaid_total": 5500,
  "soon_total": 5000,
  "bills": [
    {
      "service": { "id": 7, "name": "Paidy" },
      "billing_type": "monthly",
      "due_date": "2026-11-27",
      "amount": 5000,
      "status": "soon",
      "credit_ids": [41, 45],
      "items": [
        { "journal_id": 30, "journal_date": "2026-10-05", "store_name": "通販", "amount": 3000 },
        { "journal_id": 33, "journal_date": "2026-10-20", "store_name": "通販", "amount": 2000 }
      ]
    }
  ],
  "paid": [
    {
      "journal_id": 50, "payment_date": "2026-10-25", "service": { "id": 8, "name": "NP後払い" }, "due_date": "2026-10-28",
      "amount": 1200, "fee": 110, "late_fee": 0, "asset_account_name": "現金",
      "items": [ { "journal_id": 28, "journal_date": "2026-10-14", "store_name": "本屋", "amount": 1200 } ]
    }
  ]
}
```

| Name | Description |
| ---- | ----------- |
| `bills` | まだ払っていない請求。期日の早い順。`status` は `overdue`（期日を過ぎた）・`soon`（期日まで 7 日以内）・`later`。`credit_ids` は払う登録に渡す |
| `unpaid_total` | まだ払っていない請求の合計 |
| `soon_total` | `overdue` と `soon` の請求の合計（トップの知らせに使う） |
| `paid` | 払った請求。払った日の新しいものから 20 件。`fee`・`late_fee` は払った登録の手数料・延滞金 |

## `POST /pay-later-payments`

```json
{ "credit_ids": [41, 45], "payment_date": "2026-11-20", "asset_account_id": 1, "fee": 110, "late_fee": 0 }
```

- 1 つの請求を、まとめて払った仕訳を登録する（分けて払う登録はしない）
- 借方 後払い（請求の額。品目名「後払い」）と費用「手数料」（品目名「後払いの手数料」「後払いの延滞金」。0 なら作らない）/ 貸方 払った口座（合計）
- `asset_account_id` は本人の現金・預金・電子マネー（違うと 404 `asset_account_not_found`）
- `credit_ids` は 1 つのサービスの、まだ払っていないものだけ（違うと 404 `pay_later_bill_not_found`）
- 費用「手数料」は本人が使える科目から名前で探す（手数料か延滞金があって、無いと 422 `fee_account_not_found`）
- 201 で `{ "journal_id", "next_token" }` を返す
