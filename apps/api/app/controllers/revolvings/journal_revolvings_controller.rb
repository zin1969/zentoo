# app/controllers/revolvings/journal_revolvings_controller.rb

module Revolvings
  # あとからリボ（M50）。1 回払いのカード払いの仕訳をリボにする・1 回払いに戻す
  class JournalRevolvingsController < ApplicationController
    include Authenticatable
    include JournalIdParam
    include RevolvingErrors

    rescue_from Journals::JournalNotFoundError do
      render json: { error: "journal_not_found", next_token: next_token }, status: :not_found
    end

    # PUT /journals/:id/revolving  本文: { "revolving": true | false }
    def update
      journal_id = journal_id_param
      revolving = params[:revolving]
      return render_invalid([ "Revolving must be true or false" ]) unless [ true, false ].include?(revolving)

      # DB 関数がエラーを出したときに、そこまでの変更を取り消す
      ActiveRecord::Base.transaction do
        Repository.new.set_journal_revolving!(
          journal_id: journal_id, revolving: revolving, today: Date.current, user_id: current_user.id
        )
      end

      render json: { journal_id: journal_id, next_token: next_token }, status: :ok
    end
  end
end
