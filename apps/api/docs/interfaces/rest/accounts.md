# 勘定科目マスタ API

認証済みユーザーの勘定科目を取得する REST API。追加・変更・削除は [口座・カード・費用科目の管理 API](account_management.md)

---

## Endpoint

```text
GET /asset-accounts
GET /liability-accounts
GET /expense-accounts
GET /revenue-accounts
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 資産・負債科目は認証済みユーザーのもののみ返す（他ユーザーの科目は返らない）
- 費用科目・収益科目は、全ユーザー共通の科目（`user_id` が NULL）と認証済みユーザー自身の科目を返す
- 配列を返すため本文に `next_token` は含めない。新しいトークンはレスポンスヘッダ `X-Next-Token` で返す（画面を開いたままでも期限切れにならないよう、BFF が Cookie を更新する）

## Request

### Headers
| Name          | Required | Description  |
| ------------- | -------- | ------------ |
| Authorization | Yes      | Bearer {token} |

## Response

### Success (200 OK)

`GET /asset-accounts`

```json
[
  { "id": 1, "name": "現金", "element_type": 1, "payment_method_type": 1, "investment_kind": null, "reserved_amount": 0, "in_use": true }
]
```

- `payment_method_type`: 1 = 現金, 2 = 預貯金, 3 = 電子マネー, 4 = 証券口座（預り金）, 5 = 投資（iDeCo・積立 NISA・株式など）, 6 = 立替金（立て替えた相手ごと）, 7 = ポイント（お店・サービスのポイント。1 ポイント = 1 円）
- `investment_kind`: 種別「投資」の区分。1 = 株式（銘柄ごとに株数で管理する。株の売買・保有株）、2 = 投資信託・年金（ファンドごとに購入金額だけで管理する。積立）。種別「投資」以外は null
- `reserved_amount`: 取り置き額（M47。使わずにとっておきたい額で、[使えるお金](available_money.md)の計算から除く）。現金・預金・電子マネー以外は 0
- `in_use`: 仕訳か決まった支払いで使われているか、カードの引き落とし口座になっている。true の口座は名前だけ変えられる

`GET /liability-accounts`

```json
[
  { "id": 1, "name": "JAL", "element_type": 2, "payment_method_type": 3, "pay_later": null, "paid_by_card": false },
  { "id": 5, "name": "NP後払い", "element_type": 2, "payment_method_type": 4, "pay_later": { "billing_type": "per_purchase", "due_days": 14 }, "paid_by_card": false }
]
```

`payment_method_type`: 1 = 借入金, 2 = キャッシング, 3 = クレジットカード払い, 4 = 請求書で払う後払い（M52）

`paid_by_card`: 引き落とし先がカードのカード（M53。キャリア決済など）。分割払い・リボ払いにできない

`pay_later`: 後払いの請求の仕方（[後払い API](pay_laters.md)）。`billing_type` は `monthly`（月ごとにまとめて請求）か `per_purchase`（買うごとに請求）、`due_days` は買うごとに請求するサービスの、期日までの日数の目安。後払い以外は `null`

`GET /expense-accounts`

```json
[
  { "id": 1, "name": "食費", "parent_id": null, "in_use": false, "has_children": true },
  { "id": 5, "name": "外食費", "parent_id": 1, "in_use": true, "has_children": false }
]
```

- `parent_id`: 親の科目の ID（トップレベルの科目は null）
- `in_use`: 仕訳（全ユーザー）か決まった支払いで使われている。true の科目は名前だけ変えられる
- `has_children`: 子科目がある。true の科目は削除できない

`GET /revenue-accounts`（収益科目）も、同じ形で返す

### Authentication Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
