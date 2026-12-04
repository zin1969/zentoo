# パスワードの変更 API

本人が、今のパスワードを確かめてから新しいパスワードに変える REST API（M28）。ユーザーの追加と、忘れたときのパスワードの入れ直しは rake タスク（`users:create` / `users:reset_password`、`apps/api/lib/tasks/users.rake`）で行い、API は無い。

---

## Endpoint

```text
PUT /password
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する。変えられるのは、認証済みユーザー自身のパスワードだけ
- 今のパスワードを総当たりで試されないよう、ログインと同じく同一 IP から 3 分間に 10 回を超えるリクエストは 429 を返す
- 成功時もエラー時も、本文に新しい `next_token` を返す（401 と 429 を除く）

## Request

### Body

```json
{
  "current_password": "********",
  "password": "********"
}
```

| Name             | Required | Description |
| ---------------- | -------- | ----------- |
| current_password | Yes      | 今のパスワード |
| password         | Yes      | 新しいパスワード。8 文字以上、72 バイトまで（bcrypt はパスワードの先頭 72 バイトしか使わないため） |

- 前後の空白は取り除かない（パスワードの一部として扱う）
- 新しいパスワードの確認（2 回入力）は画面で確かめる

## Response

### Success (200 OK)

```json
{ "next_token": "eyJhbGciOiJIUzI1NiJ9..." }
```

- 変更の前に発行したトークンは、期限（15 分）まで使える

### Errors
| Status | error / errors | 内容 |
| ------ | -------------- | ---- |
| 422 | `invalid_current_password` | 今のパスワードが違う |
| 422 | `errors` | 今のパスワードが空、新しいパスワードが 8 文字未満か 72 バイトを超える |
| 429 | なし | 3 分間に 10 回を超えた |

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
