# Holding the link proves the address, so no sign-in is needed (and none happens).
class EmailConfirmationsController < ApplicationController
  before_action :set_user

  # Only shows a button: mail scanners follow links, and must not confirm anything.
  def show
  end

  def update
    if @user.confirm_email
      redirect_to helpers.community_root_canonical_url, allow_other_host: true,
        notice: t("controllers.email_confirmations.update.notice", email: @user.email)
    else
      render :show, status: :unprocessable_entity
    end
  end

  private

  def set_user
    @user = User.find_by_token_for(:email_confirmation, params[:token])
    render :show, status: :not_found unless @user
  end
end
