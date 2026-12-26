# 本番環境の手順

本番で動かすための設定と手順。開発の手順は [development.md](development.md)、現在地は [milestones.md](milestones.md) を参照。

前半は、置き場所（VPS + Kamal、将来の PaaS）に依存しない部分を書く。Kamal の設定やバックアップなどは「置き場所ごとの設定」に書く。

## 構成の考え方

```text
ブラウザ ──HTTPS──▶ Next.js (apps/web) ──内部ネットワークの HTTP──▶ Rails API (apps/api) ──▶ PostgreSQL
```

- **公開するのは Next.js だけ**。Rails API は外部に公開せず、Next.js からだけ呼ぶ。
- **HTTPS が必須**。ログイン後のトークンは Cookie（`Secure`、`HttpOnly`）に入れる。HTTPS でない場所では Cookie が保存されず、ログインできない。ドメインを用意して、手前のプロキシで TLS を終端する。
- プロキシは **`Host` ヘッダーをそのまま Next.js に渡す**こと。Next.js は、POST の `Origin` と `Host` が一致するかで CSRF を防いでいる。
- Rails は、すべてのアクセスを HTTPS とみなす設定（`assume_ssl`、`force_ssl`）にしてある。そのため、Next.js から内部ネットワークの HTTP で呼んでもリダイレクトされない。
- Rails のヘルスチェックは `/up`、Next.js のヘルスチェックは `/login`（どちらも認証なしで 200 を返す）。

## 設定（環境変数）

設定はすべて環境変数で渡す。イメージには秘密情報を入れない。

### Rails API（`apps/api/Dockerfile`）

| 名前 | 必須 | 内容 |
|------|------|------|
| `SECRET_KEY_BASE` | はい | Rails の秘密鍵。`openssl rand -hex 64` で作る |
| `JWT_SECRET_KEY` | はい（実質） | ログインのトークンの署名鍵。`openssl rand -hex 32` で作る。未指定なら `SECRET_KEY_BASE` を使う |
| `DATABASE_URL` | どちらか | DB の接続先（例: `postgres://user:password@host:5432/app_production`）。PaaS の標準 |
| `DB_HOST` `DB_PORT` `DB_USER` `DB_PASSWORD` `DB_NAME` | どちらか | `DATABASE_URL` を使わない場合の接続先。`DB_NAME` の既定値は `app_production` |
| `SEED_USER_PASSWORD` | 初回のみ | ログインユーザー（`masa`）のパスワード。DB が空の初回起動に必須（後述） |
| `RAILS_LOG_LEVEL` | いいえ | ログの詳細さ。既定値は `info` |
| `PORT` | いいえ | 待ち受けるポート。既定値は `3000` |

- **`RAILS_MASTER_KEY` は使わない**。`config/credentials.yml.enc` の中身は参照していないので、渡さなくてよい。
- `JWT_SECRET_KEY` を変えると、発行済みのトークンがすべて無効になり、全員がログインし直しになる。
- 秘密情報は、パスワード管理ツールで作って保管する。リポジトリに書かない。
- 本番は **DB を 1 つ**だけ使う（Solid Queue / Cache / Cable は使っていない）。

### Next.js（`apps/web/Dockerfile`）

| 名前 | 必須 | 内容 |
|------|------|------|
| `RAILS_API_URL` | はい | Rails API の URL（例: `http://api:3000`）。内部ネットワークの名前で指定する |
| `PORT` | いいえ | 待ち受けるポート。既定値は `3000` |

## イメージのビルド

リポジトリのルートで実行する。コンテキストは各アプリのフォルダで、その中の `Dockerfile` が使われる。

```
docker build -t zentoo-api apps/api
docker build -t zentoo-web apps/web
```

## 初回起動の流れ

Rails のコンテナは、起動のたびに次の順で動く（`apps/api/bin/docker-entrypoint`）。

1. `db:prepare`: DB がなければ作り、スキーマ（`db/structure.sql`）を読み込む。あればマイグレーションを実行する。DB が新しいときは、**そのまま seed も実行する**。
2. パスワードを持つユーザーがいなければ、`db:seed` を実行する。
3. Rails（Puma）を起動する。

そのため、**空の DB で最初に起動するときは、`SEED_USER_PASSWORD` を付ける**。seed が、次のものを入れる。

- ユーザー（`masa`、パスワードは `SEED_USER_PASSWORD`。`system` はログイン不可）
- 共通の費用科目・資本科目、祝日（2025〜2027 年）
- `masa` の口座・カード・引き落とし設定、店名

### `SEED_USER_PASSWORD` を付け忘れたとき

コンテナは「`SEED_USER_PASSWORD is required in production`」で止まる。環境変数を足して、起動し直せばよい。2 の確認で、パスワードを持つユーザーがいないと判断して、seed をやり直す。DB を作り直す必要はない。

### 注意

- パスワードは、ユーザーに**パスワードがまだないときだけ**設定される。2 回目以降の起動で `SEED_USER_PASSWORD` を変えても、パスワードは変わらない。
- パスワードを変えるときは、ログインして画面の上の名前から変える（M28）。忘れたときは、下の「家族のユーザーの追加」の `users:reset_password` で入れ直す。

- **本番で `db:seed` をやり直さない**。seed は masa の口座・カード・店名などを「無ければ作る」ので、管理画面（`/accounts`）で消した口座やカードが復活する。本番に足したいデータ（収益科目など）は、マイグレーションで入れる。
- 起動のたびにマイグレーションが走るので、Rails のコンテナは **1 つだけ**動かす（複数あると、同時にマイグレーションが走る）。
- ログインの試行回数の制限（3 分に 10 回）は、メモリの中で数えている。コンテナを再起動すると、数え直しになる。接続元は Next.js のコンテナになるため、全員で共有される。

## 開始残高の登録

seed のあと、実際の残高を画面から登録する。開始残高は修正できない（間違えたら、仕訳一覧で削除して登録し直す）。金額と日付は、登録前に確認する。

1. ログインする（ユーザー名 `masa`、パスワードは `SEED_USER_PASSWORD`）。
2. **開始資産登録**（`/asset-opening-journals`）: 現金・各銀行口座・電子マネーの残高を、1 科目ずつ登録する。開始日は全科目で同じ日にそろえる。同じ科目の二重登録は、エラー（409）になる。
   - 現物株は、銘柄（種別「投資」・区分「株式」の口座）を選ぶと株数と平均取得単価を入れられる（金額は 株数 × 平均取得単価）。iDeCo・NISA のファンド（区分「投資信託・年金」）は、取得額を金額に入れる。
   - 立て替えていて、まだ返してもらっていない分は、立替金の口座（相手ごと）の開始残高にする（例: 会社に精算してもらう交通費）。
3. **開始負債登録**（`/liability-opening-journals`）: 開始日の時点で未払いのカードの残高を、**引き落とし日ごと**に登録する。引き落とし日は、カードの明細にある支払日をそのまま入れる。同じカードでも、引き落とし日が違えば別々に登録する。
4. **残高**（`/account-balances`）で、開始日の資産・負債が実際と合っていることを確認する。引き落とし日の画面で、負債が減って銀行の残高が減ることも確認できる。

## 本運用の開始（テストの仕訳の削除）

本番で動作確認に使った仕訳をすべて消して、開始残高から登録し直す（M21。2026-11-30 の残高で、2026-12 から本運用）。
**仕訳は DB から完全に消え、元に戻せない**。必ず先にバックアップを取る。

消えるもの・残るもの（`apps/api/app/services/maintenance/delete_journals.rb`）:

| 消える | 残る |
| ------ | ---- |
| ユーザーの仕訳（開始残高・引き落とし仕訳も含む）、明細、明細のタグ、カードの引き落とし仕訳の紐付け、決まった収支の回の記録（飛ばした回も含む） | ユーザー、口座、カードと引き落とし設定、費用科目・収益科目・元入金、タグ、予算、決まった収支の設定、祝日 |

1. VPS で手動のバックアップを取る（「日次バックアップ」のスクリプトを手で実行し、`backup ok` と保管先の今日のダンプを確かめる）。

   ```
   BACKUP_REMOTE=zentoo-backup:zentoo ~/backup_postgres.sh
   rclone ls zentoo-backup:zentoo
   ```

2. Vagrant の `/zentoo` で、消える件数を確かめる（何も消さない）。

   ```
   kamal app exec --reuse 'bin/rails maintenance:delete_journals USER_NAME=masa'
   ```

3. 件数がテストで登録した分と合っていれば、確認の文字列を付けて消す。

   ```
   kamal app exec --reuse 'bin/rails maintenance:delete_journals USER_NAME=masa CONFIRM=delete-all-journals-of-masa'
   ```

   `CONFIRM` を間違えると、何も消さずに止まる。もう一度 2 を実行して、件数がすべて 0 になったことを確かめる。

4. 画面で、仕訳一覧（「すべての期間」）が空で、残高がすべて 0 になったことを確かめる。

5. 費用科目を、一覧（`apps/api/db/data/expense_accounts.yml`）の形にそろえる。まず、する予定のことを確かめる（何も変えない）。

   ```
   kamal app exec --reuse 'bin/rails maintenance:import_expense_accounts'
   ```

   `rename`（名前を変えて使う）・`move`（親を移す）・`create`（足す）・`delete`（使っていない科目を消す）・`keep`（使われているので残す）が出る。
   予算・決まった収支で使っている科目は、名前を変えるだけで消さない（`keep` に出たものは、要らなければ予算などの対象を付け替えてから、管理画面で消す）。
   予定でよければ、確認の文字列を付けて反映する。もう一度、確認の文字列なしで実行して、`(none)` か `keep` だけになったことを確かめる。

   ```
   kamal app exec --reuse 'bin/rails maintenance:import_expense_accounts CONFIRM=import-expense-accounts'
   ```

6. 「開始残高の登録」の手順で、**2026-11-30** の開始残高を登録し直す。
   - 現金・預金・電子マネー・証券口座: 11/30 の残高
   - iDeCo・NISA: 取得額。現物株: 株数と平均取得単価
   - カード: 11 月までに使って、まだ引き落とされていない分を、引き落とし日ごとに開始負債で
   - 立替金: 会社に精算してもらう 11 月の交通費、友だちへの立て替えの残り

7. 決まった収支（`/recurring-entries/settings`）を確かめる。開始日が 11 月以前の設定は、11 月以前の回が「未登録」として出るので、開始日を 2026-12 にするか、「決まった収支」の画面で「飛ばす」。

8. テスト用に作った口座・科目・タグ・予算を、管理画面（`/accounts`）と「予算の設定」から削除する（仕訳が無くなったので、使用中でなくなっている）。

9. 予算の対象の科目が、新しい科目（例: 食費、書籍・メディア / 漫画、住居・水道光熱 / 電気）になっているか「予算の設定」で確かめる。
10. 残高（`/account-balances`）・通帳・保有株・予算が、実際の額と合っていることを確かめる。

## 家族のユーザーの追加

家族のユーザーは rake タスクで作る（M28。画面は無い）。パスワードは端末で 2 回入力する（画面に出ない。コマンドの履歴や環境変数に残らない）。`-i` を付けないと入力できない。

1. ユーザーを作る。名前はログインに使う（1〜30 文字、空白なし、ほかのユーザーと重ならない）。パスワードは 8 文字以上、72 バイトまで。管理者にはならない。

   ```
   kamal app exec -i --reuse 'bin/rails users:create USER_NAME=hanako'
   ```

2. 最初のパスワードを本人に伝え、ログインしてから画面の上の名前（パスワードの変更）で変えてもらう。
3. 新しいユーザーの口座・カード・タグ・予算は空。管理画面（`/accounts`）で口座・カードを作り、「開始残高の登録」と同じ手順で開始残高・開始負債を登録する。費用科目・収益科目は、共通の科目をそのまま使える（自分だけの科目も作れる）。
4. パスワードを忘れたときは、新しいパスワードを入れ直す。

   ```
   kamal app exec -i --reuse 'bin/rails users:reset_password USER_NAME=hanako'
   ```

## 動作確認のチェックリスト

本番で、スマホから次を確認する。

- [ ] ログインできる。画面を開いたまま 15 分以上たっても、ログイン画面に戻されない
- [ ] 開始資産・開始負債を登録できる。残高が実際と合う
- [ ] お買い物登録で、現金払い・カード払いができる。カード払いで、引き落とし仕訳が自動で作られる
- [ ] 現金の預け入れを登録できる。現金が減り、預金口座が増える
- [ ] 仕訳一覧に、登録した仕訳が出る
- [ ] 残高と月次の支出が、期待どおりに出る

## 運用メモ

- **祝日データは 2027 年分までしかない**。引き落とし日の営業日計算に使う。2028 年以降は、`apps/api/db/seeds/020_holidays.rb` に追加して、祝日の seed だけを読み込む（`db:seed` 全体は実行しない。上の注意を参照）。

  ```
  kamal app exec --reuse 'bin/rails runner "load Rails.root.join(%q(db/seeds/020_holidays.rb))"'
  ```

  登録が切れた年は、土日だけで営業日を判定する。
- 仕訳の持ち主は、トークンのユーザーで決まる。ユーザー登録の画面はない。ユーザーを増やすときは、seed かコンソールで作る。

## ローカルで本番用イメージを確認する

本番用イメージが動くことを、Vagrant の Docker で確認する手順。開発用の DB コンテナ（`docker-compose` の `db`）を使い、確認用の DB（`app_production`）を作って、最後に消す。開発用の DB には触らない。

```
docker build -t zentoo-api apps/api
docker build -t zentoo-web apps/web
docker compose -f docker-compose/docker-compose.yaml up -d db

docker run -d --name zentoo-api-prod --network docker-compose_backend -p 53100:3000 \
  -e SECRET_KEY_BASE=$(openssl rand -hex 64) -e JWT_SECRET_KEY=$(openssl rand -hex 32) \
  -e DB_HOST=db -e DB_PORT=5432 -e DB_USER=postgres -e DB_PASSWORD=mysecret_password \
  -e SEED_USER_PASSWORD=prod-test-password zentoo-api

docker run -d --name zentoo-web-prod --network docker-compose_backend -p 53101:3000 \
  -e RAILS_API_URL=http://zentoo-api-prod:3000 zentoo-web
```

起動に数秒かかる。次の結果になれば成功。

```
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:53100/up      # 200
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:53101/login   # 200
curl -s -X POST http://localhost:53100/login -H "Content-Type: application/json" \
  -d '{"name":"masa","password":"prod-test-password"}'                  # token を含む JSON
curl -s -i -X POST http://localhost:53101/api/login -H "Content-Type: application/json" \
  -H "Origin: http://localhost:53101" \
  -d '{"name":"masa","password":"prod-test-password"}' | head -20       # 200 と set-cookie: token=...
```

失敗したときは `docker logs zentoo-api-prod` を見る。後片付け:

```
docker rm -f zentoo-api-prod zentoo-web-prod
docker exec docker-compose-db-1 psql -U postgres -c "DROP DATABASE app_production"
```

## 置き場所ごとの設定

### さくらの VPS + Kamal

構成は VPS 1 台。リポジトリは公開なので、IP アドレスと秘密情報はリポジトリに書かず、環境変数で渡す。

```text
kamal-proxy (80, 443) ──▶ zentoo-web ──▶ zentoo-api ──▶ zentoo-api-db
                          公開            kamal ネットワークの中だけ
```

| 設定ファイル | 内容 |
|--------------|------|
| `apps/api/config/deploy.yml` | Rails API（proxy なし）と PostgreSQL（accessory） |
| `apps/api/config/deploy_web.yml` | Next.js（proxy、HTTPS） |
| `apps/api/.kamal/secrets` | 秘密情報の受け渡し（値は環境変数から） |

#### 1. VPS の初期設定

Ubuntu 24.04、メモリ 2 GB 以上で作る。さくらの VPS の管理画面のパケットフィルターで、**22、80、443 だけ**を許可する。

`ubuntu` ユーザーでログインして root になり、デプロイ用のユーザーを作り、Docker を入れる。`<公開鍵>` は Vagrant で使う ssh の公開鍵に置き換える。

```
ssh ubuntu@<IP>
sudo -i
```

```
adduser --disabled-password --gecos "" deploy
usermod -aG sudo deploy
mkdir -p /home/deploy/.ssh
echo "<公開鍵>" > /home/deploy/.ssh/authorized_keys
chown -R deploy:deploy /home/deploy/.ssh
chmod 700 /home/deploy/.ssh
chmod 600 /home/deploy/.ssh/authorized_keys
passwd deploy

apt-get update && apt-get -y upgrade
apt-get install -y docker.io unattended-upgrades rclone ufw
usermod -aG docker deploy
dpkg-reconfigure -f noninteractive unattended-upgrades

ufw allow 22/tcp && ufw allow 80/tcp && ufw allow 443/tcp
ufw --force enable
```

**今の接続を切らずに**、別のターミナルで `ssh deploy@<IP>` と `sudo -v` が通ることを確認してから、ssh を公開鍵のみにする。

```
cat > /etc/ssh/sshd_config.d/00-hardening.conf <<'EOF'
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
EOF
sshd -t && systemctl reload ssh
sshd -T | grep -E '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication) '
```

3 行とも `no` なら成功。sshd は最初に読んだ値を使うので、`50-cloud-init.conf` などより先に読まれるファイル名にしてある。

別のターミナルで `ssh deploy@<IP>` が通ることをもう一度確認してから、使わなくなった `ubuntu` ユーザーのログインを止める。

```
passwd -l ubuntu
rm -f /home/ubuntu/.ssh/authorized_keys
```

Docker が公開するポートは ufw を通らない。外に出るのは kamal-proxy の 80 と 443 だけで、DB と Rails はポートを公開しない設定にしてある。パケットフィルターも合わせて二重に守る。

イメージは VPS の上でビルドする（「3. デプロイの準備」）。メモリ 2 GB ではビルド中に足りなくなるので、スワップを 2 GB 足す。`swapon --show` に何か出るなら、すでにあるので不要。

```
fallocate -l 2G /swapfile
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab
free -h
```

#### 2. ドメインとイメージ置き場

- ドメイン（サブドメイン）の A レコードを、VPS の IP アドレスに向ける。証明書の取得に必要なので、デプロイの前に済ませる。
- GitHub で、`write:packages` と `read:packages` を持つ個人アクセストークン（classic）を作る。

#### 3. デプロイの準備（Vagrant）

Kamal は、公式のコンテナイメージで Vagrant から実行する。Ruby は要らない。

秘密情報は、リポジトリの外（`~/.zentoo-kamal.env`）に置く。Vagrant と共有しているリポジトリのフォルダには置かない。値はパスワード管理ツールにも保管する。**値に引用符を付けない**（`--env-file` はそのまま読む）。

```
touch ~/.zentoo-kamal.env
chmod 600 ~/.zentoo-kamal.env
```

```
ZENTOO_HOST=<VPS の IP アドレス>
ZENTOO_DOMAIN=<サブドメイン>
ZENTOO_REGISTRY_USER=<GitHub のユーザー名>
KAMAL_REGISTRY_PASSWORD=<個人アクセストークン>
SECRET_KEY_BASE=<openssl rand -hex 64 の結果>
JWT_SECRET_KEY=<openssl rand -hex 32 の結果>
DB_PASSWORD=<openssl rand -hex 32 の結果>
SEED_USER_PASSWORD=<masa のパスワード>
```

次の関数を Vagrant の `~/.bashrc` に足して、読み込み直す。

```
kamal() {
  docker run -it --rm \
    --env-file "$HOME/.zentoo-kamal.env" \
    -v "$(git rev-parse --show-toplevel):/workdir" \
    -w /workdir/apps/api \
    -v "$SSH_AUTH_SOCK:/ssh-agent" -e SSH_AUTH_SOCK=/ssh-agent \
    -v "$HOME/.ssh/known_hosts:/root/.ssh/known_hosts:ro" \
    -v "$HOME/.zentoo-kamal-docker:/root/.docker" \
    -v /var/run/docker.sock:/var/run/docker.sock \
    ghcr.io/basecamp/kamal:v2.13.0 "$@"
}
```

ssh の鍵を ssh-agent に登録し、設定が読めることを確認する。

```
eval "$(ssh-agent -s)" && ssh-add
kamal config
kamal config -c config/deploy_web.yml
```

イメージは VPS（amd64）の上でビルドする（`builder.remote`）。Vagrant は arm64 で、エミュレーション（QEMU）では Next.js のビルドが `Segmentation fault` で落ちるため。ビルドの接続には Vagrant の `~/.ssh/known_hosts` を使うので、先に Vagrant から一度 `ssh deploy@<IP>` しておく。

VPS でビルドするとき、Kamal は ghcr.io にログインしない（2.12.0 で確かめた）。ログイン情報は kamal のコンテナが消えると失われるので、`~/.zentoo-kamal-docker` に残す。トークンがそのまま保存されるので、ほかの人と共有しない。

```
mkdir -m 700 ~/.zentoo-kamal-docker
kamal registry login
```

ビルドと ghcr.io への登録だけを試す（VPS のアプリには何も起きない）。

```
kamal build push
kamal build push -c config/deploy_web.yml
```

#### 4. 初回デプロイ

Rails → Next.js の順に実行する（Next.js は Rails の名前で接続するため）。`setup` は、PostgreSQL の起動、イメージのビルド、アプリの起動までを行う。

```
kamal setup
kamal setup -c config/deploy_web.yml
```

`https://<サブドメイン>/login` が開いて、`masa` でログインできたら、`~/.zentoo-kamal.env` の `SEED_USER_PASSWORD` の行を消して、Rails をデプロイし直す。サーバーにパスワードを残さないため。

```
kamal deploy
```

そのあと、「開始残高の登録」と「動作確認のチェックリスト」に進む。

#### 5. 2 回目以降のデプロイ

コミットしてから、変えた方だけ実行する。Rails は git のコミットからビルドするので、**コミットしていない変更は入らない**。Next.js は作業ツリーからビルドするので、**コミットしていない変更も入る**。作業ツリーをきれいにしてから実行する。DB を変えるマイグレーションがあるときは、先に VPS で手動のバックアップを取る。

VM を再起動したりターミナルを開き直したりすると、ssh-agent の鍵の登録が消える。`ssh-add -l` で鍵が出なければ、kamal を実行するのと同じターミナルで登録し直す（消えたままだと、ビルドが `Permission denied (publickey)` で止まる）。

```
ssh-add -l || { eval "$(ssh-agent -s)" && ssh-add; }
kamal deploy
kamal deploy -c config/deploy_web.yml
```

ビルドの最後に ghcr.io への登録が `failed to fetch oauth token: denied: denied` で止まり、`kamal registry login` も `denied` になるときは、個人アクセストークン（`KAMAL_REGISTRY_PASSWORD`）の期限切れか取り消し。GitHub で `write:packages`・`read:packages` のトークン（classic）を作り直し、`~/.zentoo-kamal.env` とパスワード管理ツールの値を書き換えて、`kamal registry login` してからデプロイし直す。止まるのはイメージの登録の前なので、本番には何も起きていない（2026-12-16 に起きた）。トークンの期限の日はメモしておく。

Rails の切り替えの間は、新旧のコンテナが短い時間だけ並んで動く。マイグレーションは新しいコンテナの起動時に走るので、古いコードが動かなくなるマイグレーションを入れるときは注意する。

kamal の版を上げるときは、Vagrant の `kamal` の関数のイメージのタグを書き換えて、ターミナルを開き直す。2.13.0 からは kamal-proxy v0.10.5 以上が必要で、古いままだと `kamal deploy` が「kamal-proxy version ... is too old」で止まる。次を 1 回実行して、kamal-proxy を入れ替える（その間、サイトが少し止まる）。

```
kamal proxy reboot -c config/deploy_web.yml
```

ログと、ひと通りの確認:

```
kamal logs
kamal logs -c config/deploy_web.yml
kamal accessory logs db
```

#### 6. 日次バックアップ

`ops/backup_postgres.sh` を VPS の cron で毎日実行し、ダンプを rclone で VPS の外に保管する。ローカルに 7 日、外に 30 日残す。**中身は家計のデータなので、保管先では rclone の `crypt` で暗号化する**。

Vagrant からスクリプトを送り、VPS の `deploy` ユーザーで rclone の保管先を設定する。保管先は Google Drive。rclone には 2 つのリモートを作る。

| 名前 | 種類 | 内容 |
|------|------|------|
| `gdrive` | Google Drive | 接続先。権限は `drive.file`（rclone が作ったファイルだけ） |
| `zentoo-backup` | crypt | `gdrive:zentoo-backup` を暗号化して使う。スクリプトはこちらに書く |

VPS にはブラウザがないので、Google の認証は Mac で行う（`brew install rclone` のあと、VPS の `rclone config` が表示する `rclone authorize "drive" "..."` を Mac で実行し、出てきたトークンを VPS に貼る）。crypt のパスワード 2 つはパスワード管理ツールに保管する。これがないとバックアップを復号できない。

```
scp ops/backup_postgres.sh deploy@<IP>:~/backup_postgres.sh
```

```
chmod 700 ~/backup_postgres.sh
rclone config
BACKUP_REMOTE=zentoo-backup:zentoo ~/backup_postgres.sh
rclone ls zentoo-backup:zentoo
```

動いたら、`crontab -e` で登録する（サーバーの時刻は UTC。次は日本時間の 4 時）。

```
0 19 * * * BACKUP_REMOTE=zentoo-backup:zentoo $HOME/backup_postgres.sh >> $HOME/backup.log 2>&1
```

失敗しても通知は来ない。ときどき `~/backup.log` と保管先の日付を見る。

`~/.config/rclone/rclone.conf` は保管しない。中には Google のトークンと、元に戻せる形の crypt のパスワードが入っているので、**画面に表示したり、どこかに貼ったりしない**。VPS が消えたときは、保管した crypt のパスワード 2 つで `zentoo-backup` を作り直し、Google の認証をやり直せば、バックアップを取り戻せる。

トークンやパスワードが漏れたときは、https://myaccount.google.com/connections で rclone のアクセスを削除してから `rclone config reconnect gdrive:` で認証し直す。crypt のパスワードが漏れたときは、`rclone purge gdrive:zentoo-backup` と `rclone config delete zentoo-backup` のあと、新しいパスワードで作り直す（それまでのバックアップは読めなくなる）。

#### 7. 復元の確認

保管先のダンプを取り戻して、別の DB に復元する。本番の DB には触らない。初回と、ときどき実施する。`<ダンプ>` は `rclone ls` で確認したファイル名。

```
rclone copy zentoo-backup:zentoo/<ダンプ> /tmp/restore
docker exec zentoo-api-db createdb -U zentoo restore_check
docker exec -i zentoo-api-db pg_restore -U zentoo -d restore_check --no-owner < /tmp/restore/<ダンプ>
docker exec zentoo-api-db psql -U zentoo -d restore_check -c "SELECT (SELECT count(*) FROM users) AS users, (SELECT count(*) FROM journals) AS journals"
docker exec zentoo-api-db psql -U zentoo -d app_production -c "SELECT (SELECT count(*) FROM users) AS users, (SELECT count(*) FROM journals) AS journals"
docker exec zentoo-api-db dropdb -U zentoo restore_check
rm -rf /tmp/restore
```

2 つの件数が（ダンプのあとの登録分を除いて）合えば成功。本番を復元するときは、アプリを止めて（`kamal app stop`）から `pg_restore --clean --if-exists -d app_production` を使い、`kamal app boot` で戻す。

### PaaS へ移すとき

| VPS + Kamal | PaaS |
|-------------|------|
| `apps/api/Dockerfile`、`apps/web/Dockerfile` | そのまま使う |
| `DB_HOST` など | マネージド DB の `DATABASE_URL` |
| `RAILS_API_URL=http://zentoo-api:3000` | PaaS の内部ネットワークの URL |
| kamal-proxy の HTTPS | PaaS の HTTPS。`Host` がそのまま Next.js に届くことを確認する |
| `ops/backup_postgres.sh` | ダンプを取って移す。その後は PaaS のバックアップ |
