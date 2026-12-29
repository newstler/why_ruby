require "test_helper"

class EmailConfirmationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user_with_testimonial)
    @user.update_columns(email: "old@example.com", unconfirmed_email: "new@example.com")
    @token = @user.generate_token_for(:email_confirmation)
  end

  # Mail scanners follow links, so opening one must not confirm anything.
  test "opening the link changes nothing" do
    get email_confirmation_path(@token)

    assert_response :success
    # A Turbo submit would carry its stream Accept header through the redirect,
    # and the community page answers that with list updates instead of a page.
    assert_select "form[action=?][data-turbo=false]", email_confirmation_path(@token)
    assert_equal "old@example.com", @user.reload.email
    assert_select "a[href$=?]", "/#{@user.to_param}", text: "@#{@user.username}"
  end

  test "the page wears the Ruby Community interface" do
    host! Rails.application.config.x.domains.community

    get email_confirmation_path(@token)

    assert_response :success
    assert_select "title", /\ARuby Community/
    assert_select "nav a", text: /Ruby\s+Community/
    assert_select "nav a", text: /Why\s+Ruby\?/, count: 0
  end

  test "confirming lands on the community front page with a notice" do
    patch email_confirmation_path(@token)

    assert_redirected_to users_url
    follow_redirect!
    assert_select "p", /Address confirmed\s+News will go to new@example\.com\./
  end

  test "confirming makes it the address, without signing in" do
    patch email_confirmation_path(@token)

    assert_response :redirect
    @user.reload
    assert_equal "new@example.com", @user.email
    assert_nil @user.unconfirmed_email
    assert_not_nil @user.email_set_by_user_at
    assert_nil session[:user_id]
  end

  test "a link works once" do
    patch email_confirmation_path(@token)
    @user.update_columns(email: "later@example.com")

    patch email_confirmation_path(@token)

    assert_response :not_found
    assert_equal "later@example.com", @user.reload.email
  end

  test "a link stops working when another address is requested" do
    @user.update_columns(unconfirmed_email: "other@example.com")

    patch email_confirmation_path(@token)

    assert_response :not_found
    assert_equal "old@example.com", @user.reload.email
  end

  test "a link expires after a day" do
    travel 25.hours

    patch email_confirmation_path(@token)

    assert_response :not_found
    assert_equal "old@example.com", @user.reload.email
  end

  test "an address taken in the meantime is not confirmed" do
    users(:user_without_testimonial).update_columns(email: "new@example.com")

    patch email_confirmation_path(@token)

    assert_response :unprocessable_entity
    assert_equal "old@example.com", @user.reload.email
  end
end
