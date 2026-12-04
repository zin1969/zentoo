# ユーザーの追加とパスワードの入れ直し（M28）。手順は docs/deployment.md の「家族のユーザーの追加」。
# パスワードは端末で 2 回入力する（画面に出さない。コマンドの履歴や環境変数に残さない）。
#
#   bin/rails users:create USER_NAME=hanako
#     → 管理者ではないユーザーを作る（口座・カード・タグ・予算は空）
#   bin/rails users:reset_password USER_NAME=hanako
#     → パスワードを忘れたときに、新しいパスワードを入れ直す
#
# 本番では kamal app exec -i --reuse "bin/rails users:create USER_NAME=hanako"

require "io/console"

# users タスクの入力
module UsersTask
  module_function

  def read_password_twice
    first = read_secret("new password: ")
    second = read_secret("new password (again): ")
    abort "passwords do not match" unless first == second

    first
  end

  # 端末なら入力を画面に出さない。端末でないとき（テストでの標準入力）は 1 行ずつ読む
  def read_secret(prompt)
    if $stdin.tty?
      $stdin.getpass(prompt)
    else
      $stdout.print prompt
      $stdin.gets.to_s.chomp
    end
  end

  def user_name
    ENV.fetch("USER_NAME") { abort "USER_NAME is required (e.g. USER_NAME=hanako)" }
  end
end

namespace :users do
  desc "Create a (non-admin) user. The password is prompted twice"
  task create: :environment do
    name = UsersTask.user_name
    abort "user already exists: #{name}" if User.exists?(name: name.strip)

    user = Users::UsersService.new.create!(name: name, password: UsersTask.read_password_twice)
    puts "created user: #{user.name} (id: #{user.id})"
  rescue Users::UsersService::Invalid => e
    abort e.message
  end

  desc "Set a new password of a user. The password is prompted twice"
  task reset_password: :environment do
    name = UsersTask.user_name
    abort "user not found: #{name}" unless User.exists?(name: name.strip)

    user = Users::UsersService.new.reset_password!(name: name, password: UsersTask.read_password_twice)
    puts "password changed: #{user.name}"
  rescue Users::UsersService::Invalid, Users::UsersService::NotFound => e
    abort e.message
  end
end
