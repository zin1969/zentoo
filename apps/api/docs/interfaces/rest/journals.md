# 仕訳一覧 API

認証済みユーザーの仕訳を、期間・キーワード・科目・タグ・種類を指定して一覧で取得する REST API

---

## Endpoint

```text
GET /journals
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 認証済みユーザーの仕訳のみ返す
- 参照のみの API なので本文に `next_token` は含めない。新しいトークンはレスポンスヘッダ `X-Next-Token` で返す（画面を開いたままでも期限切れにならないよう、BFF が Cookie を更新する）

## Request

### Headers
| Name          | Required | Description    |
| ------------- | -------- | -------------- |
| Authorization | Yes      | Bearer {token} |

### Query
| Name | Required | Description |
| ---- | -------- | ----------- |
| from | No       | 期間の開始日（`YYYY-MM-DD`、この日を含む）。省略すると開始日で絞らない |
| to   | No       | 期間の終了日（`YYYY-MM-DD`、この日を含む）。省略すると終了日で絞らない。`from` より前は指定できない |
| page | No       | ページ番号（1 始まりの整数）。省略すると 1 |
| q    | No       | キーワード。空白（全角も）で区切った言葉のすべてが、店舗名（収入・振替では摘要）か明細の品目のどれかに含まれる仕訳を返す（部分一致、大文字小文字を区別しない）。`%` と `_` は文字として扱う。空なら絞らない |
| element_type | No | 科目の要素（1: 資産、2: 負債、3: 元入金、4: 収益、5: 費用）。`account_id` と組で指定する |
| account_id | No | 科目・口座・カードの ID。借方・貸方のどちらかでこの科目を使っている仕訳を返す。費用科目・収益科目は、親の科目を指定すると子科目の仕訳も含める（共通科目か本人の科目だけ）。`element_type` と組で指定する |
| tag_id | No     | タグの ID。このタグが付いた明細のある仕訳を返す |
| kind | No       | 仕訳の種類（下の表）。省略すると絞らない |

| kind | 入るもの |
| ---- | -------- |
| shopping | お買い物（かんたん入力・立て替えも） |
| income | 収入 |
| transfer | 振替（チャージ・立替金への振替・投資信託の購入も） |
| payment | カードの引き落とし（払うカードへの請求も）、リボの引き落とし、後払いの支払い、ローンの返済 |
| other | 開始残高、株の売買、立て替えの精算 |

1 つの仕訳は必ずどれか 1 つの種類になる。種類の列は無く、明細と紐付けから見分ける（`Journals::JournalKind`）。

- 条件はすべて AND で絞り込む。期間を省略すると全期間から探す
- 他人の科目・タグを指定しても、何も返さないだけ（存在しないものと区別しない）

## Response

### Success (200 OK)

日付の新しい順（同じ日付は ID の新しい順）に、1 ページ 50 件を返す。該当が無い、またはページが範囲外の場合、`journals` は空配列。`total_count` は条件に合う仕訳の数。明細は、条件に合わないものも含めて仕訳ごと返す。

```json
{
  "journals": [
    {
      "id": 15,
      "journal_date": "2026-10-27",
      "store_name": "フェザー・ステップ",
      "subtotal_discount_value": null,
      "subtotal_discount_unit": null,
      "total_discount": null,
      "debits": [
        { "element_type": 2, "account_id": 3, "account_name": "tcard", "asset_type": null, "item_name": "革靴", "amount": 14000, "tax_rate": null, "tax_excluded_amount": null, "discount_value": null, "discount_unit": null, "entered_amount": null, "shares": null, "tags": [] }
      ],
      "credits": [
        { "element_type": 1, "payment_method_type": 2, "account_id": 2, "account_name": "三菱UFJ銀行 用賀出張所", "amount": 14000, "shares": null, "installment_count": 1, "installment_fee": 0, "revolving": false, "paid_by_card": false }
      ],
      "original_journal_id": 14,
      "payment_date_overridden": false,
      "installment_number": null,
      "installment_count": null,
      "revolving_payment": false,
      "direct_debit_journal_id": null,
      "direct_debit_journal_ids": []
    }
  ],
  "page": 1,
  "per_page": 50,
  "total_count": 1,
  "account_totals": null
}
```

- `account_name`: 科目の名前。科目を引けない場合は `null`
- `shares`: 株の銘柄の株数（借方は開始残高・買いで増える分、貸方は売りで減る分。[株の売買 API](stock_trades.md)）。それ以外の明細は `null`
- `asset_type`（借方）: 資産の明細の口座の種別（6 = 立替金など。[口座](accounts.md)と同じ値）。資産以外の明細は `null`
- `account_totals`: `element_type` と `account_id` で科目を指定したときだけ、条件に合う仕訳全体（全ページ）での、その科目（費用・収益科目は子科目も含む）の借方合計・貸方合計（`{ "debit_total": 1620, "credit_total": 0 }`）。指定しないときは `null`。立替金なら、借方が立て替えた額、貸方が精算した額
- `tags`（借方）: 明細に付いているタグ（`{ "id", "name" }` の配列。お買い物の費用の明細だけ。付いていなければ空配列）
- `original_journal_id`: この仕訳が引き落とし仕訳の場合、元のカード払い仕訳の ID。それ以外は `null`
- `payment_date_overridden`: 引き落とし仕訳の日付を手で変えた場合は `true`（[引き落とし日の変更 API](direct_debit_journals.md)）。引き落とし仕訳以外は `false`
- `installment_count` / `installment_fee`（貸方）: 分割払い（M49）の回数と手数料の合計。1 回払いは 1 と 0
- `installment_number` / `installment_count`: 分割払いの引き落とし仕訳の場合、何回目か・何回払いか。それ以外は `null`
- `revolving`（貸方）: リボ払い（M50）にしたカード払い（あとからリボ・リボの開始残高）。引き落とし仕訳は無く、[リボ払い API](revolvings.md) の残高に積む
- `paid_by_card`（貸方）: 引き落とし先がカードのカード（M53。キャリア決済など）での払い。分割・リボにできない
- `revolving_payment`: リボ払いの毎月の引き落としとして登録した仕訳か
- `direct_debit_journal_id`: この仕訳がカード払いの場合、引き落とし仕訳の ID（分割払いでは 1 回目）。それ以外は `null`
- `direct_debit_journal_ids`: この仕訳がカード払いの場合、引き落とし仕訳の ID の全部（分割払いでは何回目の順）。それ以外は空配列

### Validation Error (422 Unprocessable Entity)

```json
{
  "errors": ["To must not be earlier than from"]
}
```

- `element_type` と `account_id` の片方だけ、`element_type` が 1〜5 以外、ID が 1 以上の整数でない場合、`kind` が上の表に無い場合も 422

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
