# app/controllers/accounts/pay_later_services_controller.rb

module Accounts
  # 請求書で払う後払いのサービス（M52）の一覧・追加・変更・削除
  class PayLaterServicesController < ApplicationController
    include Authenticatable

    # 追加・変更・削除のエラーも、本文に新しいトークンを載せる（BFF が Cookie を更新する）
    rescue_from Accounts::PayLaterServicesService::NotFound do
      # 存在しないサービスと他ユーザーのサービスは区別しない
      render_error("pay_later_service_not_found", :not_found)
    end

    rescue_from Accounts::PayLaterServicesService::InUse do
      render_error("pay_later_service_in_use", :unprocessable_content)
    end

    rescue_from Accounts::PayLaterServicesService::DuplicateName do
      render_error("duplicate_account_name", :unprocessable_content)
    end

    def index
      services = Accounts::PayLaterServicesService.new.list(user: current_user).map do |service|
        {
          id: service.account.id,
          name: service.account.name,
          billing_type: service.setting&.billing_type,
          cutoff_day: service.setting&.cutoff_day,
          due_day: service.setting&.due_day,
          due_days: service.setting&.due_days,
          # 仕訳で使われている。削除できない
          in_use: service.in_use
        }
      end

      render json: services
    end

    def create
      form = PayLaterServiceForm.new(permitted_params)
      return render_invalid(form) unless form.valid?

      account = Accounts::PayLaterServicesService.new.create!(
        user: current_user, name: form.name, setting: form.setting_attributes
      )

      render json: { id: account.id, next_token: next_token }, status: :created
    end

    def update
      form = PayLaterServiceForm.new(permitted_params)
      return render_invalid(form) unless form.valid?

      account = Accounts::PayLaterServicesService.new.update!(
        user: current_user, id: params[:id], name: form.name, setting: form.setting_attributes
      )

      render json: { id: account.id, next_token: next_token }, status: :ok
    end

    # 削除は本文を返さない（新しいトークンは X-Next-Token ヘッダで返る）
    def destroy
      Accounts::PayLaterServicesService.new.destroy!(user: current_user, id: params[:id])

      head :no_content
    end

    private

    def permitted_params
      params.permit(:name, :billing_type, :cutoff_day, :due_day, :due_days).to_h
    end

    def next_token
      response.headers[Authenticatable::NEXT_TOKEN_HEADER]
    end

    def render_invalid(form)
      render json: { errors: form.errors.full_messages, next_token: next_token }, status: :unprocessable_content
    end

    def render_error(code, status)
      render json: { error: code, next_token: next_token }, status: status
    end
  end
end
