# 日ごとの支出 API

認証済みユーザーの、月の日ごとの支出を取得する REST API（M46）。日ごとの支出のカレンダーに使う

---

## Endpoint

```text
GET /daily-expenses?month=YYYY-MM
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

### Query Parameters
| Name  | Required | Description |
| ----- | -------- | ----------- |
| month | No       | 対象月（`YYYY-MM`）。省略すると今月（日本時間） |

## 数え方
- 本人の費用の明細（借方が費用科目）を、仕訳日ごとに合計する。カード払いも使った日で数える
- `spent`: ふだんの支出（決まった収支から登録していない仕訳）。[使えるお金](available_money.md)の使うペース（M42）と同じ数え方
- `recurring`: [決まった収支](recurring_entries.md)から登録した仕訳（`recurring_entry_occurrences` に `journal_id` があるもの。家賃・サブスクなど）と、[ローンの返済](loans.md)（M54）の利息
- `days` は月のすべての日を、支出の無い日も 0 で返す（日付の順）
- `average_spent`: ふだんの支出の 1 日の平均（円未満は切り捨て）。今月は 1 日から今日までの日数、過ぎた月はその月の日数で割る。先の月は `null`

## Response

### Success (200 OK)

```json
{
  "month": "2026-10",
  "today": "2026-10-20",
  "total_spent": 4700,
  "total_recurring": 30000,
  "average_spent": 235,
  "days": [
    { "date": "2026-10-01", "spent": 0, "recurring": 0 },
    { "date": "2026-10-05", "spent": 3500, "recurring": 0 },
    { "date": "2026-10-10", "spent": 0, "recurring": 30000 }
  ]
}
```

（`days` は途中を省略）

| Name | Description |
| ---- | ----------- |
| `month` | 対象月 |
| `today` | 今日（日本時間） |
| `total_spent` | 月のふだんの支出の合計 |
| `total_recurring` | 月の決まった支払いの合計 |
| `average_spent` | ふだんの支出の 1 日の平均。先の月は `null` |
| `days` | 日ごとの `spent`（ふだん）と `recurring`（決まった支払い） |

### Validation Error (422 Unprocessable Content)

```json
{
  "errors": ["Month must be a month (YYYY-MM)"]
}
```

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
