require "test_helper"

class UserSettings::EmailsControllerTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @user = users(:user_with_testimonial)
    @user.update_columns(email: "old@example.com", unsubscribed_from_newsletter: false)
  end

  test "a new address waits for confirmation and gets the link" do
    sign_in @user

    assert_emails 1 do
      perform_enqueued_jobs { save_email "  me@example.com " }
    end

    assert_response :success
    @user.reload
    assert_equal "old@example.com", @user.email
    assert_equal "me@example.com", @user.unconfirmed_email
    assert_nil @user.email_set_by_user_at
    assert_equal [ "me@example.com" ], ActionMailer::Base.deliveries.last.to
    assert_includes response.body, "me@example.com"
  end

  test "saving the current address keeps it from GitHub without sending mail" do
    @user.update_columns(unconfirmed_email: "pending@example.com")
    sign_in @user

    assert_no_enqueued_emails { save_email "Old@example.com" }

    @user.reload
    assert_equal "old@example.com", @user.email
    assert_nil @user.unconfirmed_email
    assert_not_nil @user.email_set_by_user_at
  end

  test "clearing the field hands the address back to GitHub" do
    @user.update_columns(email_set_by_user_at: Time.current, unconfirmed_email: "pending@example.com")
    sign_in @user

    assert_no_enqueued_emails { save_email "" }

    @user.reload
    assert_nil @user.email
    assert_nil @user.unconfirmed_email
    assert_nil @user.email_set_by_user_at
  end

  test "rejects an invalid address" do
    sign_in @user

    assert_no_enqueued_emails { save_email "not-an-email" }

    assert_response :unprocessable_entity
    assert_nil @user.reload.unconfirmed_email
  end

  test "rejects an address another account uses, ignoring case" do
    users(:user_without_testimonial).update_columns(email: "taken@example.com")
    sign_in @user

    assert_no_enqueued_emails { save_email "Taken@Example.com" }

    assert_response :unprocessable_entity
    assert_nil @user.reload.unconfirmed_email
  end

  test "requires sign in" do
    assert_no_enqueued_emails { patch user_settings_email_path, params: { user: { email: "me@example.com" } } }

    assert_response :redirect
    assert_nil @user.reload.unconfirmed_email
  end

  test "owner sees the field and save button only while receiving news" do
    sign_in @user

    get user_path(@user)
    assert_select "input[type=email][value=?]", "old@example.com"
    assert_select "input[type=submit][value=?]", "Save"

    @user.update_columns(unsubscribed_from_newsletter: true)
    get user_path(@user)
    assert_select "input[type=email]", count: 0
  end

  test "other visitors never see the address" do
    sign_in users(:user_without_testimonial)

    get user_path(@user)

    assert_select "input[type=email]", count: 0
    assert_not_includes response.body, "old@example.com"
  end

  test "turning news on brings the field back" do
    @user.update_columns(unsubscribed_from_newsletter: true)
    sign_in @user

    patch user_settings_newsletter_path, as: :turbo_stream

    assert_includes response.body, 'type="email"'
  end

  private

  def save_email(address)
    patch user_settings_email_path, params: { user: { email: address } }, as: :turbo_stream
  end
end
