require "test_helper"

class Teams::MembersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:user_with_testimonial)
    @team = teams(:one)
    @invitee = users(:admin_user)
    @invitee.update_columns(email: "invitee@example.com")
    sign_in @owner
  end

  test "invites an account by its GitHub address" do
    assert_enqueued_emails 1 do
      post team_members_path(@team), params: { email: "invitee@example.com" }
    end

    assert_redirected_to team_members_path(@team)
  end

  # A typed address is unverified, so it must not identify an account.
  test "does not invite an account by an address its user typed" do
    @invitee.update_columns(email_set_by_user_at: Time.current)

    assert_no_enqueued_emails do
      assert_no_difference "User.count" do
        post team_members_path(@team), params: { email: "invitee@example.com" }
      end
    end

    assert_redirected_to team_members_path(@team)
    assert_equal I18n.t("controllers.teams.members.cannot_invite"), flash[:alert]
  end
end
