require "test_helper"

class UserDeletionTest < ActiveSupport::TestCase
  test "deleting a user removes the team articles they wrote" do
    user = users(:user_without_testimonial)
    article = Article.create!(team: teams(:one), user:, title: "Theirs", body: "Text")

    user.destroy!

    assert_not Article.exists?(article.id)
  end

  test "deleting a user keeps the memberships they invited people to" do
    inviter = User.create!(github_id: 900_101, username: "inviter")
    membership = Membership.create!(team: teams(:one), user: User.create!(github_id: 900_102, username: "invitee"), invited_by: inviter,
      role: "member")

    inviter.destroy!

    assert_nil membership.reload.invited_by_id
  end
end
