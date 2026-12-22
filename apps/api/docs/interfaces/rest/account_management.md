# 口座・カード・費用科目の管理 API

口座（現金・預金・電子マネー・証券口座・投資）、クレジットカード、費用科目を追加・変更・削除する REST API。一覧の取得は [勘定科目マスタ API](accounts.md) と、下の `GET /credit-cards`

---

## Endpoint

```text
POST   /asset-accounts
PUT    /asset-accounts/{id}
DELETE /asset-accounts/{id}

GET    /credit-cards
POST   /credit-cards
PUT    /credit-cards/{id}
DELETE /credit-cards/{id}

GET    /expense-accounts
POST   /expense-accounts
PUT    /expense-accounts/{id}
DELETE /expense-accounts/{id}

GET    /revenue-accounts
POST   /revenue-accounts
PUT    /revenue-accounts/{id}
DELETE /revenue-accounts/{id}

GET    /me
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- 口座・カードは、認証済みユーザーのものだけ扱える。他ユーザーのものは、存在しないものと同じ 404 を返す
- 費用科目・収益科目は、全ユーザー共通の科目（`user_id` が NULL）と認証済みユーザー自身の科目を扱える（M27）。共通の科目を追加・変更・削除できるのは管理者（`users.admin`）だけで、管理者でなければ 403（`common_account_forbidden`）。他ユーザーの自分だけの科目は、存在しないものと同じ 404
- 追加・変更は、本文に新しい `next_token` を返す（エラー時も、401 を除いて返す）
- 削除は成功時に本文を返さない（204）。新しいトークンはレスポンスヘッダ `X-Next-Token` で返す
- `GET /credit-cards` は配列を返すため、新しいトークンはレスポンスヘッダ `X-Next-Token` で返す

## 共通のルール
- 仕訳か決まった支払いで使われている科目と、[予算](budgets.md)の対象の費用科目は、名前（とカードの締め日・支払日・引き落とし口座）だけ変えられる。削除と種別・親の変更は、使われていない科目だけ。仕訳の明細と決まった支払いは科目を ID で参照していて外部キーが無いため、消すと仕訳の一覧に「不明な科目」が出て、月次の支出から抜けてしまう（決まった支払いは登録できなくなる）
- 一覧の `in_use` が true の科目が、使われている科目
- 名前は前後の空白を取り除き、50 文字まで。同じ名前は作れない（口座・カードは本人の中で、費用科目は同じ親の中で）

## 口座

### Body（POST / PUT）

```json
{
  "name": "みずほ銀行 玉川支店",
  "asset_type": 2
}
```

| Name       | Required | Description |
| ---------- | -------- | ----------- |
| name       | Yes      | 口座の名前 |
| investment_kind | 種別「投資」のとき | 1 = 株式（銘柄ごとに株数で管理）、2 = 投資信託・年金（ファンドごとに購入金額だけで管理。[積立 API](fund_purchases.md)）。ほかの種別では無視する |
| reserved_amount | No | 取り置き額（M47。0〜2,000,000,000 の整数の円）。[使えるお金](available_money.md)の計算で、口座の残高から除く。現金・預金・電子マネーだけが持ち、ほかの種別では 0 にする。省略すると、追加では 0、変更では今の額のまま（取り置きを持てない種別へ変えたときは 0） |
| asset_type | Yes      | 1 = 現金, 2 = 預貯金, 3 = 電子マネー, 4 = 証券口座（預り金）, 5 = 投資（iDeCo・積立 NISA・株式など）, 6 = 立替金（立て替えた相手ごと。[精算 API](settlement_journals.md)）, 7 = ポイント（お店・サービスのポイント。1 ポイント = 1 円）（一覧の `payment_method_type` と同じ値） |

- 投資の区分は、使われている口座でも変えられる。ただし、株数を持つ明細（株の開始残高・売買）がある口座は、投資信託・年金にできない（`asset_account_has_shares`、422）
- 現金の口座は 1 つだけ（現金の預け入れが、現金の口座が 1 つに決まることを前提にしているため）
- 次の口座は「使われている」扱いで、削除と種別の変更ができない: 仕訳か決まった支払いで使われている口座、カードの引き落とし口座になっている預金口座
- 開始残高は [開始資産登録 API](asset_opening_journals.md) で登録する

## クレジットカード

カードは、負債科目（クレジットカード払い）と引き落とし設定（締め日・支払日・引き落とし口座）の組で、いつも一緒に登録・変更・削除する。`id` は負債科目の ID（お買い物登録の支払い方法の `account_id` と同じ）。

### `GET /credit-cards`

```json
[
  {
    "id": 3,
    "name": "tcard",
    "cutoff_day": 10,
    "payment_day": 27,
    "bank_account_id": 2,
    "bank_account_name": "三菱UFJ銀行 用賀出張所",
    "payment_card_id": null,
    "payment_card_name": null,
    "revolving_method": "principal_fixed",
    "revolving_monthly_amount": 10000,
    "revolving_annual_rate": 15.0,
    "in_use": true
  }
]
```

- 負債科目のうち、クレジットカード払いだけを返す（借入金・キャッシングは返さない）
- 引き落とし設定の無いカードは、`cutoff_day` などを null にして返す。設定が無いままカードで払うと `credit_card_setting_not_found` になるので、変更から登録する

### Body（POST / PUT）

```json
{
  "name": "JAL",
  "cutoff_day": 15,
  "payment_day": 10,
  "bank_account_id": 2
}
```

| Name            | Required | Description |
| --------------- | -------- | ----------- |
| name            | Yes      | カードの名前。本人の負債科目の中で重ならないこと |
| cutoff_day      | Yes      | 締め日（1〜31）。月に無い日は月末として扱う |
| payment_day     | Yes      | 支払日（1〜31）。月に無い日は月末として扱い、土日・祝日は翌営業日にずらす |
| bank_account_id | どちらか 1 つ | 引き落とし口座。本人の預金口座だけ |
| payment_card_id | どちらか 1 つ | 引き落とし先のカード（M53。キャリア決済を携帯料金を払うカードにつなぐなど）。本人のカードで、自分の引き落とし先が預金口座のものだけ |
| revolving_method | No      | リボ払い（M50）の方式。`principal_fixed`（元金定額）、`total_fixed`（元利定額）、`null`（設定なし）。本文に無ければリボの設定は変えない |
| revolving_monthly_amount | revolving_method があれば Yes | 毎月の額（1 以上の整数）。元金定額は元金、元利定額は利息込み |
| revolving_annual_rate | revolving_method があれば Yes | 年率（%、0〜100、小数 2 桁まで） |

- 締め日・支払日・引き落とし口座を変えても、登録済みの引き落とし仕訳は変えない（新しい設定は、これから登録するカード払いから使う。日付は [引き落とし日の変更 API](direct_debit_journals.md) で個別に直せる）
- 変更のとき引き落とし設定が無ければ作る
- 未払いの残高は [開始負債登録 API](liability_opening_journals.md) で登録する。リボ払いの残高は [リボ払い API](revolvings.md) の開始残高で登録する
- リボの設定があるカードだけ、リボ払いを使える。リボにしたカード払い（開始残高も）があるカードは、リボの設定を外せない（`revolving_in_use`）

#### 引き落とし先がカードのカード（M53）
- キャリア決済のように、ほかのカードに請求されるもの。支払日（`payment_day`）は、そのカードに請求される日（土日・祝日でずらさない）
- カードで払うと、支払日に「借方 このカード / 貸方 払うカード（1 回払い）」の引き落とし仕訳ができ、そこから払うカードの締め日・支払日で口座の引き落とし仕訳ができる（2 段）。元の仕訳を直したり消したりすると、2 段ともそろって作り直す・消える
- 引き落とし先に選べるのは、引き落とし先が預金口座のカードだけ（違うと 404 `payment_card_not_found`。自分自身も）。ほかのカードの引き落とし先になっているカードは、引き落とし先をカードにできない（422 `payment_card_in_use`）。引き落とし先になっているカードは削除できない（`credit_card_in_use`）
- 分割払い・リボ払いにできない（`revolving_method` は null だけ。変更で引き落とし先をカードにすると、リボの設定は外す）。払うカードへの請求の引き落とし仕訳も、リボにしたり日付を変えたりできない

## 費用科目・収益科目

収益科目（`/revenue-accounts`）は、費用科目と同じルール・同じ本文で扱う。エラーコードの頭だけが違う（`expense_account_*` / `revenue_account_*`）。

### Body（POST / PUT）

```json
{
  "name": "食材",
  "parent_id": 1,
  "common": false
}
```

| Name      | Required | Description |
| --------- | -------- | ----------- |
| name      | Yes      | 科目の名前。同じ親の中で重ならないこと |
| parent_id | No       | 親の科目の ID。省略または null でトップレベルの科目になる |
| common    | No       | true なら全ユーザー共通の科目（管理者だけ）、false なら本人だけの科目。追加では省略すると本人だけ、変更では省略すると今のまま |

- 親子の 2 階層。親にできるのは、親の無い科目だけ（自分自身は除く）
- 共通の科目の親は共通の科目だけ。本人だけの科目の親は、共通の科目か本人の科目（共通の「食費」の下に本人だけの「おやつ」を作れる）
- 名前の重複: 本人だけの科目は、本人に見える科目（共通 + 本人）の同じ親の中で比べる。共通の科目は、全ユーザーの科目の同じ親の中で比べる（誰かの本人だけの科目と同じ名前の共通の科目は作れない）。DB でも、本人だけの科目はユーザーの中で一意（`index_*_on_own_name`）
- 使われているかは、全ユーザーの仕訳で判定する（費用科目は借方、収益科目は貸方。本人だけの科目は本人しか使えない）
- 子科目のある科目は、削除できず、親も設定できない（3 階層にしないため）。子科目には他のユーザーの本人だけの科目も数える
- 共通か本人だけかの切り替え（変更の `common`）は管理者だけ。管理者でなければ 403（`common_account_forbidden`）
  - 本人だけ → 共通: 管理者の本人だけの科目を共通にする。親は共通の科目か親なしで、名前は全ユーザーの科目の同じ親の中で重ならないこと。仕訳はそのまま。本人だけの子科目は本人だけのまま残る
  - 共通 → 本人だけ: 管理者の本人だけの科目にする。管理者以外のユーザーが仕訳・決まった支払い・予算で使っているか、管理者以外の子科目（他のユーザーの本人だけの科目か、共通の科目）があれば 422（`expense_account_used_by_others` / `revenue_account_used_by_others`）。他の人の仕訳から科目が見えなくなるのを防ぐため

### 一覧（GET）

```json
[
  { "id": 1, "name": "食費", "parent_id": null, "common": true, "in_use": true, "has_children": true },
  { "id": 9, "name": "おやつ", "parent_id": 1, "common": false, "in_use": false, "has_children": false }
]
```

- 共通の科目と、本人だけの科目を返す。`common` は共通の科目なら true

## ログインしているユーザー（`GET /me`）

```json
{ "name": "masa", "admin": true }
```

- 管理者（`admin` が true）だけが、共通の科目を変えられる。画面はこれで、共通の科目の変更・削除のボタンと「共通」の選択を出し分ける

## Response

### Success
| API | Status | Body |
| --- | ------ | ---- |
| `POST` | 201 Created | `{ "id": 7, "next_token": "..." }` |
| `PUT` | 200 OK | `{ "id": 7, "next_token": "..." }` |
| `DELETE` | 204 No Content | なし |

### Errors
| Status | error / errors | 内容 |
| ------ | -------------- | ---- |
| 404 | `asset_account_not_found` | 口座が存在しない、または他ユーザーの口座 |
| 404 | `credit_card_not_found` | カードが存在しない、他ユーザーのカード、またはクレジットカードではない負債科目 |
| 404 | `bank_account_not_found` | 引き落とし口座が、本人の預金口座ではない |
| 403 | `common_account_forbidden` | 管理者でないユーザーが、共通の科目を追加・変更・削除しようとした |
| 404 | `expense_account_not_found` / `revenue_account_not_found` | 費用科目・収益科目が存在しない、または他ユーザーの科目 |
| 422 | `errors` | 本文のバリデーションエラー |
| 422 | `duplicate_account_name` | 同じ名前の科目がある |
| 422 | `cash_account_already_exists` | 現金の口座はすでにある |
| 422 | `asset_account_in_use` | 使われている口座の削除・種別の変更 |
| 422 | `asset_account_has_shares` | 株数を持つ明細がある口座を、投資信託・年金にしようとした |
| 422 | `credit_card_in_use` | 使われているカードの削除 |
| 422 | `revolving_in_use` | リボにしたカード払いのあるカードの、リボの設定を外そうとした |
| 422 | `expense_account_in_use` / `revenue_account_in_use` | 使われている科目の削除・親の付け替え |
| 422 | `expense_account_has_children` / `revenue_account_has_children` | 子科目のある科目の削除・親の設定 |
| 422 | `expense_account_used_by_others` / `revenue_account_used_by_others` | 共通の科目を本人だけにしようとしたが、他のユーザーが使っているか、管理者以外の子科目がある |
| 422 | `invalid_parent` | 親が存在しない、子科目、自分自身、共通の科目の親に本人だけの科目、または他ユーザーの科目 |

```json
{
  "error": "asset_account_in_use",
  "next_token": "eyJhbGciOiJIUzI1NiJ9..."
}
```

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```
