# frozen_string_literal: true

module Users
  # ユーザーの追加とパスワードの設定（M28）。
  # 追加とパスワードの入れ直しは rake タスク（lib/tasks/users.rake）から、パスワードの変更は本人が API（PUT /password）から使う
  class UsersService
    # 名前・パスワードの決まりに合わない。メッセージに理由を入れる
    class Invalid < StandardError; end
    class NotFound < StandardError; end
    # パスワードの変更で、今のパスワードが違う
    class WrongPassword < StandardError; end

    MAX_NAME_LENGTH = 30
    MIN_PASSWORD_LENGTH = 8
    # bcrypt はパスワードの先頭 72 バイトしか使わない
    MAX_PASSWORD_BYTES = 72

    # 家族のユーザーを作る。管理者にはしない
    def create!(name:, password:)
      name = name.to_s.strip
      check_name!(name)
      check_password!(password)
      raise Invalid, "user already exists: #{name}" if User.exists?(name: name)

      User.create!(name: name, password: password, admin: false)
    end

    # パスワードを忘れたときに、管理者が新しいパスワードを入れ直す
    def reset_password!(name:, password:)
      user = User.find_by(name: name.to_s.strip) || raise(NotFound, "user not found: #{name}")
      check_password!(password)

      user.update!(password: password)
      user
    end

    # 本人が、今のパスワードを確かめてから変える
    def change_password!(user:, current_password:, password:)
      raise WrongPassword unless user.authenticate(current_password.to_s)

      check_password!(password)
      user.update!(password: password)
      user
    end

    # パスワードの決まりに合わなければ、理由を返す（合えば nil）
    def self.password_error(password)
      password = password.to_s
      return "password must be at least #{MIN_PASSWORD_LENGTH} characters" if password.length < MIN_PASSWORD_LENGTH
      return "password must be at most #{MAX_PASSWORD_BYTES} bytes" if password.bytesize > MAX_PASSWORD_BYTES

      nil
    end

    private

    # 名前はログインに使うので、空白を含めない
    def check_name!(name)
      return if name.match?(/\A\S{1,#{MAX_NAME_LENGTH}}\z/)

      raise Invalid, "name must be 1 to #{MAX_NAME_LENGTH} characters without spaces"
    end

    def check_password!(password)
      error = self.class.password_error(password)
      raise Invalid, error if error
    end
  end
end
