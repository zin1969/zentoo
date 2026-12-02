# カードの使用額と取り分け API

週（月曜〜日曜）ごとに、カードで使った額と、引き落としに備えて預金口座に入れた額（取り分け）を並べる REST API（M23）。

---

## Endpoint

```text
GET  /card-usages?date=2026-11-26
POST /card-set-asides
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 本人のカード・口座だけを使う。他ユーザーのものは存在しないものと同じ 404 を返す
- `GET` は新しいトークンをレスポンスヘッダ `X-Next-Token` で、`POST` は 401 以外で本文の `next_token` で返す

## `GET /card-usages`（200 OK）

`date`（省略すると今日）を含む週の内容。

```json
{
  "week_start": "2026-11-23",
  "week_end": "2026-11-29",
  "banks": [
    {
      "account_id": 2, "account_name": "三菱UFJ銀行 用賀出張所",
      "usage": 5500, "set_aside": 5500, "remaining": 0, "previous_remaining": 400,
      "cards": [{ "account_id": 3, "account_name": "tcard", "amount": 5500, "bank_account_id": 2 }]
    },
    {
      "account_id": 5, "account_name": "みずほ銀行 玉川支店",
      "usage": 1000, "set_aside": 1000, "remaining": 0, "previous_remaining": 0,
      "cards": [{ "account_id": 4, "account_name": "PayPay", "amount": 1000, "bank_account_id": 5 }]
    }
  ],
  "cards": [
    { "account_id": 3, "account_name": "tcard", "amount": 5500, "bank_account_id": 2 },
    { "account_id": 4, "account_name": "PayPay", "amount": 1000, "bank_account_id": 5 }
  ],
  "usage_total": 6500,
  "set_asides": [
    { "journal_id": 81, "journal_date": "2026-12-01", "amount": 5500, "from_account_name": "現金", "to_account_id": 2, "to_account_name": "三菱UFJ銀行 用賀出張所" },
    { "journal_id": 82, "journal_date": "2026-12-01", "amount": 1000, "from_account_name": "現金", "to_account_id": 5, "to_account_name": "みずほ銀行 玉川支店" }
  ],
  "set_aside_total": 6500,
  "remaining": 0,
  "previous_remaining": 400,
  "defaults": { "from_account_id": 1, "to_account_id": 5 }
}
```

- `banks`: 引き落とし口座ごとの使用額（その口座から引き落とされるカードの合計）、その口座に入れた取り分け、残り（`usage - set_aside`）、前の週までの残り、カード。口座の ID 順で、引き落とし設定の無いカードは `account_id` が `null` の行（最後）にまとめる。取り分けだけがある口座も出す
- `cards`: 本人のクレジットカード（ID 順。使っていないカードも 0）。`bank_account_id` は引き落とし口座。使用額は、その週の日付（買った日）の、貸方がクレジットカードの明細の合計（お買い物・電子マネーへのチャージ）。開始負債（それまでの未払い）は入れない。DB 関数 `get_card_usage`
- `set_asides`: その週の分として `POST /card-set-asides` で登録した取り分け。振替の画面から登録した預入は数えない
- `remaining`: まだ取り分けていない額（`usage_total - set_aside_total`）
- `previous_remaining`: 前の週までの使用額 − 前の週までの取り分け（取り分け忘れ。取り分けすぎならマイナス）
- `defaults`: 取り分けの画面の初期値。出す元は前回の取り分けと同じ（はじめは現金）。入れる先は、その週のまだ取り分けていない額がいちばん多い引き落とし口座（どこも残っていなければ前回と同じ口座）

## `POST /card-set-asides`（201 Created）

```json
{
  "week_date": "2026-11-23",
  "journal_date": "2026-12-01",
  "from_account_id": 1,
  "to_account_id": 2,
  "amount": 6500
}
```

| Name            | Required | Description |
| --------------- | -------- | ----------- |
| week_date       | Yes      | どの週の分か（週の中の日付。その週の月曜として記録する） |
| journal_date    | Yes      | 預け入れた日 |
| from_account_id | Yes      | 出す元の口座（立替金は除く。ふつうは現金） |
| to_account_id   | Yes      | 入れる先の預金口座 |
| amount          | Yes      | 金額（1 〜 2147483647） |

本文は `{ "journal_id": 81, "next_token": "..." }`。

- 振替（借方: 預金口座、貸方: 出す元。DB 関数 `create_transfer_journal`）を作り、取り分けの記録（`card_set_asides`）を付ける。摘要は「カードの取り分け 11/23〜11/29」
- 仕訳を [削除](delete_journal.md) すると記録も消える。[振替の修正](transfer_journals.md) では、記録は新しい仕訳に付いたまま

## Errors
| Status | error / errors | 内容 |
| ------ | -------------- | ---- |
| 404 | `from_account_not_found` | 出す元が存在しない、または他ユーザーの口座 |
| 404 | `to_account_not_found` | 入れる先が存在しない、他ユーザーの口座、または預金口座ではない |
| 422 | `same_account` | 出す元と入れる先が同じ |
| 422 | `receivable_requires_settlement` | 出す元が立替金の口座 |
| 422 | `errors` | 本文・日付のバリデーションエラー |

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
