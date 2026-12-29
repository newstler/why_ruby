require "test_helper"

class UserSettings::EmailsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user_with_testimonial)
    @user.update_columns(email: "old@example.com", unsubscribed_from_newsletter: false)
  end

  test "saves a typed email and marks it as set by the user" do
    sign_in @user

    patch user_settings_email_path, params: { user: { email: "  me@example.com " } }, as: :turbo_stream

    assert_response :success
    assert_equal "me@example.com", @user.reload.email
    assert_not_nil @user.email_set_by_user_at
  end

  test "clearing the field hands the address back to GitHub" do
    @user.update_columns(email_set_by_user_at: Time.current)
    sign_in @user

    patch user_settings_email_path, params: { user: { email: "" } }, as: :turbo_stream

    assert_response :success
    assert_nil @user.reload.email
    assert_nil @user.email_set_by_user_at
  end

  test "rejects an invalid address" do
    sign_in @user

    patch user_settings_email_path, params: { user: { email: "not-an-email" } }, as: :turbo_stream

    assert_response :unprocessable_entity
    assert_equal "old@example.com", @user.reload.email
    assert_nil @user.email_set_by_user_at
  end

  test "rejects an address another account uses, ignoring case" do
    users(:user_without_testimonial).update_columns(email: "taken@example.com")
    sign_in @user

    patch user_settings_email_path, params: { user: { email: "Taken@Example.com" } }, as: :turbo_stream

    assert_response :unprocessable_entity
    assert_equal "old@example.com", @user.reload.email
  end

  test "requires sign in" do
    patch user_settings_email_path, params: { user: { email: "me@example.com" } }

    assert_response :redirect
    assert_equal "old@example.com", @user.reload.email
  end

  test "owner sees the field only while receiving news" do
    sign_in @user

    get user_path(@user)
    assert_select "input[type=email][value=?]", "old@example.com"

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
end
