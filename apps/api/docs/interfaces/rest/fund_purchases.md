# 積立 API

投資信託・iDeCo の毎月の積立を、ファンドごとの購入金額でまとめて登録する REST API（M22）。
ファンドごとに種別「投資」・区分「投資信託・年金」の口座を作り（例: 「NISA 全世界株式」「iDeCo 先進国株式」）、株数は使わず、取得額（購入金額の合計）を口座の残高で管理する。

---

## Endpoint

```text
POST /fund-purchases
GET  /fund-purchases/latest
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 出す元・ファンドは本人の口座だけ使える。それ以外は存在しないものと同じ 404 を返す
- `POST` は、401 以外で本文に新しい `next_token` を返す。`GET` は、新しいトークンをレスポンスヘッダ `X-Next-Token` で返す

## `POST /fund-purchases`（201 Created）

```json
{
  "journal_date": "2026-12-01",
  "from_account_id": 20,
  "purchases": [
    { "account_id": 31, "amount": 20000 },
    { "account_id": 32, "amount": 13333 }
  ]
}
```

| Name            | Required | Description |
| --------------- | -------- | ----------- |
| journal_date    | Yes      | 買付日（`YYYY-MM-DD`） |
| from_account_id | Yes      | 出す元。証券口座（預り金。積立 NISA）か預金口座（iDeCo） |
| purchases       | Yes      | ファンドごとの購入金額（1 〜 30 件）。`account_id` は投資信託・年金の口座、`amount` は 1 〜 2147483647。同じファンドは 1 回だけ。今回買わないファンドは送らない |

```json
{ "journal_ids": [71, 72], "next_token": "..." }
```

- ファンドごとに、振替の仕訳（借方: ファンドの口座、貸方: 出す元。DB 関数 `create_transfer_journal`）を作る。摘要は「積立 ファンドの口座名」
- どれかで失敗したら、全部を取り消す
- 登録したあとは 1 本ずつの振替なので、[振替の修正](transfer_journals.md)・[仕訳削除](delete_journal.md) で直す
- 銀行 → 証券口座の入金は、今までどおり [振替](transfer_journals.md)（決まった振替）で登録する

## `GET /fund-purchases/latest`（200 OK）

積立の画面の初期値。

```json
{
  "from_account_id": 20,
  "funds": [
    { "account_id": 31, "account_name": "NISA 全世界株式", "last_amount": 20000, "last_date": "2026-12-01" },
    { "account_id": 33, "account_name": "iDeCo 先進国株式", "last_amount": null, "last_date": null }
  ]
}
```

- `funds`: 本人の投資信託・年金の口座（ID 順）。`last_amount`・`last_date` は、そのファンドに入れた直近の振替（開始残高は除く）。まだ無ければ `null`
- `from_account_id`: 直近の積立の出す元。まだ無ければ `null`

## Errors
| Status | error / errors | 内容 |
| ------ | -------------- | ---- |
| 404 | `from_account_not_found` | 出す元が存在しない、他ユーザーの口座、または証券口座・預金口座ではない |
| 404 | `fund_account_not_found` | ファンドが存在しない、他ユーザーの口座、または投資信託・年金の口座ではない（株式の口座も含む） |
| 422 | `errors` | 本文のバリデーションエラー |

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
