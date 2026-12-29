class UserSettings::EmailsController < ApplicationController
  before_action :authenticate_user!

  # The "already used" error reveals that an address exists, so limit guessing.
  rate_limit to: 20, within: 1.minute, only: :update

  def update
    saved = current_user.update_email_by_user(params.expect(user: [ :email ])[:email])

    respond_to do |format|
      format.turbo_stream do
        streams = %w[profile_settings_desktop profile_settings_mobile].map do |wrapper_id|
          turbo_stream.replace("email_field_#{wrapper_id}", partial: "users/email_field",
            locals: { user: current_user, wrapper_id: wrapper_id, saved: saved })
        end
        render turbo_stream: streams, status: saved ? :ok : :unprocessable_entity
      end
      format.html do
        redirect_to user_path(current_user), alert: current_user.errors[:email].first
      end
    end
  end
end
