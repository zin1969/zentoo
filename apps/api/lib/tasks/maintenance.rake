# 一度だけ使う保守のタスク

namespace :maintenance do
  # 本運用を始める前に、テストの仕訳をまとめて消す（M21）。手順は docs/deployment.md の「本運用の開始（テストの仕訳の削除）」。
  #
  #   bin/rails maintenance:delete_journals USER_NAME=masa
  #     → 消える件数を表示するだけ（何も消さない）
  #   bin/rails maintenance:delete_journals USER_NAME=masa CONFIRM=delete-all-journals-of-masa
  #     → 本当に消す（元に戻せない。先にバックアップを取る）
  desc "Delete all journals of a user before starting real use (dry run unless CONFIRM is given)"
  task delete_journals: :environment do
    user_name = ENV.fetch("USER_NAME") { abort "USER_NAME is required (e.g. USER_NAME=masa)" }
    user = User.find_by(name: user_name) || abort("user not found: #{user_name}")
    expected = "delete-all-journals-of-#{user.name}"
    dry_run = ENV["CONFIRM"] != expected

    # 確認の文字列を間違えたときは、件数の確認にせず止める（消したつもりで消えていない、を防ぐ）
    abort "CONFIRM must be #{expected}" if ENV["CONFIRM"].present? && dry_run

    counts = Maintenance::DeleteJournals.new.call(user: user, dry_run: dry_run)

    puts(dry_run ? "dry run (nothing deleted). rows to delete for #{user.name}:" : "deleted rows for #{user.name}:")
    counts.to_h.each { |name, count| puts format("  %-28s %d", name, count) }
    puts "to delete them, run again with CONFIRM=#{expected}" if dry_run
  end
end
