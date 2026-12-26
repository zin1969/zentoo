# 仕訳登録 API

借方・貸方を指定して仕訳（お買い物など）を登録する REST API

---

## Endpoint

```text
POST /journal-entries
```

## Authentication / Authorization
- Authorization ヘッダに Bearer トークンを指定する
- トークンはワンタイムであり、レスポンスごとに更新される
- 仕訳の持ち主は認証済みユーザーになる（リクエストに持ち主は指定しない。`user_id` を送っても無視される）
- 使える科目: 資産・負債科目は本人のもののみ。費用・収益・資本科目は共通科目（全ユーザー共通）と本人の科目

## Request

### Headers
| Name          | Required | Description             |
| ------------- | -------- | ----------------------- |
| Authorization | Yes      | Bearer {one-time-token} |
| Content-Type  | Yes      | application/json        |

### Body

```json
{
  "date": "2026-07-19",
  "store_name": "ピザーラ",
  "debits": [
    { "element_type": 5, "account_id": 10051, "amount": 1000, "item_name": "ピザ", "tag_ids": [3] },
    { "element_type": 5, "account_id": 10052, "amount": 1080, "item_name": "ビール", "tax_rate": 8, "tax_excluded_amount": 1000 }
  ],
  "credits": [
    { "element_type": 1, "payment_method_type": 1, "account_id": 5, "amount": 2080 }
  ]
}
```

- `element_type`: 1 = 資産, 2 = 負債, 3 = 資本, 4 = 収益, 5 = 費用
- `payment_method_type`（貸方）: 資産科目は口座の種別と同じ値（1 = 現金, 2 = 預貯金, 3 = 電子マネー, 4 = 証券口座, 5 = 投資, 6 = 立替金, 7 = ポイント）。負債科目は 1 = 借入金, 2 = キャッシング, 3 = クレジットカード払い
- `store_name` と、借方の `item_name` は省略できる（`null`・空も可）。かんたん入力（M56）は、お店が空なら `null`、品目名は省いて登録する
- 借方の合計と貸方の合計は一致していること
- 立て替え（M19）: ほかの人・会社の分は、借方に立替金の口座（種別 6）の明細（`element_type` = 1、税込の金額）で入れる。支出には入らず、立替金の残りになる。全額を立て替えたときは、借方が立替金の明細だけでもよい。返してもらったら [精算 API](settlement_journals.md) で登録する
- もらったポイント（M33）: レシートでもらったポイントは、借方にポイントの口座（種別 7）の明細（`element_type` = 1、1 ポイント = 1 円）、貸方に収益科目（`element_type` = 4、`payment_method_type` = 0。ふつうは共通の「ポイント」）の明細を、同じ額で入れる。ポイントの口座の借方の合計と収益の貸方の合計が違うと `earned_points_mismatch`（422）。収益の貸方は、もらったポイントのためだけに使える（収入は[収入登録](income_journals.md)で入れる）。もらったポイントは月次の収支の収入に入り、支出は変わらない。ポイントで払った分は、貸方にポイントの口座（`payment_method_type` = 7）で入れる

  ```json
  {
    "debits": [
      { "element_type": 5, "account_id": 10051, "amount": 1000, "item_name": "パン" },
      { "element_type": 1, "account_id": 21, "amount": 10, "item_name": "もらったポイント" }
    ],
    "credits": [
      { "element_type": 1, "payment_method_type": 1, "account_id": 5, "amount": 1000 },
      { "element_type": 4, "payment_method_type": 0, "account_id": 3, "amount": 10 }
    ]
  }
  ```
- `tag_ids`（借方。任意）: 明細に付けるタグの ID（10 個まで）。本人のタグだけ、費用の明細にだけ付けられる。存在しないタグ・他ユーザーのタグは `tag_not_found`（404）、費用以外の明細へのタグは `tags_only_for_expense_debits`（422）。タグは [タグ API](tags.md) で作る
- `tax_rate` / `tax_excluded_amount`（借方。任意）: 外税のレシートで登録した明細の税率（0〜100 の整数の %）と税抜の金額（0〜`amount`）。2 つは一緒に送る。`amount` は消費税を足した税込の金額で、残高・集計は `amount` で計算する（この 2 つは修正画面の表示のためだけに保存する）。値が範囲外・片方だけは `errors`（422）、費用以外の明細に付けると `tax_only_for_expense_debits`（422）
- 値引き（M37。任意）: お買い物登録で入れた値引きを、修正・コピーで元の通りに開くために保存する。`amount` は値引きのあとの金額のままで、残高・集計は `amount` で計算する。API は値の範囲だけを確かめ、値引きと `amount` が合っているかは確かめない（計算は Web）
  - `discount_value` / `discount_unit`（借方）: 明細ごとの値引き。`discount_unit` は `"yen"`（円）か `"percent"`（%）、`discount_value` は 0 以上の整数（% は 100 まで）。2 つは一緒に送る。費用の明細にだけ付けられる
  - `entered_amount`（借方）: 値引きのある仕訳で、明細に入れた金額（値引きの前。外税のときは税抜）。0 以上の整数。費用の明細にだけ付けられる（% の値引きは、値引きのあとの金額から元の金額へ戻せないため）
  - `subtotal_discount_value` / `subtotal_discount_unit`（仕訳）: 小計からの値引き（税の前。税込のレシートでは全体の値引き）。単位と範囲は明細ごとの値引きと同じ
  - `total_discount`（仕訳）: 合計からの値引き（税の後。外税のレシート）。0 以上の整数の円
  - 値が範囲外・片方だけは `errors`（422）。費用以外の明細に値引き・`entered_amount` を付ける、または費用の明細の無い仕訳にレシート全体の値引きを付けると `discounts_only_for_expense_debits`（422）

  ```json
  {
    "subtotal_discount_value": 5, "subtotal_discount_unit": "percent", "total_discount": 110,
    "debits": [
      { "element_type": 5, "account_id": 10061, "amount": 1394, "item_name": "シャツ", "tax_rate": 10, "tax_excluded_amount": 1368, "discount_value": 20, "discount_unit": "percent", "entered_amount": 1800 }
    ]
  }
  ```

## クレジットカード払いの引き落とし仕訳

貸方が負債科目のクレジットカード払い（`element_type` = 2、`payment_method_type` = 3）の場合、登録と同時に引き落とし日の仕訳が自動で作られる。

- 日付: カード設定の締日・支払日から計算する。月に存在しない日（2 月 30 日など）は月末日に丸め、土日・祝日・銀行休日なら翌営業日にずらす
- 借方: カードの負債科目（項目名は元の仕訳の借方の項目名をカンマでつないだもの）、貸方: カード設定の引き落とし口座
- 元の仕訳と引き落とし仕訳は `direct_debit_journals` で紐付く
- 祝日・銀行休日は `holidays` テーブルの登録期間のみ考慮される（未登録の期間は土日だけで判定）

### 分割払い（M49）

カード払いの貸方に `installment_count`（支払い回数、2〜60）と `installment_fee`（手数料の合計、円）を入れると分割払いになる。省略・`null` は 1 回払い・手数料 0。

```json
{ "element_type": 2, "payment_method_type": 3, "account_id": 3, "amount": 120000, "installment_count": 12, "installment_fee": 6000 }
```

- 引き落とし仕訳を回数分作る。i 回目の日付は、1 回目の引き落とし日（上の計算）の i−1 か月後の支払日（月に無い日は末日、休日は翌営業日）
- 元金（`amount`）と手数料は、それぞれ回数で等分し、割り切れない端数は 1 回目に入れる
- 引き落とし仕訳の借方: カードの負債科目（元金）と、費用「手数料」（本人が使える科目から名前で探す。共通の科目のほか、管理画面で足した本人だけの科目・子科目も。トップレベル → 本人だけの科目 → 古い科目の順に選ぶ。項目名は「分割払いの手数料」。その回の手数料が 0 なら作らない）。貸方: 引き落とし口座（元金 + 手数料）
- 手数料は引き落としの日の費用になる（買った日には入らない）。カードの使用額は元金だけ
- `direct_debit_journals` に何回目か（`installment_number`）・何回払いか（`installment_count`）を持つ（1 回払いは `null`）
- 2 回以上はカード払いの貸方だけ。1 回払いの手数料は 0 だけ。違反は `errors`（422）、DB の制約に当たると `invalid_installment`（422）
- 引き落とし先がカードのカード（M53。キャリア決済など）は分割にできない（`invalid_installment`）
- 費用「手数料」が無いと `installment_fee_account_not_found`（422）

カード払いの貸方の `revolving: true` は、リボ払い（M50）にしたカード払い。修正で作り直すときに受け渡すためのもので、引き落とし仕訳は作らない（1 回払いのカード払いだけ。リボにするのは [リボ払い API](revolvings.md)）。カードにリボの設定が無いと `revolving_not_set`（422）。

請求書で払う後払い（M52）の貸方（`element_type` 2、`payment_method_type` 4）は、`due_date`（YYYY-MM-DD）で払う期日を渡せる（[後払い API](pay_laters.md)）。
- 買うごとに請求するサービス: 渡した期日。省略したら買った日 + 目安の日数
- 月ごとにまとめて請求するサービス: 締め日と期日から決める（渡しても使わない）
- 買った日より前の期日・後払い以外の貸方の期日は `invalid_due_date`（422）、サービスに請求の仕方の設定が無いと `pay_later_setting_not_found`（422）

## Response

### Success (201 Created)

```json
{
  "journal_id": 456,
  "next_token": "abc.def.ghi"
}
```

### Validation Error (422 Unprocessable Entity)

```json
{
  "errors": ["Validation failed: Date can't be blank"],
  "next_token": "abc.def.ghi"
}
```

### Unbalanced (422 Unprocessable Entity)

```json
{
  "error": "unbalanced_journal",
  "next_token": "abc.def.ghi"
}
```

### Credit Card Setting Not Found (422 Unprocessable Entity)

カード払いの科目に、締日・支払日・引き落とし口座の設定がない場合。

```json
{
  "error": "credit_card_setting_not_found",
  "next_token": "abc.def.ghi"
}
```

### Discounts Only For Expense Debits (422 Unprocessable Entity)

費用以外の明細に値引きがある、または費用の明細の無い仕訳にレシート全体の値引きがある。

```json
{
  "error": "discounts_only_for_expense_debits",
  "next_token": "abc.def.ghi"
}
```

### Invalid Installment (422 Unprocessable Entity)

分割払いの回数・手数料が、カード払いの貸方でない、または範囲の外（`invalid_installment`）。分割払いの手数料を入れる費用「手数料」（本人が使える科目から名前で探す）が無い（`installment_fee_account_not_found`）。リボ払いのカード払いで、カードにリボの設定が無い（`revolving_not_set`）。

```json
{
  "error": "invalid_installment",
  "next_token": "abc.def.ghi"
}
```

### Earned Points Mismatch (422 Unprocessable Entity)

もらったポイント（ポイントの口座の借方）と収益の貸方の額が違う。片方だけのときも含む。

```json
{
  "error": "earned_points_mismatch",
  "next_token": "abc.def.ghi"
}
```

### Authorization Error (401 Unauthorized)

```json
{
  "error": "unauthorized"
}
```

### Not Found (404 Not Found)

借方・貸方のいずれかの科目が存在しない、または使えない科目（他ユーザーの資産・負債・費用・収益・資本科目）の場合。両者は区別しない。

```json
{
  "error": "account_not_found",
  "next_token": "abc.def.ghi"
}
```

## Notes

- 成功・バリデーションエラー・業務エラーの場合、`next_token` を返却する
- 認可エラー（401）の場合、`next_token` は返却しない
