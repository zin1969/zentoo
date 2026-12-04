# app/forms/password_form.rb

# パスワードの変更（PUT /password。M28）のリクエストを検証する。
# 今のパスワードが合っているかは Users::UsersService が確かめる
class PasswordForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :current_password, :string
  attribute :password, :string

  validates :current_password, presence: true
  validate :password_rule

  private

  def password_rule
    error = Users::UsersService.password_error(password)
    errors.add(:password, error) if error
  end
end
