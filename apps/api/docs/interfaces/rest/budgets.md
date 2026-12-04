# 予算 API

費用科目かタグごとに、週・月・年の予算を決め、期間ごとに使った額と比べる REST API（M20）。差異の累計・額の履歴・期間の推移は M26。

---

## Endpoint

```text
GET    /budgets
POST   /budgets
PUT    /budgets/{id}
DELETE /budgets/{id}
GET    /budget-reports?date=2026-11-26
GET    /budgets/{id}/periods?year=2026
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 予算はユーザーごと。本文に `user_id` を送っても無視する
- 費用科目は共通か本人の科目、タグは本人のタグだけ使える。それ以外は存在しないものと同じ 404 を返す
- 参照（`GET`）と削除の成功時は、新しいトークンをレスポンスヘッダ `X-Next-Token` で返す。追加・変更とエラーは本文の `next_token`

## 予算の形

| 項目 | 内容 |
| ---- | ---- |
| 対象 `target_type` | 1 = 費用科目（`expense_account_id`。親の科目なら子科目も含む）、2 = タグ（`tag_id`） |
| 除くタグ `excluded_tag_ids` | 費用科目の予算だけ。このタグが付いた明細は数えない（例: 食費からアルコールを外す） |
| 周期 `period_type` | 1 = 週（月曜〜日曜）、2 = 月、3 = 年（1 月〜12 月） |
| 額 `amount` | 1 回の期間の額 |
| 月ごとの額 `monthly_amounts` | 月の予算だけ。1〜12 月の 12 個の額。毎年くり返す（電気代・ガス代など）。送ると `amount` は使わず 0 で保存する |
| 開始日 `start_date` | 期間の初日（週は月曜、月は 1 日、年は 1 月 1 日）にそろえて保存する。これより前の期間は累計・推移に数えない |

- 繰り越しはしない（余った分を次の期間に回さない）
- 額は履歴（表 `budget_amounts`。`effective_from` の期間からその額）で持つ。期間の予算額は、期間の初日までに効いている額（それより前の履歴が無ければ、いちばん古い額）。一覧の `amount`・`monthly_amounts` は今日に効いている額
- 額を変えると、`amount_apply_from` が `current`（既定）なら今日を含む期間（開始日が後ならその期間）から新しい額になり、過去の期間は前の額のまま。前の期間と同じ額に戻したら、今の期間の履歴を消す。`start` なら履歴を 1 件にし直し、最初の期間から新しい額にする（入力の間違いを直すとき）。周期を変えたときも、期間の区切りが変わるので 1 件にし直す
- 予算の対象の費用科目は削除できない（[口座・科目の管理](account_management.md)の `in_use` が true になる）。対象のタグも削除できない（[タグ API](tags.md) の `tag_used_by_budget`）。除くタグは、タグを削除すると外れる

## `GET /budgets`（200 OK）

周期の順（週・月・年）、同じ周期は作った順。

```json
[
  {
    "id": 1,
    "name": "食費",
    "target_type": 1,
    "expense_account_id": 3,
    "tag_id": null,
    "target_name": "食費",
    "period_type": 1,
    "amount": 7000,
    "monthly_amounts": null,
    "start_date": "2026-11-02",
    "excluded_tags": [{ "id": 5, "name": "アルコール" }]
  }
]
```

## `POST /budgets`（201 Created）・`PUT /budgets/{id}`（200 OK）

```json
{
  "name": "電気代",
  "target_type": 1,
  "expense_account_id": 12,
  "period_type": 2,
  "monthly_amounts": [12000, 11000, 9000, 7000, 6000, 6000, 9000, 10000, 8000, 6000, 8000, 11000],
  "excluded_tag_ids": []
}
```

| Name               | Required | Description |
| ------------------ | -------- | ----------- |
| name               | Yes      | 名前（30 文字まで。前後の空白は取り除く） |
| target_type        | Yes      | 1 = 費用科目、2 = タグ |
| expense_account_id | 費用科目のとき | 費用科目の ID（タグのときは無視する） |
| tag_id             | タグのとき | タグの ID（費用科目のときは無視する） |
| period_type        | Yes      | 1 = 週、2 = 月、3 = 年 |
| amount             | `monthly_amounts` が無いとき | 1 回の期間の額（0 〜 2147483647） |
| monthly_amounts    | No       | 月の予算だけ。1〜12 月の 12 個の額（0 〜 2147483647） |
| excluded_tag_ids   | No       | 費用科目の予算から外すタグの ID（10 個まで）。変更では送った内容に置き換える |
| start_date         | No       | 開始日（YYYY-MM-DD）。期間の初日にそろえる。省略すると、追加では今日、変更では今の開始日 |
| amount_apply_from  | No       | 変更での額の変え方。`current`（既定）= 今の期間から、`start` = 最初の期間から。追加では無視する |

本文は `{ "id": 1, "next_token": "..." }`。

## `DELETE /budgets/{id}`（204 No Content）

本文なし。仕訳は変わらない。

## `GET /budget-reports`（200 OK）

予算ごとに、基準日（`date`。省略すると今日）を含む期間の予算額・使った額・残りを返す。DB 関数 `get_budget_report`。

```json
{
  "date": "2026-11-26",
  "budgets": [
    {
      "id": 1, "name": "食費", "target_type": 1, "expense_account_id": 3, "tag_id": null, "target_name": "食費",
      "period_type": 1, "amount": 7000, "monthly_amounts": null, "start_date": "2026-11-02",
      "excluded_tags": [{ "id": 5, "name": "アルコール" }],
      "period_start": "2026-11-23",
      "period_end": "2026-11-29",
      "budget_amount": 7000,
      "used_amount": 4200,
      "remaining_amount": 2800,
      "cumulative": {
        "from": "2026-11-02", "to": "2026-11-22", "period_count": 3,
        "budget_amount": 21000, "used_amount": 19500, "difference": 1500
      }
    }
  ]
}
```

- `used_amount`: 期間の中の日付（買った日。カードの引き落とし日ではない）の、費用の明細の合計。費用科目は子科目も含み、除くタグの付いた明細は数えない。タグはそのタグが付いた費用の明細。立替金の明細は費用ではないので入らない（精算で足りなかった分は費用なので入る）
- `budget_amount`: その期間の額。月ごとに決めた額なら、その月の額
- `remaining_amount`: `budget_amount - used_amount`（使いすぎるとマイナス）
- `cumulative`: 差異の累計（DB 関数 `get_budget_cumulative`）。基準日を含む期間の年の初め（開始日が後なら開始日）から、その期間までの、今日より前に終わった期間の合計。年が変わったら 0 から数え、年をまたぐ週は月曜の年に入れる。`difference` は `budget_amount - used_amount`（プラスは余り）。数えた期間が無ければ `period_count` 0・`from`/`to` null。年の予算は `cumulative` が null

## `GET /budgets/{id}/periods`（200 OK）

1 つの予算の、期間ごとの予算額・使った額・差異と、差異の累計の推移。DB 関数 `get_budget_periods`。`year`（YYYY）を省略すると今年。

```json
{
  "budget": { "id": 1, "name": "食費", "period_type": 1, "start_date": "2026-11-02", "...": "一覧と同じ" },
  "year": 2026,
  "periods": [
    { "period_start": "2026-11-02", "period_end": "2026-11-08", "budget_amount": 7000, "used_amount": 8000,
      "difference": -1000, "finished": true, "cumulative_difference": -1000 },
    { "period_start": "2026-11-30", "period_end": "2026-12-06", "budget_amount": 7000, "used_amount": 3000,
      "difference": 4000, "finished": false, "cumulative_difference": null }
  ]
}
```

- 週・月の予算は、初日がその年に入る期間。年の予算は `year` が null で、開始の年から今年までの年を並べる
- 開始日より前と、今日より後に始まる期間は入れない
- `finished` が false の期間（途中）は、累計に入れない（`cumulative_difference` は null）。年の予算の `cumulative_difference` はいつも null

## Errors
| Status | error / errors | 内容 |
| ------ | -------------- | ---- |
| 404 | `budget_not_found` | 予算が存在しない、または他ユーザーの予算 |
| 404 | `expense_account_not_found` | 費用科目が存在しない、または他ユーザーの科目 |
| 404 | `tag_not_found` | タグ（除くタグを含む）が存在しない、または他ユーザーのタグ |
| 422 | `errors` | 本文・基準日・年のバリデーションエラー |

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
