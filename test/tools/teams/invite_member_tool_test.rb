require "test_helper"
require "tools/mcp_test_helper"

class Teams::InviteMemberToolTest < ActiveSupport::TestCase
  include McpTestHelper
  include ActionMailer::TestHelper

  setup do
    @team = teams(:one)
    @owner = users(:user_with_testimonial)
    @invitee = users(:admin_user)
    @invitee.update_columns(email: "invitee@example.com", email_set_by_user_at: Time.current)
  end

  test "does not invite an account by an address its user typed" do
    mock_mcp_request(team: @team, user: @owner)

    assert_no_enqueued_emails do
      result = call_tool(Teams::InviteMemberTool, email: "invitee@example.com")

      assert_not result[:success]
    end
  end

  test "does not authenticate as a user by an address they typed" do
    @owner.update_columns(email: "owner@example.com", email_set_by_user_at: Time.current)
    mock_mcp_request(team: @team, user: @owner)

    error = assert_raises(FastMcp::Tool::InvalidArgumentsError) do
      call_tool(Users::ShowCurrentUserTool)
    end

    assert_match(/x-user-email/, error.message)
  end
end
