# Preview at http://localhost:3003/rails/mailers/user_mailer
class UserMailerPreview < ActionMailer::Preview
  def email_confirmation
    user = User.first
    user.unconfirmed_email = "new-address@example.com" # not saved
    UserMailer.email_confirmation(user)
  end
end
