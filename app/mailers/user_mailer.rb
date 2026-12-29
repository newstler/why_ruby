class UserMailer < ApplicationMailer
  helper :application

  def email_confirmation(user)
    # Confirmed or withdrawn while the job waited in the queue
    return if user.unconfirmed_email.blank?

    @user = user
    @confirmation_url = email_confirmation_url(user.generate_token_for(:email_confirmation))

    mail(to: user.unconfirmed_email, subject: t(".subject"))
  end
end
