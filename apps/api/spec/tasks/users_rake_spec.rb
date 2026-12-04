# frozen_string_literal: true

require 'rails_helper'
require 'rake'

# ユーザーの追加とパスワードの入れ直し（M28）
RSpec.describe 'rake users' do
  before(:all) { Rails.application.load_tasks unless Rake::Task.task_defined?('users:create') }

  after do
    Rake::Task['users:create'].reenable
    Rake::Task['users:reset_password'].reenable
  end

  # 環境変数と標準入力（パスワードを 1 行ずつ）を、実行の間だけ差し替える
  def run_task(name, user_name:, input: '')
    saved_env = ENV.fetch('USER_NAME', nil)
    saved_stdin = $stdin
    ENV['USER_NAME'] = user_name
    $stdin = StringIO.new(input)
    Rake::Task[name].invoke
  ensure
    ENV['USER_NAME'] = saved_env
    $stdin = saved_stdin
  end

  describe 'users:create' do
    it 'creates a non-admin user who can log in with the password' do
      expect { run_task('users:create', user_name: 'hanako', input: "hanako-pass\nhanako-pass\n") }
        .to output(/created user: hanako/).to_stdout

      user = User.find_by!(name: 'hanako')
      expect(user.admin?).to be(false)
      expect(CredentialAuthenticator.new.authenticate!('hanako', 'hanako-pass')).to eq(user)
    end

    it 'stops when the passwords do not match' do
      expect { run_task('users:create', user_name: 'hanako', input: "hanako-pass\nother-pass\n") }
        .to raise_error(SystemExit).and output(/passwords do not match/).to_stderr.and output.to_stdout
      expect(User.exists?(name: 'hanako')).to be(false)
    end

    it 'stops on a short password, a name with spaces, or an existing name' do
      expect { run_task('users:create', user_name: 'hanako', input: "short\nshort\n") }
        .to raise_error(SystemExit).and output(/at least 8 characters/).to_stderr.and output.to_stdout
      Rake::Task['users:create'].reenable

      expect { run_task('users:create', user_name: 'han ako', input: "hanako-pass\nhanako-pass\n") }
        .to raise_error(SystemExit).and output(/without spaces/).to_stderr.and output.to_stdout
      Rake::Task['users:create'].reenable

      create(:user, :masa)
      expect { run_task('users:create', user_name: 'masa', input: "masa-pass1\nmasa-pass1\n") }
        .to raise_error(SystemExit).and output(/user already exists: masa/).to_stderr
      expect(User.count).to eq(1)
    end

    it 'requires USER_NAME' do
      expect { run_task('users:create', user_name: nil) }
        .to raise_error(SystemExit).and output(/USER_NAME is required/).to_stderr
    end
  end

  describe 'users:reset_password' do
    let!(:user) { create(:user, name: 'hanako', password: 'old-password') }

    it 'sets the new password' do
      expect { run_task('users:reset_password', user_name: 'hanako', input: "new-password\nnew-password\n") }
        .to output(/password changed: hanako/).to_stdout

      expect(user.reload.authenticate('new-password')).to eq(user)
      expect(user.authenticate('old-password')).to be(false)
    end

    it 'stops on an unknown user or a short password' do
      expect { run_task('users:reset_password', user_name: 'nobody') }
        .to raise_error(SystemExit).and output(/user not found: nobody/).to_stderr
      Rake::Task['users:reset_password'].reenable

      expect { run_task('users:reset_password', user_name: 'hanako', input: "short\nshort\n") }
        .to raise_error(SystemExit).and output(/at least 8 characters/).to_stderr.and output.to_stdout
      expect(user.reload.authenticate('old-password')).to eq(user)
    end
  end
end
