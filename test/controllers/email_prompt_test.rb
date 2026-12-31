require "test_helper"

class EmailPromptTest < ActionDispatch::IntegrationTest
  setup { @user = users(:user_with_testimonial) }

  test "asks a member with news on and no address, until dismissed" do
    @user.update_columns(email: nil)
    sign_in @user

    get community_index_path_for_test
    assert_select "#email_prompt"

    cookies[:email_prompt_dismissed] = "1"
    get community_index_path_for_test
    assert_select "#email_prompt", count: 0
  end

  test "stays quiet for someone with an address or news off" do
    sign_in @user
    get community_index_path_for_test
    assert_select "#email_prompt", count: 0

    @user.update_columns(email: nil, unsubscribed_from_newsletter: true)
    get community_index_path_for_test
    assert_select "#email_prompt", count: 0
  end

  private

  def community_index_path_for_test = users_path
end
