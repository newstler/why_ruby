require "test_helper"

# Invitations signed people in by email, so they went away with email sign-in.
class Teams::MembersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @team = teams(:one)
    sign_in users(:user_with_testimonial)
  end

  test "lists members without offering to invite" do
    get team_members_path(@team)

    assert_response :success
    assert_select "a[href=?]", "/t/#{@team.slug}/members/new", count: 0
  end

  test "there is no way to invite by email" do
    assert_no_difference [ "User.count", "Membership.count" ] do
      post "/t/#{@team.slug}/members", params: { email: "someone@example.com" }
    end

    assert_response :not_found
  end
end
