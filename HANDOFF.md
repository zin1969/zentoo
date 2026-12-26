# HANDOFF

zentoo の引き継ぎメモ。作成日: 2026-10-30、最終更新: 2026-12-27。詳しい手順や仕様は `docs/` を見る。このファイルは「いまどこにいて、次に何をするか」だけを書く。

## プロジェクト

複式簿記ベースのお小遣い帳。個人利用（ユーザーは 1 人、`masa`）。

- `apps/api`: Rails 8.1 API（RSpec、PL/pgSQL の DB 関数・トリガー）
- `apps/web`: Next.js 16 の BFF（React 19、Tailwind 4、TypeScript）
- PostgreSQL
- `docs/`、`design/openapi`、`db/archive`

主な文書:

- [docs/milestones.md](docs/milestones.md): マイルストーンと進捗（正）
- [docs/outline.md](docs/outline.md): 全体像
- [docs/deployment.md](docs/deployment.md): 本番の手順書
- [docs/development.md](docs/development.md): 開発の手順
- [docs/rules/rails_db_logic_coding_standards.md](docs/rules/rails_db_logic_coding_standards.md): DB ロジックの規約

## 目指すこと

- まずは自分と家族のため（家族の感想を最優先）。将来は若い人にも使ってもらい、カードの使い過ぎに使う前・引き落としの前に気づける道具にしたい（若い人のカード破産を減らし、SDGs の貧困対策に少しでも役立てたい）。2026-12-09 に決めた。
- 次に作るものを選ぶときは、「家族に役立つか」に加えて「若い人の使い過ぎ防止にもつながるか」を基準にする。自動連携は追いかけず、既製品にできないところを深くする。
- 詳しくは `docs/milestones.md` の「目指すこと」（強み・弱み、候補の機能、他の人に使ってもらう前に考えること）。

## 進め方のルール

- マイルストーンは 1 つずつ。同時に複数を進めない。
- Web を変えたら、`npx tsc --noEmit` と `npm run lint` の両方を案内する。Rails を変えたら、RSpec と一緒に `bin/rubocop` と `bin/brakeman --no-pager` も案内する（CI が実行する。`docs/development.md` の「テストと CI 相当のチェック」）。
- 「完了」は次の 4 つがそろったとき: API（RSpec）、Web 画面（実機確認）、仕様書（OpenAPI と `apps/api/docs/interfaces/rest`）、CI が緑。
- 役割分担:
  - ユーザーが `git push origin main` で push し（2026-12-12 から。`~/.ssh/config` で github.com に zin1969 の鍵を使う。`git_zin1969` の alias は無くなった）、Docker / Vagrant のコマンドを実行して出力を貼る。
  - アシスタントはファイルを編集し、ローカルでコミットする。コミットの末尾に、作業したモデルの `Co-Authored-By` を付ける。コミットメッセージは英語、ユーザーへの返答は日本語。
- Mac には node / npm / docker がない。Docker は Vagrant の中で動く。
- 開発環境で Rails の変更が画面に出ないときは、`docker compose -f docker-compose/docker-compose.yaml restart api` を案内する（2026-12-23、M53 で api が古いコードのまま動いていた）。新しい画面が 404 のときは `restart next`。

## 現在の状態

- **M0〜M22・M24〜M55 は完了**（M23 は保留。M5・M6 は 2026-11-20、M7〜M9 は 2026-11-21、M10〜M12 と改善「外税のレシート」は 2026-11-22、M13 は 2026-11-25、M14 は 2026-11-26、M15・M16 は 2026-11-27、M17〜M20 は 2026-11-28、M21 は 2026-12-01、M22 は 2026-12-02、M24 は 2026-12-03、M25 は 2026-12-04、M26〜M32 は 2026-12-05、M33・M34 は 2026-12-08、M35〜M40 は 2026-12-09、M41〜M45 は 2026-12-10、M46・M47 は 2026-12-11、M48 は 2026-12-12、M49 は 2026-12-16、M50 は 2026-12-17、M51・M52 は 2026-12-22、M53 は 2026-12-23 に完了）。
- 追加で完了したもの: 開始負債の登録、ダミー費用科目 `root` の廃止（親なし = トップレベル）。
- **2026-12 から本番で本運用中**（今までの方法と並行）。本番の仕訳は 2026-11-30 の開始残高から始まる（テストの仕訳は M21 で全部消した）。本番には実データしかない。
- 本番: Kamal でデプロイ（手順は `docs/deployment.md` の「さくらの VPS + Kamal」）。日次バックアップは VPS の cron で日本時間 4 時に `ops/backup_postgres.sh`、Google Drive に rclone の crypt で暗号化して保管。crypt のパスワード 2 つと masa のパスワードは、ユーザーがパスワード管理ツールに保管。`rclone.conf` は保管も表示もしない。
- 仕訳は全種類で削除でき（DB から完全に消す。カード払いは引き落とし仕訳も一緒に消える）、お買い物・収入・振替・精算の仕訳は修正できる（作り直すので ID が変わる）。それ以外の仕訳（開始残高・株の売買など）は、削除して登録し直す。
- 引き落とし仕訳は、日付だけを手で変えられる（`direct_debit_journals.payment_date_overridden` が true になる）。元のお買い物を修正しても、同じカード 1 枚での支払いのままで、買った日より前にならなければ、変えた日を引き継ぐ。
- 口座・カード（引き落とし設定ごと）・費用科目・収益科目は、管理画面 `/accounts` から追加・変更・削除できる（タグは名前の変更と削除だけ）。仕訳か決まった収支で使っている科目は名前（とカードの設定）だけ変えられ、削除できない（`Accounts::AccountUsage.used`）。費用科目・収益科目は共通の科目（`user_id IS NULL`）と自分だけの科目があり、親子の 2 階層（M27）。管理画面の使い勝手（欄の折り畳み、口座の絞り込み）は `docs/milestones.md` の「後回し」。
- 預金口座の通帳（`/bank-account-ledgers`）で、繰越から積み上げた残高と、未来の引き落とし予定、残高の不足が見られる。カードの引き落としは同じ日・同じカードの分を 1 行にまとめる（DB 関数 `get_bank_account_ledger`）。
- 収入は「収入登録」（`/income-journals`）で登録・修正できる（借方: 入金先の口座、貸方: 収益科目）。収益科目（`revenue_accounts`）は費用科目と同じく共通・親子 2 階層で、管理画面から管理する。月次の画面は「月次の収支」（収入・支出・収支）。
- 引き出し・預け入れ・口座間の振替・電子マネーへのチャージは「振替」（`/transfer-journals`）で登録・修正できる。カードからのチャージは引き落とし仕訳を自動で作る。Web の「現金の預け入れ」画面は振替にまとめた（Rails の `POST /cash-deposit-journals` は残している）。
- お買い物の明細にタグ（目的）を付けられる（`tags` はユーザーごと、明細とは多対多の `debit_tags`）。画面は明細ごとに 1 つで、お買い物登録でその場で作る。「タグの集計」（`/tag-reports`）で 1 年分を月ごとに見られる（DB 関数 `get_tag_monthly_totals`・`get_tag_items`）。
- お買い物登録で、外税のレシートを「税抜（外税）」に切り替えて、明細ごとの税抜の金額と税率（10% / 8% / その他の数値）で登録できる（2026-11-22 完了）。消費税は税率ごとの合計から切り捨てで計算し、手で直せる。明細の `amount` は税込のままで、表示のために `tax_rate`・`tax_excluded_amount` を保存する（計算は `apps/web/src/lib/journals/consumptionTax.ts`）。修正では税抜の状態で開く。
- 決まった収支（家賃・サブスク・給料など）を設定し、回ごとに確かめてから登録できる（M13、2026-11-25 完了）。画面は「決まった収支」（`/recurring-entries`、設定は `/recurring-entries/settings`）。コードと仕様書の名前は `recurring_entries`（`recurring_entries` と回の記録 `recurring_entry_occurrences`）。周期は月単位（N ヶ月ごとの D 日、31 は月末）と週単位（N 週ごとの何曜日）で、予定日は DB 関数 `get_recurring_dates`。自動では登録しない。仕訳を修正（作り直し）しても回の記録は付いたまま。決まった振替（M17）も同じ仕組み。
- 仕訳一覧の「コピー」で、お買い物・収入・振替を同じ内容（日付は今日）で新しく登録できる（M14、2026-11-26 完了）。画面は `/journal-entries/{id}/copy` など。修正画面の読み込みとフォームを `copy` で使い回している（Next.js だけ。API・DB は変えていない）。
- 仕訳一覧で、キーワード（店舗名・摘要・品目）、科目・口座・カード、タグから仕訳を探せる（M15、2026-11-27 完了）。API は `GET /journals` の `q`・`element_type` と `account_id`（組で指定。費用・収益科目は親を選ぶと子科目も含む）・`tag_id`。条件は期間と AND で、画面の「すべての期間」で期間を外せる。DB は変えていない。検索の条件は画面の中だけで持つので、修正画面などから戻ると初期値（今月・条件なし）に戻る。
- 資産の口座に種別「証券口座（預り金）」（`securities` = 4）と「投資」（`investment` = 5。iDeCo・積立 NISA・株式など）がある（M16、2026-11-27 完了）。ユーザーの毎月の流れは、銀行 → 証券口座 → 積立 NISA と、銀行 → iDeCo で、どれも振替で登録する。振替は出す元の口座の種別を貸方の `payment_method_type` に入れるので、資産の貸方の制約は 1〜5。お買い物の支払い方法は現金・電子マネーだけ、決まった収支の支払い方法は現金・預金・電子マネーだけ（Web で絞っている。API では制限していない）。
- 決まった収支で振替も設定・登録できる（M17、2026-11-28 完了）。`recurring_entries.kind` = 3（1 = 支出、2 = 収入）で、列は増やしていない（借方 `debit_account_id` が入金先の口座、貸方が出金元の口座かカード）。登録は振替と同じ DB 関数 `create_transfer_journal`（カードからのチャージは電子マネーだけで、引き落とし仕訳も自動）。摘要は `store_name`、空なら名前。振替の修正（`replace_transfer_journal`）でも回の記録を引き継ぐ。
- 現物株を銘柄ごとに、株数と取得額で管理できる（M18、2026-11-28 完了）。銘柄は種別「投資」の口座（取得額 = 口座の残高）で、明細の `shares`（資産の明細だけ）で株数を持つ。今持っている株は「開始資産登録」で株数と平均取得単価から登録する（`POST /asset-opening-journals` の `shares`、DB 関数 `create_opening_stock_balance_journal`）。売買は「株の売買」（`/stock-trades`、DB 関数 `create_stock_buy_journal`・`create_stock_sell_journal`）、一覧は「保有株」（`/stock-holdings`、`get_stock_holdings`）。相手は証券口座（預り金）だけ。買いの手数料は取得額に含め、売りは移動平均の取得額を減らし、差額を「株式売却益」（収益）か「株式売却損」（費用）に入れる。この 2 つは名前で探すので、名前を変えると売りが 422 になる。配当は収入登録で、入金先を証券口座、科目を「配当金」にして手取りの額で登録する。後の日付の売りがある銘柄には、前の日付で登録できない（移動平均が合わなくなるため。後の売りを消して日付の順に登録し直す）。売買は修正できず、株の買いは振替と同じ形でも振替として直せない。仕様は `apps/api/docs/interfaces/rest/stock_trades.md`・`stock_holdings.md`。
- 立て替えた分を精算できる（M19、2026-11-28 完了）。立替金は資産の口座の種別 6 で、相手ごとに作る（友だち・「立替金 会社」）。お買い物登録の「立て替え」の欄で自分以外の分を立替金の明細（借方の資産）にする。全額の立て替え（費用の明細 0 件）も登録・修正できる（`replace_journal_entry` が費用か本人の立替金の明細を許す）。会社の交通費は、仕事で乗った日に振替（PASMO → 立替金 会社）で付ける。振替では立替金から出せない（`receivable_requires_settlement`）。返してもらった分は「立替金の精算」（`/settlement-journals`、DB 関数 `create_settlement_journal`・`replace_settlement_journal`）で登録し、差額は少なければ費用、多ければ収益、受け取りなしは全額費用。精算の仕訳は貸方に立替金（`payment_method_type` = 6）があるもので、お買い物・振替の修正では直せない。仕訳一覧で科目を指定すると、全ページ分の借方・貸方の合計（`account_totals`）が出る（月末に精算書と突き合わせる）。借方の明細には口座の種別 `asset_type` が付く。仕様は `apps/api/docs/interfaces/rest/settlement_journals.md`。
- 費用科目かタグごとに、週・月・年の予算と使った額を見られる（M20、2026-11-28 完了）。表は `budgets`（`target_type` 1 = 費用科目・2 = タグ、`period_type` 1 = 週・2 = 月・3 = 年、月ごとの額は `monthly_amounts` の 12 個の配列）と、科目の予算から外すタグの `budget_excluded_tags`。週は月曜〜日曜、年は暦年。使った額は DB 関数 `get_budget_report` で、期間の中の日付（買った日）の費用の明細の合計（科目は子科目も含み、除くタグの付いた明細は数えない。立替金は入らない）。繰り越しは持たない（額の履歴は M26 で足した）。画面は「予算」（`/budgets`。週・月・年のタブ、前後の期間、今日までの目安、仕訳一覧へのリンク）と「予算の設定」（`/budgets/settings`）。予算の対象の科目は使用中扱いで削除できず、対象のタグも削除できない（`tag_used_by_budget`）。仕訳一覧は URL の `from`・`to`・`account`・`tag` を初期の条件にできる。仕様は `apps/api/docs/interfaces/rest/budgets.md`。
- 本運用を始めた（M21、2026-12-01 完了）。テストの仕訳は rake タスク `maintenance:delete_journals` で消し、費用科目は `apps/api/db/data/expense_accounts.yml` の一覧に `maintenance:import_expense_accounts` でそろえた（内容で分け、目的はタグ。開発の seed も同じ一覧）。どちらのタスクも、確認の文字列が無ければ予定を表示するだけ。費用科目を一覧で変えたいときは、ファイルを直してからタスクを実行する（使われている科目は残して知らせる）。
- 投資信託・iDeCo を購入金額だけで管理できる（M22、2026-12-02 完了）。種別「投資」の口座は区分 `investment_kind`（1 = 株式、2 = 投資信託・年金）を持つ。株数・株の売買・保有株は株式の口座だけ（株数を持つ口座は投資信託・年金にできない）。ファンドはファンドごとに口座を分け、開始残高は取得額だけ、毎月の積立は「積立」（`/fund-purchases`）でファンドごとの振替をまとめて登録する（前回の金額と出す元が初期値。修正・削除は 1 本ずつの振替として仕訳一覧から）。銀行 → 証券口座の入金は振替。仕様は `apps/api/docs/interfaces/rest/fund_purchases.md`。
- **M23「カードの使用額と取り分け」は保留**（2026-12-03、ユーザーの判断。開発環境で確かめたが、イメージと違った）。週ごとのカードの使用額と、引き落としに備えて現金を預金に入れた額（取り分け）を並べる画面。一度作った実装は、本番に出さないよう main から取り消した（`a5c7d74`・`6d90d81`・`e7beee0` を戻した。再開するときの参考に `git show` で見られる）。本番には入っていない。開発 DB に M23 の表が残っていれば、取り消しのコミットのメッセージの手順で消す。ユーザーの今のやり方は「先週カードで使った額を集計して、その額の現金を ATM で銀行に入れる」で、カードごとに引き落とし口座が違う。方針は `docs/milestones.md`。
- カードの週ごとの使用額を見られる（M24、2026-12-03 完了）。画面は「カードの週ごとの使用額」（`/card-usages`。初期表示は先週）。週は月曜〜日曜で、引き落とし口座ごとの小計とその下のカード、全カードの合計を出す。使用額は DB 関数 `get_card_usage`（貸方がクレジットカードの明細。お買い物と電子マネーへのチャージ。買った日で数え、開始負債は除く）。カードの行から、その週・そのカードの仕訳一覧へ。DB の表は変えていない。仕様は `apps/api/docs/interfaces/rest/card_usages.md`。
- お買い物登録で、明細の多いレシートを入力しやすくした（M25、2026-12-04 完了。Web だけ）。「+ 明細を追加」は明細の一番下にあり、押すと新しい行の品目名に移る。合計・貸借と登録のボタンは画面の下に固定。登録の結果が出たらフォームの上まで戻る。
- 予算との差異の累計と、予算の額の履歴（M26、2026-12-05 完了）。予算は開始日 `start_date`（期間の初日にそろえる）を持ち、額は表 `budget_amounts`（`effective_from` の期間からその額。期間の初日までに効いている額、無ければいちばん古い額）で持つ。`budgets` の `amount`・`monthly_amounts` の列は消した。額を変えると、既定では今の期間から（過去は前の額のまま）、`amount_apply_from: start` なら最初の期間から。周期を変えると履歴を 1 件にし直す。累計は暦年（年をまたぐ週は月曜の年）で、開始日より前と終わっていない期間は数えない。年の予算は累計なし。DB 関数は `get_budget_period_start`・`get_budget_periods`（期間ごと。`get_budget_report` もこれを使う）・`get_budget_cumulative`。画面は予算の各カードの累計と、推移（`/budgets/{id}`、`GET /budgets/{id}/periods`）。仕様は `apps/api/docs/interfaces/rest/budgets.md`。
- 自分だけの科目と、共通の科目の管理者（M27、2026-12-05 完了）。ユーザーは管理者の印 `users.admin` を持つ（masa だけ）。共通の費用科目・収益科目（`user_id IS NULL`）の追加・変更・削除は管理者だけ（そうでなければ 403 `common_account_forbidden`）。誰でも自分だけの科目を、トップレベル・共通の親の下・自分の親の下に作れる（追加の `common` を省略すると自分だけ。管理者も共通にするにはチェックが要る）。名前の重複は、自分だけの科目は見える科目（共通 + 本人）の同じ親の中、共通の科目は全員の科目の同じ親の中で防ぐ（DB でも `index_*_on_own_name`）。管理者は変更で共通と自分だけを切り替えられる（共通を自分だけにするのは、他の人が使っておらず、管理者以外の子科目が無いときだけ。`*_used_by_others`）。`GET /me` が名前と管理者かどうかを返す。仕様は `apps/api/docs/interfaces/rest/account_management.md`。
- 家族のユーザー（M28、2026-12-05 完了）。ユーザーは rake タスク `users:create` / `users:reset_password`（`apps/api/lib/tasks/users.rake`、パスワードは端末で 2 回入力）で作る。本人は `PUT /password`（画面 `/password`、3 分に 10 回まで）でパスワードを変える。どの画面も上に名前を出し（`LogoutButton` が `GET /me` を使う）、名前からパスワードの変更へ。本番に家族のユーザーを作ってあるが、パスワードはまだ渡していない。手順は `docs/deployment.md` の「家族のユーザーの追加」。
- 家族に渡す準備（M29、2026-12-05 完了）。他の人のデータの総点検は `apps/api/spec/requests/user_isolation_spec.rb`（masa のデータの名前に「masa秘密」を入れ、hanako の応答に出ないこと、変える・消す・仕訳で使うが断られることを全部の API で確かめる。新しい API を足したらここにも足す）。穴は無かった。`user_id` が NULL なら共通なのは費用・収益・資本科目だけで、口座・カード・仕訳の `user_id` は NOT NULL（`20261205000300`）。タグ・予算・決まった収支も NOT NULL。家族向けの使い方は `docs/family_guide.md`。家族にパスワードを渡せる状態。
- PC の画面の土台（M30、2026-12-05 完了）。ログイン後の画面は共通の外枠 `apps/web/src/app/components/AppShell.tsx` に載せる（新しい画面もこれを使う）。PC の幅（`lg`、1024px 以上）では左のメニュー（`SideMenu.tsx`、項目は `menu.ts` でトップの画面と共通）を常に出し、本文は `lg:max-w-2xl`。スマホは従来どおり幅 `max-w-md`。開発で画面を変えたら、Vagrant の Next.js のコンテナを再起動しないと反映されないことがある（共有フォルダでファイルの変更が届かない）。
- 一覧・集計を PC 向けに（M31、2026-12-05 完了）。一覧・集計の 9 画面は `AppShell` の `width="wide"`（`lg:max-w-5xl`）。PC の幅では表（仕訳一覧・通帳・予算の推移・保有株）か横並び（月次の収支・残高・予算・カードの使用額・タグの集計）にする。スマホ用と PC 用の並びを両方描いて `lg:hidden` / `hidden lg:block` で出し分ける（スマホの見た目は変えない）。条件の欄は `lg:max-w-md` で広げすぎない。
- 入力を PC 向けに（M32、2026-12-05 完了）。お買い物登録は、明細の 1 つの入力欄をスマホでは縦に積み、PC では 1 行に並べる（CSS grid の配置を `lg:` で変える。値を 2 か所で持たないよう、M31 のように並びを 2 つ描かない）。明細の欄で Enter を押すと次の明細の品目名へ（最後なら明細を足す。変換の確定の Enter では動かない）。管理画面は PC で 2 列（スマホは `display: contents` と `order` で従来の順）。ほかの入力の画面は約 670px のまま。
- 家族に使ってもらい始めた（2026-12）。最初の感想は「ポイントの登録が分かりにくい」。
- ポイントを分かりやすく登録できる（M33、2026-12-08 完了）。資産の口座の種別「ポイント」（`point` = 7。1 ポイント = 1 円）。もらったポイントはお買い物登録の「もらったポイント」の欄で、同じ仕訳に借方「ポイントの口座」・貸方「収益科目」（初期値は共通の「ポイント」）を入れる。`insert_journal_entry` は収益の貸方を受け付け、ポイントの口座の借方の合計と同じ額でなければ 422 `earned_points_mismatch`。`replace_journal_entry` と Web の `isEditableJournal` は、もらったポイントの明細があってもお買い物として直すが、費用か立替金の明細が 1 つは要る（ポイントの口座への収入は収入の画面で直す）。ポイントで払った分は支払い方法（貸方の `payment_method_type` = 7）、ポイント → 電子マネーは振替。本番の「ドトール ポイント」「nanaco ポイント」はマイグレーション `20261208121000` で種別 7 に移した（ハチペイのポイントは電子マネーの残高に込みのまま）。家族向けは `docs/family_guide.md` の「ポイント」。
- 残高を口座の種別ごとに見られる（M34、2026-12-08 完了）。残高 API の各口座に `asset_type`（口座の一覧の `payment_method_type` と同じ値。負債は null）を足した（Rails の `Reports::AccountBalancesService` で引く。DB 関数は変えていない）。画面は資産を種別の見出しと小計の下に並べる（並びは `ASSET_TYPES` の順。口座の無い種別は出さない）。
- 値引きのあるレシートを、レシートの通りに入れられる（M35、2026-12-09 完了。Web だけ）。お買い物登録で、明細ごとの値引き（円か %）、レシート全体の小計からの値引き（税の前。円か %）、合計からの値引き（税の後。外税のときだけ。円）を入れる。全体の値引きは明細の金額の比で割り振る（計算は `apps/web/src/lib/journals/receiptDiscounts.ts`。% の値引きは端数を切り上げ。2026-12-09 に家族のレシートに合わせて切り捨てから変えた）。登録するのは値引きのあとの税込の額で、**値引きそのものは保存しない**（修正・コピーでは値引きのあとの金額で開く。合計からの値引きは手で直した消費税として開く）。合計からの値引きが消費税より大きい明細があると、税込の明細として登録する。家族向けは `docs/family_guide.md` の「値引き・クーポンのあるレシート」。
- 仕訳一覧の検索の条件を URL に残す（M36、2026-12-09 完了。Web だけ）。一覧は条件（`from`・`to`・`all=1`・`q`・`account`・`tag`・`page`）を `window.history.replaceState` で URL に書き戻し、最後の一覧の URL をタブごとに `sessionStorage` に覚える（`apps/web/src/lib/journals/journalListUrl.ts`）。お買い物・収入・振替・精算の修正のあとと、修正画面の「仕訳一覧に戻る」（`JournalListLink`）はその URL に戻る。メニューの「仕訳一覧」は条件なし。
- 家族に M33・M35 を試してもらった（2026-12-09）。ポイントは問題なし。% の値引きは、お店のレシートが切り上げだったので合わせた。
- 値引きを保存して、修正・コピーで元の通りに開ける（M37、2026-12-09 完了）。お買い物登録で値引きがあるとき、明細に `discount_value`・`discount_unit`（`yen` / `percent`）・`entered_amount`（値引きの前の金額。外税は税抜）、仕訳に `subtotal_discount_value`・`subtotal_discount_unit`・`total_discount` を保存する（マイグレーション `20261209120000`・`20261209130000`。費用以外は 422 `discounts_only_for_expense_debits`）。金額は今までどおり `amount`（値引きのあと）で、値引きは記録だけ。Web は `computeReceipt`（`receiptDiscounts.ts`）で計算し直し、登録した金額と合うときだけ値引きつきで開く（それより前の仕訳・合わない仕訳は値引きのあとの金額で開く）。合計からの値引きで税込として登録する仕訳は値引きを送らない。仕訳一覧の明細の下に値引きを出す。
- `websocket-driver` を 0.9.2 に上げた（2026-12-09、bundler-audit の CVE-2026-144293・144294。Action Cable 経由の依存）。
- 引き落とし日の残高不足を、先に知らせる（M38、2026-12-09 完了。「目指すこと」の最初の機能）。`GET /balance-shortfalls` は、預金口座ごとに通帳の DB 関数 `get_bank_account_ledger` を Rails（`Reports::BalanceShortfallsService`）から呼び、今日から最後の予定日までで 1 日の終わりの残高が最初にマイナスになる日を返す（DB は変えていない）。登録してある仕訳だけで計算する（決まった収支の未登録の予定は入らない）。Web は `BalanceShortfallWarning` をホームと残高の画面に置き、通帳は `?account=ID` で開ける。
- 通帳から、預け入れ・引き出し・支払いを登録できる（M39、2026-12-09 完了。Web だけ）。通帳の「入れる」「出す」で振替（相手は本人の現金・預金・電子マネー・証券口座。初期値は現金）、「払う」で 1 明細のお買い物（貸方はこの口座）を、通帳の上の入力欄（`LedgerEntryPanel`）から登録し、通帳を読み直す。残高不足の警告の「この口座に入れる」は `/bank-account-ledgers?account=ID&deposit=額&by=日付` で、足りない額入りの「入れる」を開く。
- 決まった収支の予定を、通帳と残高不足の警告に入れる（M40、2026-12-09 完了）。DB 関数 `get_recurring_account_movements` が、まだ登録も「今回はなし」もしていない今日以降の回の入出金（カード払いは `get_payment_date` の引き落とし日に引き落とし口座から）を返し、通帳の `get_bank_account_ledger` は今日を引数で受け取って予定の行（`row_type` = `recurring`、`recurring_entry_id`）を足す（マイグレーション `20261209140000`。引数が変わったので古い定義を消して作り直した）。通帳の既定の終わりと警告の期間は「最後の予定日」と「来月末」の遅いほう。Web は予定の行に紫の「決まった収支」の印（決まった収支の画面へのリンク）。
- 次の給料日まで本当に使えるお金（M41、2026-12-10 完了）。`GET /available-money` が、すぐ使えるお金（現金・預金・電子マネーの、期間の終わりの日の残高）− 未払いのカード − まだ登録していない決まった支払いと、1 日あたりを返す。期間は次の給料日（決まった収支の収入の、今日より後の未登録の最初の回。来月末まで探す）の前日まで、無ければ月末まで。DB は変えず、`get_account_balances` と `get_pending_recurring_dates` を使う。Web は `AvailableMoneyCard`（ホームと残高の画面、残高不足の警告の下）。
- 使うペースと、使えるお金が無くなる日（M42、2026-12-10 完了）。`GET /available-money` の `pace` が、前の給料日（決まった収支の収入の今日以前の最後の予定日。無ければ今月の 1 日）から昨日までの支出（決まった収支から登録した仕訳は除く）の 1 日あたりと、そのペースで無くなる日を返す。3 日未満か支出が無ければ `null`。DB は変えず、`Reports::SpendingPace` の SQL。Web は `AvailableMoneyCard` にペースの行と黄色の警告。
- 管理画面のスマホのタブ（M43、2026-12-10 完了）。`accounts/components/AccountsTabs.tsx` が `?tab=`（asset・card・expense・revenue・tag）で欄を切り替え、PC は 2 列のまま。
- 管理画面の口座を種別ごとにまとめ、絞り込みと今日の残高を出す（M44、2026-12-10 完了）。Web だけ。`AssetAccountsSection.tsx` が `GET /account-balances` の資産を使う。
- メニューを「登録する」「確かめる」「設定」で区切り、管理画面を `/accounts/assets`・`cards`・`categories`（費用・収益のタブ）・`tags` に分けた（M45、2026-12-10 完了）。メニューは `menu.ts` の `MENU_SECTIONS`。古い `/accounts?tab=` は転送する。
- 日ごとの支出（M46、2026-12-11 完了。家族の感想）。`GET /daily-expenses?month=` が月の日ごとのふだんの支出と決まった支払い（`Reports::DailyExpenses`。M42 と同じ数え方）を返し、Web は `/daily-expenses` のカレンダー。`GET /available-money` の `today_spent` で、ホームに今日使った額と今日あといくら使えるかを出す。DB は変えていない。
- 口座ごとの取り置き額（M47、2026-12-11 完了）。`asset_accounts.reserved_amount`（マイグレーション `20261211120000`。現金・預金・電子マネーだけ、それ以外は 0）。使えるお金は口座ごとに「残高 − 取り置き」で、下回ったらマイナスのまま引き、`reserve_shortfalls` で知らせる。通帳・残高・残高不足の警告は本物の残高のまま。
- 使い方をサイトで読める（M48、2026-12-12 完了）。家族以外の知り合いにも使ってもらうため。`/help` はログインなしで読める（`src/proxy.ts` の `PUBLIC_PATHS`）、ビルド時に `apps/web/content/help.md` を `marked` で HTML にする（`src/lib/help/renderHelp.ts`、`dynamic = "force-static"`）。見出しの ID は番号と空白を除いた見出しの文字。**使い方の文章は今後 `apps/web/content/help.md` を直す**（`docs/family_guide.md` は案内だけにした）。部品は `marked` 16.4.2。画面を変えたら、`content/help.md` も直す。
- 2026-12-12 に、知り合い（家族以外）のユーザー `Moomon` を本番に作り、アカウントを渡した（`users:create`）。帳簿は空から始まる。使い方は `/help` を見てもらう。
- npm audit の対応（2026-12-13、保守の作業）: 開発用の cross-spawn（critical、Windows だけ）・minimatch は `npm audit fix` で、本番に効く next の moderate は 16.4.3 → 16.5.1（`eslint-config-next` も。版は今まで通り固定）で直し、`npm audit` は 0 件。tsc・lint・本番用のビルドを確かめた。本番にもデプロイ済み。開発のコンテナで本番用のビルドを試すときは `-e NODE_ENV=production` を付ける（`docs/development.md`）。
- 改善（2026-12-13、ユーザーの感想）: お買い物登録で、明細の右下の「値引き後 ¥…」を、値引きが掛かる明細（その明細の値引きか、レシート全体の値引き）だけに出す。前は 1 つの明細に値引きを入れると、全部の明細に出ていた（金額は正しかった）。`JournalEntryForm` の `isLineDiscounted`。
- カードの分割払い（M49、2026-12-16 完了）。お買い物登録のカード払いに支払い回数と手数料の合計（カード会社のアプリ・明細の合計。ユーザーの判断）を入れると、トリガー `credits_after_insert` が引き落とし仕訳を回数分作る（元金・手数料は等分、端数は 1 回目。i 回目の日付は `get_installment_payment_date`）。手数料は引き落としの日の費用「手数料」（本人が使える科目から名前で探す。名前を変えない）。`GET /card-installments` と、カードの画面の「分割払いの残り」。使えるお金は、期間の後に引き落とされる分割の元金を引かない。
- 改善（2026-12-23、ユーザーの感想）: 仕訳一覧からコピーと修正を取り違えて登録することが多いので、見分けられるようにした。仕訳一覧の「コピー」は緑・「修正」は琥珀色。開いた画面の上に同じ色の帯（「修正：#ID（日付 店名）の仕訳を書き換えます」「コピー：…をもとに、新しく登録します」）を出し、登録ボタンも「この仕訳を上書き」（琥珀色）・「コピーして登録」（緑）にした。お買い物・収入・振替・精算（修正だけ）の画面。共通の部品は `src/app/components/JournalFormMode.tsx`。マイルストーンにはしない（ユーザーの判断）。tsc・lint と開発環境の画面は確かめ、push した（54b4b21）。本番にもデプロイした（2026-12-23）。
- 改善（2026-12-26、ユーザーの感想）: お買い物登録の店舗名・品目名に、一度に消す「×」（`src/app/components/ClearTextButton.tsx`）と、明細・レシート全体の「値引きを外す」を付けた。外すと、支払い方法が 1 つなら支払いの金額も外した後の合計にする（`JournalEntryForm` の `removeDiscounts`）。Web だけ。マイルストーンにはしない。開発環境の画面はユーザーが確かめた（2026-12-26）。本番にもデプロイして確かめた（2026-12-26）。
- 改善（2026-12-26、ユーザーが候補から選んだ）: 仕訳一覧に期間のボタン（今月・先月・3 か月・今年・すべて）を付けた。「すべての期間」のチェックは「すべて」のボタンに変えた。計算は `src/lib/journals/periodPresets.ts`（URL の形は変えていない）。Web だけ。マイルストーンにはしない。本番にもデプロイして確かめた（2026-12-26）。
- 改善（2026-12-26、家族の感想）: お買い物登録・収入登録で、子科目のある科目を選ぶと、子科目を「〇〇のまま」にする（前は毎回選ばないと登録できなかった）。Web だけ。マイルストーンにはしない。本番にもデプロイして確かめた（2026-12-26）。
- 改善（2026-12-26、ユーザーが選んだ。M58 の続き）: ホームの「未分類の支出」の案内を、人ごとに消せるようにした（ホームの「この案内を出さない」。戻すのは予算の画面の「ホームにも案内を出す」）。`users.uncategorized_reminder_hidden`（マイグレーション `20261226150000`）、`PUT /uncategorized-reminder`、`spec/requests/uncategorized_reminders_spec.rb`。マイルストーンにはしない。RSpec・rubocop・brakeman・tsc・lint は通り、開発環境の画面もユーザーが確かめた（2026-12-27）。本番にもデプロイして確かめた（2026-12-27）。
- 改善（2026-12-27、ユーザーの感想）: 仕訳一覧の期間のボタンに「今日」を足し（`periodPresets.ts`）、お買い物登録・かんたん入力の登録の直後に「くわしく直す」「この日の仕訳を見る」を出した（`journalListUrlOfDay`）。今月の一覧では、先の引き落としの下に今日の買い物が埋もれるため。収入・振替・精算の登録の後は「登録しました。」だけのまま（使ってみて広げる）。Web だけ。マイルストーンにはしない。tsc・lint は通り、開発環境の画面もユーザーが確かめた（2026-12-27）。本番にもデプロイして確かめた（2026-12-27）。
- 改善（2026-12-27、ユーザーの感想）: 仕訳一覧との使い分けが分かるよう、画面の「日ごとの支出」（M46）を「支出カレンダー」に変え、メニューの説明を直した（直すなら仕訳一覧、振り返るなら支出カレンダー）。URL（`/daily-expenses`）・API・コードの名前は変えていない。Web だけ。マイルストーンにはしない。tsc・lint は通り、開発環境の画面もユーザーが確かめた（2026-12-27）。本番にもデプロイして確かめた（2026-12-27）。
- **M58 お買い物登録を、金額・支払い方法・もらったポイントだけで登録できる**は 2026-12-26 に本番で確かめて完了（家族の感想。Web だけ）。tsc・lint は通り、開発環境の画面もユーザーが確かめた（2026-12-26）。家族の感想はこれから聞く。決めごとは `docs/milestones.md` の M58。
- **M57 仕訳を、複数の言葉と種類で探せる**は 2026-12-26 に本番で確かめて完了（ユーザーが検索の案から選んだ）。作ったもの（`Journals::JournalKind`、`spec/requests/journals/journal_kinds_spec.rb`。DB は変えていない）。決めごとは `docs/milestones.md` の M57。
- **M56 かんたん入力（金額と払い方だけの登録）**は 2026-12-26 に本番で確かめて完了（ユーザーが候補から選んだ）。作ったもの（マイグレーション `20261226140000_add_uncategorized_expense_account`、`GET /uncategorized-expenses`、`spec/requests/reports/uncategorized_expenses_spec.rb`、画面は `/quick-entry`）。RSpec・rubocop・brakeman・tsc・lint は通った（2026-12-26）。決めごとと作りは `docs/milestones.md` の M56。ほかの候補は「買う前の試算」「カード明細の CSV 取り込み」。
- **M55 ローンの返済の予定を、通帳・残高不足の警告・使えるお金に入れる**は 2026-12-26 に本番で確かめて完了（DB は変えていない。`Reports::PlannedLedgerRows`、`spec/requests/reports/loan_schedules_in_reports_spec.rb`。決めごとは `docs/milestones.md` の M55）。チェックは全部通り、開発環境の画面もユーザーが確かめた（2026-12-26）。push し、本番にもデプロイした。
- **M54 ローンの返済**（住宅ローンと教育ローンの両方）は 2026-12-26 に本番で確かめて完了。2026-12-26 にコードを書いた（マイグレーション `20261226120000_add_loans`、`spec/requests/loans_spec.rb`・`spec/services/loans_schedule_spec.rb`、画面は `/loans`。作りは `docs/milestones.md` の M54 の「作り」）。RSpec・rubocop・brakeman・tsc・lint は通った（2026-12-26）。そのあと、画面を見たユーザーの指摘で、固定金利の期間の終わり（`loan_terms.rate_fixed_until`、マイグレーション `20261226130000`）を足した。チェックは全部通った（2026-12-26）。さらに、回数の代わりに支払開始・支払終了の月で入れるようにし、年月の欄は年を入力・月を 1〜12 から選ぶ形にした（DB は変えていない）。英語の表示も全部の画面で直した（日付の欄は `DateInput`、API のエラー文は `translateApiErrors`。作りは M54 の「作り」）。チェックは全部通り、開発環境の画面もユーザーが確かめた（2026-12-26）。push し、本番にもデプロイした。
  - ユーザーと決めたこと: 元利均等・ボーナス払い・金利の変更・利息だけの期間に対応する。ボーナス分の残高は分けない。通帳・残高不足の警告・使えるお金は M55 に分ける。細かい決めごとは `docs/milestones.md` の M54。
- **M53 キャリア決済を携帯料金のカードにつなぐ**は 2026-12-23 に本番で確かめて完了。リボ・分割・後払いを見えるようにする目標（M49〜M53）はこれで終わり。方針はユーザーと決めた（キャリア決済はカードとして記録、引き落とし先にはどのカードでも選べる、週ごとの使用額ではキャリアとして別に出す、分割・リボにしない）。細かい決めごとと作りは `docs/milestones.md` の M53。2026-12-23 にコードを書いた（マイグレーション `20261223120000_add_payment_card_to_credit_cards`、`spec/requests/cards_paid_by_card_spec.rb`）。RSpec・rubocop・brakeman・tsc・lint は通った（2026-12-23）。開発環境と本番の画面も確かめた。M52（請求書で払う後払い）は 2026-12-22 に本番で確かめて完了（マイグレーション `20261222120000`・`20261222130000`、`spec/requests/pay_laters_spec.rb`、「後払いの請求」の画面。作りは `docs/milestones.md` の M52 の「作り」）。リボ払いは M50（記録と見通し。2026-12-17）・M51（通帳・残高不足の警告・使えるお金。2026-12-22）で本番で確かめた。リボの予定は `Revolvings::ScheduleService` で計算し、通帳と警告には `Reports::PlannedLedgerRows`（M55 で `RevolvingLedgerRows` から変えた）が差し込む。
  - 知り合い（Moomon）・家族の感想が出たら、それを優先する。
- PayPay は、カード（負債）と電子マネー（資産）の 2 つを本番で別々に登録する（ユーザーの運用）。
- イメージは VPS の上でビルドする（`builder.remote`）。Vagrant は arm64 で、QEMU では Next.js のビルドが落ちるため。Kamal 2.12.0 は VPS でビルドするとき ghcr.io にログインしないので、Vagrant で `kamal registry login` してログイン情報を `~/.zentoo-kamal-docker` に残している。
- push 済みかどうかは `git status` で確認する。

## 決めたこと

- 置き場所: 最初は **VPS 1 台 + Kamal**、いずれ **PaaS** へ。置き場所に依存させない（設定は環境変数、DB は `DATABASE_URL` または `DB_*`）。
- VPS は **さくらの VPS** にした（メモリ 2 GB、Ubuntu 24.04。パケットフィルターは 22・80・443 を許可済み）。
- 本番は **空の DB から開始**。開発データは移さない。seed の後、開始資産・開始負債を画面から登録する。
- **HTTPS とドメインが必須**（トークンの Cookie が `Secure`）。ブログのドメインのサブドメインを使う案。
- 公開するのは Next.js だけ。Rails API は外に出さない。
- 本番は DB 1 つ。Solid Cache / Queue / Cable は削除済み。`RAILS_MASTER_KEY` は使わない。
- イメージ置き場は ghcr.io（GitHub の個人アクセストークン。`write:packages` と `read:packages`）。
- 認証: JWT（HS256、15 分）。POST は `next_token`、参照 API は `X-Next-Token` ヘッダでトークンを更新する。ログインは 3 分に 10 回まで。
- 資本科目は共通（`user_id IS NULL`）。費用科目・収益科目は共通の科目と自分だけの科目がある（M27）。資産・負債科目とタグ・決まった収支・予算はユーザー固有。
- 親の費用科目にも仕訳できる。お買い物登録は親→子の 2 段で選び、「親のまま」も選べる（2026-11-21、ユーザーの判断）。親を選んだときの初期値は「親のまま」（2026-12-26、家族の感想）。API では制限していない。
- カード払いの引き落とし仕訳は DB のトリガーが自動で作る。開始負債は、指定した引き落とし日で作る（営業日にずらさない）。

## 残りのタスク

### 本番の運用

- 本番には実データがある。削除は元に戻せない。DB を変えるマイグレーションは、デプロイ前に VPS で手動のバックアップを取る。
- デプロイは `vagrant ssh` で入った Vagrant の `/zentoo` で `kamal deploy`（Rails）と `kamal deploy -c config/deploy_web.yml`（Next.js）。Mac には `kamal` が無い。コミット・push してから実行する。変えた方だけでよい（Next.js だけの変更なら Rails は不要）。
- ときどき VPS の `~/backup.log` と Google Drive の日付を見る（失敗しても通知は来ない）。

### 次の候補（未着手。ユーザーに選んでもらう）

- M58 の次の候補（2026-12-26 に相談。ユーザーも良いと言った）: 入力を失わない（15 分ほど通信がないとログインが切れ、お買い物登録の途中の内容が消える。端末に残し、再ログインの後に続きから開く）。
- 使いやすさのほかの案（2026-12-26 に相談）: 前に使った店名から科目と払い方を入れる、スマホの画面の下に固定のメニュー、未分類の科目を続けて選べる画面。
- M57 のあとの候補（2026-12-26 に相談）: 仕訳一覧を金額で探す、買う前の試算（金額と払い方を入れると、使えるお金と引き落としへの影響が出る。登録はしない）、カード明細の CSV 取り込み。`docs/milestones.md` の「後回し」も見る。家族の感想が出たら、それを優先する。

### 運用メモ・小さな課題

- 祝日データは 2027 年分まで（`apps/api/db/seeds/020_holidays.rb`）。2028 年以降は追加する。
- Rails のコンテナは 1 つだけ動かす（起動のたびにマイグレーションが走る）。
- gem の脆弱性の対応（2026-12-26、api-ci の bundler-audit）: jwt を 2.10.3 → 3.5.0（Gemfile は `~> 3.5`。トークンの作り方・読み方は変えていない）、puma 8.1.5、bootsnap 1.27.1、crass 1.0.10、action_text-trix 2.1.21、rdoc 8.2.0、kamal 2.13.0。`Gemfile.lock` は Mac で手で直した。RSpec・bundler-audit・rubocop・brakeman は通った（2026-12-26）。CI も緑になり、本番にデプロイして確かめた（2026-12-26）。デプロイに使う kamal は gem ではなく Vagrant の関数の Docker イメージなので、版を上げるときはそちらも上げ、kamal-proxy を入れ替える（`docs/deployment.md` の「2 回目以降のデプロイ」）。
- 本番を起動する CI のチェック（`RAILS_ENV=production rails zeitwerk:check` など）、GitHub Actions の Node 20 の廃止対応は、必要になったら検討する。
- Ruby のバージョンは 3 か所でそろえる: `apps/api/.ruby-version`（CI も読む）、`apps/api/Dockerfile`、`apps/api/Dockerfile.dev`。2026-11-21 に、Brakeman 8.1.1 が 3.4.7 の脆弱性（CVE-2026-132825）を検出したため 3.4.13 に上げた。
- Node.js のバージョンは 3 か所でそろえる: `apps/web/Dockerfile`（`NODE_VERSION`）、`apps/web/Dockerfile.dev`、`.github/workflows/web-ci.yml`（`node-version`）。2026-11-28 に、開発用だけ 20 だったのを 22 にそろえた。
- `bin/brakeman` は `--ensure-latest` 付き（Rails の既定）。Brakeman の新しい版が出ると、指摘が無くても CI が失敗する。`bundle update brakeman --conservative` で上げる。
- `bin/bundler-audit` は、新しい脆弱性情報が出ると、コードを変えていなくても CI が失敗する。`bundle update <gem> --conservative` でその gem だけ上げる（2026-11-30 に websocket-driver 0.8.2 → 0.9.1）。使っていない gem なら外す（2026-12-05 に image_processing を外し、本番のイメージから libvips も外した。Active Storage の添付は使っていない）。

## 落とし穴（過去にハマったもの）

- Rails は未来の日付のマイグレーションを拒否する。最新は `20261226150000`（`20261203120000` は M23 で作って取り消した番号なので、使わない）。次は、その日の日付（`YYYYMMDDhhmmss`）で、最新より後の番号を使う。
- DB の `RAISE` を起こすスペックは、`transaction(requires_new: true)` で囲む。
- 明細の `element_type` は独自の型（`ElementTypeType`）なので、`Debit.where(element_type: 5)` のようなハッシュの条件は `comparison of Integer with ElementType failed` で落ちる。`where("debits.element_type = ?", 5)` と SQL で書く。
- `spec/rails_helper.rb` の FactoryBot は `config.include` で入れる。素の `include` だと `create` が Object に入り、モジュールから来る `create` アクション（`TwoLevelAccountsActions`）が 404 になる（2026-11-27 に直した）。
- リクエストスペックで `travel_to` を使うときは、トークンを作るところ（最初のリクエスト）から中に入れる。トークンは 15 分で切れるので、外で作ると 401 になる。
- 仕訳の明細の `amount` は値オブジェクト（`Amount`）。スペックでは `to_i` で整数にして比べる。
- `apps/api/.gitignore` の ctags の行は `/tags`（直下だけ）。以前は `tags` で、`app/services/tags/` が無視されてコミットされず、手元では通るのに CI（と本番イメージ）で起動に失敗した。新しいフォルダを作ったら `git status --ignored` で漏れを確かめる。
- **本番で `db:seed` をやり直さない**（管理画面で消した口座・カードが復活する）。本番に足すデータはマイグレーションで入れる（例: 収益科目の初期値は `20261121120000_create_revenue_accounts`）。
- `db:prepare` は DB を**新しく作ったときだけ** seed する。entrypoint が、パスワードを持つユーザーがいなければ seed を再実行して補っている。
- 本番は全 gem のモデルを eager load する。使っていない gem（Solid*）が余計な DB を要求する。
- `db:migrate` は開発 DB から `structure.sql` を書き直す。差分を確認してからコミットする。`credit_installment` と `direct_debit_journal_installment` の 2 行が括弧だけ違う差分は、意味が同じなので `git restore` で戻す（2026-12-27）。
- DB 関数の `CREATE OR REPLACE` を使うマイグレーションは不可逆（`down` で `IrreversibleMigration`）。規約は `docs/rules/rails_db_logic_coding_standards.md`。
- macOS の BSD `sed` は置換に `\n` を使えない。Edit ツールを使う。
- `find /` は実行しない。
- `docker compose ... run --no-deps` は DB を起動しない。Vagrant を起動し直したあとは、先に `docker compose -f docker-compose/docker-compose.yaml up -d db`（または `up`）で DB を起動する。起動していないと `could not translate host name "db"` になる。

## 開発環境のコマンド

```bash
docker compose -f docker-compose/docker-compose.yaml run --rm [--no-deps] [-e CI=true] <api|next> ...
```

- ポート: web 53001、api 53000、db 55432。
- ネットワーク `docker-compose_backend`、DB コンテナ `docker-compose-db-1`。
- 本番用イメージのローカル確認は `docs/deployment.md` の「ローカルで本番用イメージを確認する」。
