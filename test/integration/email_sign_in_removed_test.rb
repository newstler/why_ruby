require "test_helper"

class EmailSignInRemovedTest < ActionDispatch::IntegrationTest
  test "a signed user link no longer signs anyone in" do
    user = users(:user_with_testimonial)
    token = user.signed_id(purpose: :magic_link, expires_in: 15.minutes)

    get "/auth/#{token}"

    assert_nil session[:user_id]
  end

  test "admins still sign in by email link" do
    admin = admins(:one)

    get admins_verify_magic_link_path(token: admin.generate_magic_link_token)

    assert_equal admin.id, session[:admin_id]
  end
end
