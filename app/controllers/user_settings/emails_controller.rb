class UserSettings::EmailsController < ApplicationController
  before_action :authenticate_user!

  # Saving sends mail to an address nobody has proven is theirs yet, so keep it slow.
  rate_limit to: 5, within: 1.hour, only: :update, by: -> { current_user&.id || request.remote_ip },
    with: -> { redirect_to user_path(current_user), alert: t("controllers.user_settings.emails.rate_limit") }

  def update
    saved = current_user.request_email_change(params.expect(user: [ :email ])[:email])

    respond_to do |format|
      format.turbo_stream do
        stream = turbo_stream.replace("email_field_profile_settings", partial: "users/email_field",
          locals: { user: current_user, wrapper_id: "profile_settings", saved: saved })
        render turbo_stream: stream, status: saved ? :ok : :unprocessable_entity
      end
      format.html do
        redirect_to user_path(current_user), alert: current_user.errors[:email].first
      end
    end
  end
end
