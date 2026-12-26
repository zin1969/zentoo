# 未分類の支出 API

認証済みユーザーの、共通の費用科目「未分類」に入っている支出の件数と合計を取得する REST API（M56）。かんたん入力の画面と、ホーム・予算の画面の案内に使う

---

## Endpoint

```text
GET /uncategorized-expenses
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 認証済みユーザーの仕訳だけを数える
- 参照のみの API なので本文に `next_token` は含めない。新しいトークンはレスポンスヘッダ `X-Next-Token` で返す

## Request

### Headers
| Name          | Required | Description    |
| ------------- | -------- | -------------- |
| Authorization | Yes      | Bearer {token} |

## 数え方
- 「未分類」は、親の無い共通の費用科目（`user_id IS NULL`）を名前で探す。名前を変えると見つからなくなる
- 期間は区切らず、本人の全部の仕訳を見る
- かんたん入力は、科目を選ばないとき [仕訳登録 API](journal_entries.md) の借方にこの科目を入れる。[修正](update_journal_entry.md)で別の科目にすると、ここから外れる

## Response

### Success (200 OK)

```json
{ "account_id": 41, "count": 3, "total": 4200 }
```

| Name | Description |
| ---- | ----------- |
| `account_id` | 「未分類」の科目の ID。科目が無ければ `null`（`count`・`total` は 0） |
| `count` | 「未分類」の明細がある仕訳の数 |
| `total` | 「未分類」の明細の合計（円） |

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
