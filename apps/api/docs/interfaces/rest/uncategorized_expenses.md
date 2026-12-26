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
{ "account_id": 41, "count": 3, "total": 4200, "reminder_hidden": false }
```

| Name | Description |
| ---- | ----------- |
| `account_id` | 「未分類」の科目の ID。科目が無ければ `null`（`count`・`total` は 0） |
| `count` | 「未分類」の明細がある仕訳の数 |
| `total` | 「未分類」の明細の合計（円） |
| `reminder_hidden` | 本人が、ホームの案内を出さないようにしていれば `true`。件数・合計は、消していても数える |

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```

---

# ホームの案内を消す・戻す API

```text
PUT /uncategorized-reminder
```

- 認証済みユーザー本人の設定（`users.uncategorized_reminder_hidden`）だけを変える。支出の記録は変わらない
- ホームの画面だけに効く。予算の画面の案内はいつも出し、そこからホームの案内を戻せる

### Body

```json
{ "hidden": true }
```

| Name | Required | Description |
| ---- | -------- | ----------- |
| `hidden` | Yes | `true` なら出さない、`false` なら出す（真偽値だけ） |

### Success (200 OK)

```json
{ "reminder_hidden": true, "next_token": "eyJhbGciOiJIUzI1NiJ9..." }
```

### Errors
| Status | error / errors | 内容 |
| ------ | -------------- | ---- |
| 401 | `unauthorized` | 未認証 |
| 422 | `errors` | `hidden` が真偽値でない（本文に `next_token` も返す） |
