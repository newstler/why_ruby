require "test_helper"

class UserNewsTest < ActiveSupport::TestCase
  setup { @user = users(:user_with_testimonial) }

  test "audience leaves out the unsubscribed, noreply addresses and excluded usernames" do
    assert_includes User.news_audience, @user

    @user.update!(unsubscribed_from_newsletter: true)
    assert_not_includes User.news_audience, @user

    @user.update!(unsubscribed_from_newsletter: false, email: "1+a@users.noreply.github.com")
    assert_not_includes User.news_audience, @user

    @user.update!(email: "d@example.com", username: "dhh")
    assert_not_includes User.news_audience, @user
  end

  test "the never-email list ignores capitals" do
    @user.update!(username: "AmandaPerino")

    assert_not_includes User.news_audience, @user
  end

  test "a private profile is not quoted or linked" do
    @user.update!(public: false)
    personal = @user.news_personalization

    assert_equal I18n.t("users.recap_line.private"), personal[:recap_line]
    assert_no_match @user.to_param, personal[:profile_url]
  end

  test "recap line never mentions zero" do
    nobody = users(:user_no_testimonial)
    nobody.update_columns(github_stars_sum: 0, contribution_score: 0)

    assert_equal I18n.t("users.recap_line.none"), nobody.recap_line(merged_prs: 0)
    assert_no_match(/\b0\b/, nobody.recap_line(merged_prs: 0))
  end

  test "recap line counts pull requests and stars" do
    @user.update_columns(github_stars_sum: 1200, contribution_score: 0)

    assert_equal "1 pull request merged in 2026 and 1,200 stars", @user.recap_line(merged_prs: 1)
  end
end
